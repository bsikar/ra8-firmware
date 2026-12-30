//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Host Mass Storage Class (MSC) SCSI Bulk-Only Transport (BOT) driver.
//! Implements CBW/CSW framing, stall recovery, and standard SCSI block commands
//! (`INQUIRY`, `TEST_UNIT_READY`, `REQUEST_SENSE`, `READ_CAPACITY_10`, `READ_10`,
//! `WRITE_10`). Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const hcd_mod = @import("../hal/hcd.zig");
const host_stack = @import("stack.zig");
const dev_msc = @import("../device/msc_bot.zig");

const UsbError = ch9.UsbError;
const HostStack = host_stack.HostStack;
const EnumeratedDevice = host_stack.EnumeratedDevice;

pub const InquiryInfo = struct {
    peripheral_type: u8,
    removable: bool,
    vendor: [8]u8,
    product: [16]u8,
    revision: [4]u8,
};

pub const SenseInfo = struct {
    sense_key: u8,
    asc: u8,
    ascq: u8,
};

pub const CapacityInfo = struct {
    block_count: u32,
    block_size: u32,
};

/// Zero-allocation USB Host MSC SCSI BOT driver.
pub const HostMsc = struct {
    dev_addr: u7,
    mps0: u16,
    iface_num: u8,
    max_lun: u8 = 0,
    pipe_in: hcd_mod.PipeHandle,
    pipe_out: hcd_mod.PipeHandle,
    next_tag: u32 = 1,

    /// Bind to an enumerated USB MSC BOT device (`class=0x08, subclass=0x06, proto=0x50`).
    pub fn attach(host: *HostStack, dev: *const EnumeratedDevice) UsbError!HostMsc {
        var iter = desc.DescIter.init(dev.configSlice());
        var found_iface: ?u8 = null;
        var ep_in_desc: ?desc.EndpointDesc = null;
        var ep_out_desc: ?desc.EndpointDesc = null;

        while (try iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface => {
                    const iface = try desc.InterfaceDesc.decode(raw.bytes);
                    if (iface.interface_class == ch9.ClassCode.mass_storage and
                        iface.interface_subclass == 0x06 and
                        iface.interface_protocol == 0x50)
                    {
                        found_iface = iface.interface_number;
                        ep_in_desc = null;
                        ep_out_desc = null;
                    } else if (found_iface != null and (ep_in_desc == null or ep_out_desc == null)) {
                        found_iface = null;
                    }
                },
                .endpoint => {
                    if (found_iface != null) {
                        const ep = try desc.EndpointDesc.decode(raw.bytes);
                        if (ep.transferType() == .bulk) {
                            if (ep.address.isIn()) ep_in_desc = ep else ep_out_desc = ep;
                        }
                    }
                },
                else => {},
            }
        }

        const iface_num = found_iface orelse return error.NotFound;
        const ep_in = ep_in_desc orelse return error.InvalidDescriptor;
        const ep_out = ep_out_desc orelse return error.InvalidDescriptor;

        const pipe_in = try host.openPipe(dev, ep_in);
        errdefer host.hcd.closePipe(pipe_in);
        const pipe_out = try host.openPipe(dev, ep_out);

        var msc = HostMsc{
            .dev_addr = dev.address,
            .mps0 = dev.ep0MaxPacket(),
            .iface_num = iface_num,
            .pipe_in = pipe_in,
            .pipe_out = pipe_out,
        };
        msc.max_lun = msc.getMaxLun(host) catch 0;
        return msc;
    }

    pub fn detach(self: *HostMsc, host: *HostStack) void {
        host.hcd.closePipe(self.pipe_in);
        host.hcd.closePipe(self.pipe_out);
    }

    pub fn getMaxLun(self: *const HostMsc, host: *HostStack) UsbError!u8 {
        var buf: [1]u8 = .{0};
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dev_msc.MscRequest.get_max_lun,
            .w_value = 0,
            .w_index = self.iface_num,
            .w_length = 1,
        };
        const got = try host.hcd.controlIn(self.dev_addr, self.mps0, setup, &buf);
        if (got.len < 1) return error.ProtocolError;
        return got[0];
    }

    pub fn bulkOnlyReset(self: *const HostMsc, host: *HostStack) UsbError!void {
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dev_msc.MscRequest.bulk_only_reset,
            .w_value = 0,
            .w_index = self.iface_num,
            .w_length = 0,
        };
        try host.hcd.controlOut(self.dev_addr, self.mps0, setup, &.{});
        try host.clearEndpointHalt(self.dev_addr, self.pipe_in.ep_addr);
        try host.hcd.clearPipeHalt(self.pipe_in);
        try host.clearEndpointHalt(self.dev_addr, self.pipe_out.ep_addr);
        try host.hcd.clearPipeHalt(self.pipe_out);
    }

    /// Execute one BOT transaction (CBW -> optional Data -> CSW with stall recovery).
    pub fn executeBot(
        self: *HostMsc,
        host: *HostStack,
        lun: u8,
        cdb: []const u8,
        data_out: []const u8,
        data_in: []u8,
    ) UsbError!dev_msc.Csw {
        if (cdb.len == 0 or cdb.len > 16) return error.InvalidArg;
        const tag = self.next_tag;
        self.next_tag +%= 1;
        if (self.next_tag == 0) self.next_tag = 1;

        var cb: [16]u8 = @splat(0);
        @memcpy(cb[0..cdb.len], cdb);

        const is_in = data_in.len > 0;
        const raw_len = if (is_in) data_in.len else data_out.len;
        if (raw_len > std.math.maxInt(u32)) return error.InvalidArg;
        const xfer_len: u32 = @intCast(raw_len);

        const cbw = dev_msc.Cbw{
            .tag = tag,
            .data_transfer_length = xfer_len,
            .flags = if (is_in) 0x80 else 0x00,
            .lun = lun,
            .cb_len = @intCast(cdb.len),
            .cb = cb,
        };
        var cbw_raw: [dev_msc.cbw_len]u8 = undefined;
        cbw.encode(&cbw_raw);
        _ = try host.hcd.bulkOut(self.pipe_out, &cbw_raw);

        // Data phase (split into max-packet-sized transactions for portable HCDs).
        if (is_in) {
            if (self.pipe_in.max_packet_size == 0) return error.InvalidArg;
            var offset: usize = 0;
            while (offset < data_in.len) {
                const n = host.hcd.bulkIn(self.pipe_in, data_in[offset..]) catch |err| switch (err) {
                    error.Stalled => {
                        try host.clearEndpointHalt(self.dev_addr, self.pipe_in.ep_addr);
                        try host.hcd.clearPipeHalt(self.pipe_in);
                        break;
                    },
                    else => return err,
                };
                offset += n;
                if (n == 0 or (n % self.pipe_in.max_packet_size) != 0) break;
            }
        } else if (data_out.len > 0) {
            if (self.pipe_out.max_packet_size == 0) return error.InvalidArg;
            var offset: usize = 0;
            while (offset < data_out.len) {
                const chunk = @min(data_out.len - offset, @as(usize, self.pipe_out.max_packet_size));
                const n = host.hcd.bulkOut(self.pipe_out, data_out[offset .. offset + chunk]) catch |err| switch (err) {
                    error.Stalled => {
                        try host.clearEndpointHalt(self.dev_addr, self.pipe_out.ep_addr);
                        try host.hcd.clearPipeHalt(self.pipe_out);
                        break;
                    },
                    else => return err,
                };
                if (n == 0) return error.IoError;
                offset += n;
            }
        }

        // CSW phase (with one stall-clear retry per USB MSC BOT 6.7).
        var csw_raw: [dev_msc.csw_len]u8 = @splat(0);
        const got_csw = host.hcd.bulkIn(self.pipe_in, &csw_raw) catch |err| switch (err) {
            error.Stalled => blk: {
                try host.clearEndpointHalt(self.dev_addr, self.pipe_in.ep_addr);
                try host.hcd.clearPipeHalt(self.pipe_in);
                break :blk try host.hcd.bulkIn(self.pipe_in, &csw_raw);
            },
            else => return err,
        };
        const csw = try dev_msc.Csw.decode(csw_raw[0..got_csw]);
        if (csw.tag != tag) return error.ProtocolError;
        if (csw.status == .phase_error) {
            try self.bulkOnlyReset(host);
            return error.ProtocolError;
        }
        return csw;
    }

    pub fn testUnitReady(self: *HostMsc, host: *HostStack, lun: u8) UsbError!bool {
        const cdb = [_]u8{ dev_msc.ScsiOp.test_unit_ready, 0, 0, 0, 0, 0 };
        var empty: [0]u8 = .{};
        const csw = try self.executeBot(host, lun, &cdb, &.{}, &empty);
        return csw.status == .passed;
    }

    pub fn inquiry(self: *HostMsc, host: *HostStack, lun: u8) UsbError!InquiryInfo {
        const cdb = [_]u8{ dev_msc.ScsiOp.inquiry, 0, 0, 0, 36, 0 };
        var buf: [36]u8 = @splat(0);
        const csw = try self.executeBot(host, lun, &cdb, &.{}, &buf);
        if (csw.status != .passed) return error.DeviceError;
        var info: InquiryInfo = .{
            .peripheral_type = buf[0] & 0x1F,
            .removable = (buf[1] & 0x80) != 0,
            .vendor = undefined,
            .product = undefined,
            .revision = undefined,
        };
        @memcpy(&info.vendor, buf[8..16]);
        @memcpy(&info.product, buf[16..32]);
        @memcpy(&info.revision, buf[32..36]);
        return info;
    }

    pub fn requestSense(self: *HostMsc, host: *HostStack, lun: u8) UsbError!SenseInfo {
        const cdb = [_]u8{ dev_msc.ScsiOp.request_sense, 0, 0, 0, 18, 0 };
        var buf: [18]u8 = @splat(0);
        const csw = try self.executeBot(host, lun, &cdb, &.{}, &buf);
        if (csw.status != .passed) return error.DeviceError;
        return .{
            .sense_key = buf[2] & 0x0F,
            .asc = buf[12],
            .ascq = buf[13],
        };
    }

    pub fn readCapacity10(self: *HostMsc, host: *HostStack, lun: u8) UsbError!CapacityInfo {
        const cdb = [_]u8{ dev_msc.ScsiOp.read_capacity_10, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
        var buf: [8]u8 = @splat(0);
        const csw = try self.executeBot(host, lun, &cdb, &.{}, &buf);
        if (csw.status != .passed) return error.DeviceError;
        const last_lba = std.mem.readInt(u32, buf[0..4], .big);
        const blk_size = std.mem.readInt(u32, buf[4..8], .big);
        if (last_lba == std.math.maxInt(u32) or blk_size == 0) return error.ProtocolError;
        return .{
            .block_count = last_lba + 1,
            .block_size = blk_size,
        };
    }

    pub fn read10(
        self: *HostMsc,
        host: *HostStack,
        lun: u8,
        lba: u32,
        block_count: u16,
        out: []u8,
    ) UsbError!void {
        var cdb: [10]u8 = @splat(0);
        cdb[0] = dev_msc.ScsiOp.read_10;
        std.mem.writeInt(u32, cdb[2..6], lba, .big);
        std.mem.writeInt(u16, cdb[7..9], block_count, .big);
        const csw = try self.executeBot(host, lun, &cdb, &.{}, out);
        if (csw.status != .passed) return error.DeviceError;
    }

    pub fn write10(
        self: *HostMsc,
        host: *HostStack,
        lun: u8,
        lba: u32,
        block_count: u16,
        data: []const u8,
    ) UsbError!void {
        var cdb: [10]u8 = @splat(0);
        cdb[0] = dev_msc.ScsiOp.write_10;
        std.mem.writeInt(u32, cdb[2..6], lba, .big);
        std.mem.writeInt(u16, cdb[7..9], block_count, .big);
        var empty: [0]u8 = .{};
        const csw = try self.executeBot(host, lun, &cdb, data, &empty);
        if (csw.status != .passed) return error.DeviceError;
    }
};
