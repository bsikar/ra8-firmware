//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-allocation USB/IP v1.1.1 wire protocol codec and virtual-bus
//! bridge (`VirtualUsbipServer`) over `HostStack` / `WireBus` (RA8FW-1742).
//!
//! Note: Live external `usbip attach` via Linux `vhci_hcd` against a running
//! `ra8-emulator` TCP socket is emulator-dependent; this module exercises the
//! exact big-endian USB/IP v1.1.1 PDU framing directly over the deterministic
//! in-memory `WireBus` for self-contained EIL testing.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const hcd_mod = @import("../hal/hcd.zig");
const host_stack = @import("../host/stack.zig");

const UsbError = ch9.UsbError;
const HostStack = host_stack.HostStack;

pub const version_1_1_1: u16 = 0x0111;

pub const OpCode = struct {
    pub const req_devlist: u16 = 0x8005;
    pub const rep_devlist: u16 = 0x0005;
    pub const req_import: u16 = 0x8003;
    pub const rep_import: u16 = 0x0003;
};

pub const Command = struct {
    pub const cmd_submit: u32 = 0x00000001;
    pub const cmd_unlink: u32 = 0x00000002;
    pub const ret_submit: u32 = 0x00000003;
    pub const ret_unlink: u32 = 0x00000004;
};

pub const UsbIpSpeed = struct {
    pub const low: u32 = 1;
    pub const full: u32 = 2;
    pub const high: u32 = 3;

    pub fn fromCh9(s: ch9.Speed) u32 {
        return switch (s) {
            .low => low,
            .full => full,
            .high => high,
        };
    }
};

/// USB/IP 8-byte common OP header (big-endian).
pub const OpHeader = struct {
    version: u16 = version_1_1_1,
    code: u16,
    status: u32 = 0,

    pub const wire_len: usize = 8;

    pub fn encode(self: OpHeader, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        std.mem.writeInt(u16, out[0..2], self.version, .big);
        std.mem.writeInt(u16, out[2..4], self.code, .big);
        std.mem.writeInt(u32, out[4..8], self.status, .big);
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!OpHeader {
        if (data.len < wire_len) return error.ProtocolError;
        return .{
            .version = std.mem.readInt(u16, data[0..2], .big),
            .code = std.mem.readInt(u16, data[2..4], .big),
            .status = std.mem.readInt(u32, data[4..8], .big),
        };
    }
};

/// USB/IP 312-byte exported device descriptor record (big-endian).
pub const UsbIpDeviceInfo = struct {
    pub const wire_len: usize = 312;

    path: [256]u8 = @splat(0),
    busid: [32]u8 = @splat(0),
    busnum: u32 = 1,
    devnum: u32 = 1,
    speed: u32 = UsbIpSpeed.full,
    id_vendor: u16 = 0,
    id_product: u16 = 0,
    bcd_device: u16 = 0,
    device_class: u8 = 0,
    device_subclass: u8 = 0,
    device_protocol: u8 = 0,
    configuration_value: u8 = 1,
    num_configurations: u8 = 1,
    num_interfaces: u8 = 0,

    pub fn fromEnumerated(busid_str: []const u8, dev: *const host_stack.EnumeratedDevice) UsbIpDeviceInfo {
        var info: UsbIpDeviceInfo = .{
            .busnum = 1,
            .devnum = dev.address,
            .speed = UsbIpSpeed.fromCh9(dev.speed),
            .id_vendor = dev.device_desc.vendor_id,
            .id_product = dev.device_desc.product_id,
            .bcd_device = dev.device_desc.bcd_device,
            .device_class = dev.device_desc.device_class,
            .device_subclass = dev.device_desc.device_subclass,
            .device_protocol = dev.device_desc.device_protocol,
            .configuration_value = dev.active_config,
            .num_configurations = dev.device_desc.num_configurations,
            .num_interfaces = dev.config_desc.num_interfaces,
        };
        const p = "/sys/devices/virtual/ra8_usb/1-1";
        @memcpy(info.path[0..p.len], p);
        const bn = @min(busid_str.len, info.busid.len - 1);
        @memcpy(info.busid[0..bn], busid_str[0..bn]);
        return info;
    }

    pub fn encode(self: UsbIpDeviceInfo, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        @memcpy(out[0..256], &self.path);
        @memcpy(out[256..288], &self.busid);
        std.mem.writeInt(u32, out[288..292], self.busnum, .big);
        std.mem.writeInt(u32, out[292..296], self.devnum, .big);
        std.mem.writeInt(u32, out[296..300], self.speed, .big);
        std.mem.writeInt(u16, out[300..302], self.id_vendor, .big);
        std.mem.writeInt(u16, out[302..304], self.id_product, .big);
        std.mem.writeInt(u16, out[304..306], self.bcd_device, .big);
        out[306] = self.device_class;
        out[307] = self.device_subclass;
        out[308] = self.device_protocol;
        out[309] = self.configuration_value;
        out[310] = self.num_configurations;
        out[311] = self.num_interfaces;
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!UsbIpDeviceInfo {
        if (data.len < wire_len) return error.ProtocolError;
        return .{
            .path = data[0..256].*,
            .busid = data[256..288].*,
            .busnum = std.mem.readInt(u32, data[288..292], .big),
            .devnum = std.mem.readInt(u32, data[292..296], .big),
            .speed = std.mem.readInt(u32, data[296..300], .big),
            .id_vendor = std.mem.readInt(u16, data[300..302], .big),
            .id_product = std.mem.readInt(u16, data[302..304], .big),
            .bcd_device = std.mem.readInt(u16, data[304..306], .big),
            .device_class = data[306],
            .device_subclass = data[307],
            .device_protocol = data[308],
            .configuration_value = data[309],
            .num_configurations = data[310],
            .num_interfaces = data[311],
        };
    }
};

/// 48-byte `USBIP_CMD_SUBMIT` header (big-endian; `setup` stays USB little-endian).
pub const CmdSubmit = struct {
    pub const wire_len: usize = 48;

    seqnum: u32,
    devid: u32 = 0x00010001,
    direction: u32, // 0 = OUT, 1 = IN
    ep: u32,
    transfer_flags: u32 = 0,
    transfer_buffer_length: u32 = 0,
    start_frame: u32 = 0,
    number_of_packets: u32 = 0,
    interval: u32 = 0,
    setup: [8]u8 = @splat(0),

    pub fn encode(self: CmdSubmit, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        std.mem.writeInt(u32, out[0..4], Command.cmd_submit, .big);
        std.mem.writeInt(u32, out[4..8], self.seqnum, .big);
        std.mem.writeInt(u32, out[8..12], self.devid, .big);
        std.mem.writeInt(u32, out[12..16], self.direction, .big);
        std.mem.writeInt(u32, out[16..20], self.ep, .big);
        std.mem.writeInt(u32, out[20..24], self.transfer_flags, .big);
        std.mem.writeInt(u32, out[24..28], self.transfer_buffer_length, .big);
        std.mem.writeInt(u32, out[28..32], self.start_frame, .big);
        std.mem.writeInt(u32, out[32..36], self.number_of_packets, .big);
        std.mem.writeInt(u32, out[36..40], self.interval, .big);
        @memcpy(out[40..48], &self.setup);
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!CmdSubmit {
        if (data.len < wire_len) return error.ProtocolError;
        if (std.mem.readInt(u32, data[0..4], .big) != Command.cmd_submit) return error.ProtocolError;
        return .{
            .seqnum = std.mem.readInt(u32, data[4..8], .big),
            .devid = std.mem.readInt(u32, data[8..12], .big),
            .direction = std.mem.readInt(u32, data[12..16], .big),
            .ep = std.mem.readInt(u32, data[16..20], .big),
            .transfer_flags = std.mem.readInt(u32, data[20..24], .big),
            .transfer_buffer_length = std.mem.readInt(u32, data[24..28], .big),
            .start_frame = std.mem.readInt(u32, data[28..32], .big),
            .number_of_packets = std.mem.readInt(u32, data[32..36], .big),
            .interval = std.mem.readInt(u32, data[36..40], .big),
            .setup = data[40..48].*,
        };
    }
};

/// 48-byte `USBIP_RET_SUBMIT` header (big-endian).
pub const RetSubmit = struct {
    pub const wire_len: usize = 48;

    seqnum: u32,
    devid: u32 = 0,
    direction: u32 = 0,
    ep: u32 = 0,
    status: i32 = 0,
    actual_length: u32 = 0,
    start_frame: u32 = 0,
    number_of_packets: u32 = 0,
    error_count: u32 = 0,

    pub fn encode(self: RetSubmit, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        std.mem.writeInt(u32, out[0..4], Command.ret_submit, .big);
        std.mem.writeInt(u32, out[4..8], self.seqnum, .big);
        std.mem.writeInt(u32, out[8..12], self.devid, .big);
        std.mem.writeInt(u32, out[12..16], self.direction, .big);
        std.mem.writeInt(u32, out[16..20], self.ep, .big);
        std.mem.writeInt(i32, out[20..24], self.status, .big);
        std.mem.writeInt(u32, out[24..28], self.actual_length, .big);
        std.mem.writeInt(u32, out[28..32], self.start_frame, .big);
        std.mem.writeInt(u32, out[32..36], self.number_of_packets, .big);
        std.mem.writeInt(u32, out[36..40], self.error_count, .big);
        @memset(out[40..48], 0);
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!RetSubmit {
        if (data.len < wire_len) return error.ProtocolError;
        if (std.mem.readInt(u32, data[0..4], .big) != Command.ret_submit) return error.ProtocolError;
        return .{
            .seqnum = std.mem.readInt(u32, data[4..8], .big),
            .devid = std.mem.readInt(u32, data[8..12], .big),
            .direction = std.mem.readInt(u32, data[12..16], .big),
            .ep = std.mem.readInt(u32, data[16..20], .big),
            .status = std.mem.readInt(i32, data[20..24], .big),
            .actual_length = std.mem.readInt(u32, data[24..28], .big),
            .start_frame = std.mem.readInt(u32, data[28..32], .big),
            .number_of_packets = std.mem.readInt(u32, data[32..36], .big),
            .error_count = std.mem.readInt(u32, data[36..40], .big),
        };
    }
};

fn errToUsbIpStatus(err: UsbError) i32 {
    return switch (err) {
        error.Stalled => -32, // -EPIPE
        error.Nak => -11, // -EAGAIN
        error.Disconnected => -19, // -ENODEV
        error.Timeout => -110, // -ETIMEDOUT
        else => -71, // -EPROTO
    };
}

/// Zero-allocation USB/IP v1.1.1 virtual-bus server bridging PDUs onto `HostStack`.
pub const VirtualUsbipServer = struct {
    host: *HostStack,
    dev_addr: u7,
    busid: []const u8 = "1-1",
    imported: bool = false,
    submitted_urbs: u64 = 0,

    pub fn init(host: *HostStack, dev_addr: u7, busid: []const u8) VirtualUsbipServer {
        return .{ .host = host, .dev_addr = dev_addr, .busid = busid };
    }

    /// Handle `OP_REQ_DEVLIST` (8 bytes) -> emit `OP_REP_DEVLIST` into `out`.
    pub fn handleOpDevlist(self: *const VirtualUsbipServer, req: []const u8, out: []u8) UsbError!usize {
        const hdr = try OpHeader.decode(req);
        if (hdr.version != version_1_1_1 or hdr.code != OpCode.req_devlist) return error.ProtocolError;
        const dev = self.host.getDeviceConst(self.dev_addr) orelse return error.NotFound;

        const needed = OpHeader.wire_len + 4 + UsbIpDeviceInfo.wire_len;
        if (out.len < needed) return error.BufferTooSmall;
        _ = try (OpHeader{ .code = OpCode.rep_devlist, .status = 0 }).encode(out[0..8]);
        std.mem.writeInt(u32, out[8..12], 1, .big); // num exported devices = 1
        const info = UsbIpDeviceInfo.fromEnumerated(self.busid, dev);
        _ = try info.encode(out[12 .. 12 + UsbIpDeviceInfo.wire_len]);
        return needed;
    }

    /// Handle `OP_REQ_IMPORT` (8 + 32 bytes) -> emit `OP_REP_IMPORT` into `out`.
    pub fn handleOpImport(self: *VirtualUsbipServer, req: []const u8, out: []u8) UsbError!usize {
        if (req.len < OpHeader.wire_len + 32) return error.ProtocolError;
        const hdr = try OpHeader.decode(req);
        if (hdr.version != version_1_1_1 or hdr.code != OpCode.req_import) return error.ProtocolError;

        const req_busid_raw = req[8..40];
        const nul = std.mem.indexOfScalar(u8, req_busid_raw, 0) orelse req_busid_raw.len;
        if (!std.mem.eql(u8, req_busid_raw[0..nul], self.busid)) {
            if (out.len < OpHeader.wire_len) return error.BufferTooSmall;
            _ = try (OpHeader{ .code = OpCode.rep_import, .status = 1 }).encode(out[0..8]);
            return OpHeader.wire_len;
        }

        const dev = self.host.getDeviceConst(self.dev_addr) orelse return error.NotFound;
        const needed = OpHeader.wire_len + UsbIpDeviceInfo.wire_len;
        if (out.len < needed) return error.BufferTooSmall;
        _ = try (OpHeader{ .code = OpCode.rep_import, .status = 0 }).encode(out[0..8]);
        const info = UsbIpDeviceInfo.fromEnumerated(self.busid, dev);
        _ = try info.encode(out[8 .. 8 + UsbIpDeviceInfo.wire_len]);
        self.imported = true;
        return needed;
    }

    /// Handle `USBIP_CMD_SUBMIT` (+ optional OUT payload) and write `USBIP_RET_SUBMIT` (+ IN payload).
    pub fn handleCmdSubmit(
        self: *VirtualUsbipServer,
        req: []const u8,
        xfer_type: ch9.TransferType,
        out: []u8,
    ) UsbError!usize {
        if (!self.imported) return error.InvalidState;
        const cmd = try CmdSubmit.decode(req);
        const dev = self.host.getDeviceConst(self.dev_addr) orelse return error.Disconnected;
        if (out.len < RetSubmit.wire_len) return error.BufferTooSmall;
        self.submitted_urbs += 1;

        if (cmd.direction > 1 or cmd.ep > 15) return error.ProtocolError;
        var ret = RetSubmit{ .seqnum = cmd.seqnum };
        const is_in = cmd.direction != 0;
        const req_len: usize = cmd.transfer_buffer_length;

        if (cmd.ep == 0) {
            const setup = ch9.SetupPacket.decode(&cmd.setup);
            if (is_in) {
                if (req_len > out.len - RetSubmit.wire_len) return error.BufferTooSmall;
                if (self.host.hcd.controlIn(dev.address, dev.ep0MaxPacket(), setup, out[RetSubmit.wire_len .. RetSubmit.wire_len + req_len])) |got| {
                    ret.actual_length = @intCast(got.len);
                    _ = try ret.encode(out[0..RetSubmit.wire_len]);
                    return RetSubmit.wire_len + got.len;
                } else |err| {
                    ret.status = errToUsbIpStatus(err);
                    _ = try ret.encode(out[0..RetSubmit.wire_len]);
                    return RetSubmit.wire_len;
                }
            } else {
                if (req_len > req.len - CmdSubmit.wire_len) return error.ProtocolError;
                const payload = req[CmdSubmit.wire_len .. CmdSubmit.wire_len + req_len];
                if (self.host.hcd.controlOut(dev.address, dev.ep0MaxPacket(), setup, payload)) {
                    ret.actual_length = @intCast(payload.len);
                } else |err| {
                    ret.status = errToUsbIpStatus(err);
                }
                _ = try ret.encode(out[0..RetSubmit.wire_len]);
                return RetSubmit.wire_len;
            }
        }

        const pipe = try self.host.hcd.openPipe(.{
            .dev_addr = dev.address,
            .speed = dev.speed,
            .ep_addr = ch9.EndpointAddr.init(@truncate(cmd.ep), if (is_in) .in else .out),
            .xfer_type = xfer_type,
            .max_packet_size = 512,
        });
        defer self.host.hcd.closePipe(pipe);

        if (is_in) {
            if (req_len > out.len - RetSubmit.wire_len) return error.BufferTooSmall;
            const dst = out[RetSubmit.wire_len .. RetSubmit.wire_len + req_len];
            const res = switch (xfer_type) {
                .bulk => self.host.hcd.bulkIn(pipe, dst),
                .interrupt => self.host.hcd.interruptIn(pipe, dst),
                .isochronous => self.host.hcd.isoIn(pipe, dst),
                .control => return error.InvalidArg,
            };
            if (res) |got_n| {
                ret.actual_length = @intCast(got_n);
                _ = try ret.encode(out[0..RetSubmit.wire_len]);
                return RetSubmit.wire_len + got_n;
            } else |err| {
                ret.status = errToUsbIpStatus(err);
                _ = try ret.encode(out[0..RetSubmit.wire_len]);
                return RetSubmit.wire_len;
            }
        } else {
            if (req_len > req.len - CmdSubmit.wire_len) return error.ProtocolError;
            const payload = req[CmdSubmit.wire_len .. CmdSubmit.wire_len + req_len];
            const res = switch (xfer_type) {
                .bulk => self.host.hcd.bulkOut(pipe, payload),
                .interrupt => self.host.hcd.interruptOut(pipe, payload),
                .isochronous => self.host.hcd.isoOut(pipe, payload),
                .control => return error.InvalidArg,
            };
            if (res) |sent_n| {
                ret.actual_length = @intCast(sent_n);
            } else |err| {
                ret.status = errToUsbIpStatus(err);
            }
            _ = try ret.encode(out[0..RetSubmit.wire_len]);
            return RetSubmit.wire_len;
        }
    }
};
