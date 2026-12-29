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

test {
    _ = eil_throughput_tests;
}

const eil_throughput_tests = struct {
    const usb = @import("../root.zig");
    const desc = usb.descriptor;
    const dev_stack = usb.device.stack;
    const dev_cdc = usb.device.cdc_acm;
    const dev_msc = usb.device.msc_bot;
    const dev_uac2 = usb.device.uac2_audio;
    const host_msc = usb.host.msc;
    const wire = usb.sim.wire_bus;
    const usbip = usb.sim.usbip;

    test "EIL Bulk Throughput: High-Speed 128 KiB MSC-BOT (512B MPS) & 64 KiB CDC-ACM with ZLP" {
        // 1. High-Speed MSC-BOT: 256 sectors * 512 bytes = 128 KiB write + readback integrity.
        {
            var bus = wire.WireBus.init();
            const node = bus.rootNode();
            node.speed = .high;

            var disk = dev_msc.RamDisk(64, 512){};
            var msc_dev = dev_msc.MscBotDevice.init(.{ .bulk_mps = 512 }, disk.blockDevice());
            var cfg_buf: [64]u8 = undefined;
            var w = desc.DescWriter.init(&cfg_buf);
            try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
            try msc_dev.writeDescriptors(&w);
            _ = try w.endConfig();

            var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
                .device_desc = .{ .vendor_id = 0x045B, .product_id = 0xE101 },
                .config_desc = w.written(),
            });
            node.bindStack(&dstack);
            try dstack.registerClass(msc_dev.classDriver());
            try dstack.start();

            var hstack = host_stack.HostStack.init(bus.hcd());
            try hstack.start();
            const dev = try hstack.enumerateRoot();
            try std.testing.expectEqual(ch9.Speed.high, dev.speed);

            var hmsc = try host_msc.HostMsc.attach(&hstack, dev);
            defer hmsc.detach(&hstack);
            bus.resetStats();

            var tx_sector: [512]u8 = undefined;
            var rx_sector: [512]u8 = undefined;
            const total_sectors: usize = 256; // 128 KiB written + 128 KiB read = 256 KiB payload!
            for (0..total_sectors) |iter| {
                const lba: u32 = @intCast(iter % 64);
                for (&tx_sector, 0..) |*b, idx| {
                    b.* = @truncate((iter * 31) +% (idx * 7) +% 0x5A);
                }
                try hmsc.write10(&hstack, 0, lba, 1, &tx_sector);
                try hmsc.read10(&hstack, 0, lba, 1, &rx_sector);
                try std.testing.expectEqualSlices(u8, &tx_sector, &rx_sector);
            }

            // Verify BusStats captured all 256 KiB payload + CBW/CSW wrappers with zero stalls.
            try std.testing.expect(bus.stats.bulk_out_bytes >= total_sectors * 512);
            try std.testing.expect(bus.stats.bulk_in_bytes >= total_sectors * 512);
            try std.testing.expectEqual(@as(u64, 0), bus.stats.stalls);
        }

        // 2. High-Speed CDC-ACM: 64 KiB bidirectional streaming including exact-MPS ZLP boundaries.
        {
            var bus = wire.WireBus.init();
            const node = bus.rootNode();
            node.speed = .high;

            var cdc_dev = dev_cdc.CdcAcmDevice.init(.{ .bulk_mps = 512 });
            var cfg_buf: [128]u8 = undefined;
            var w = desc.DescWriter.init(&cfg_buf);
            try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
            try cdc_dev.writeDescriptors(&w);
            _ = try w.endConfig();

            var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
                .device_desc = .{
                    .device_class = ch9.ClassCode.misc,
                    .device_subclass = 0x02,
                    .device_protocol = 0x01,
                    .vendor_id = 0x045B,
                    .product_id = 0xE102,
                },
                .config_desc = w.written(),
            });
            node.bindStack(&dstack);
            try dstack.registerClass(cdc_dev.classDriver());
            try dstack.start();

            var hstack = host_stack.HostStack.init(bus.hcd());
            try hstack.start();
            const dev = try hstack.enumerateRoot();
            const pipe_out = try hstack.hcd.openPipe(.{
                .dev_addr = dev.address,
                .speed = .high,
                .ep_addr = cdc_dev.cfg.ep_out,
                .xfer_type = .bulk,
                .max_packet_size = 512,
            });
            const pipe_in = try hstack.hcd.openPipe(.{
                .dev_addr = dev.address,
                .speed = .high,
                .ep_addr = cdc_dev.cfg.ep_in,
                .xfer_type = .bulk,
                .max_packet_size = 512,
            });
            bus.resetStats();

            var pkt: [512]u8 = undefined;
            var dev_rx: [512]u8 = undefined;
            var host_rx: [512]u8 = undefined;
            const frames: usize = 128; // 128 * 512 B = 64 KiB each direction!
            for (0..frames) |f| {
                for (&pkt, 0..) |*b, idx| b.* = @truncate(f ^ idx);
                try std.testing.expectEqual(@as(usize, 512), try hstack.hcd.bulkOut(pipe_out, &pkt));
                const rn = cdc_dev.read(node.dcd(), &dev_rx);
                try std.testing.expectEqual(@as(usize, 512), rn);
                try std.testing.expectEqualSlices(u8, &pkt, &dev_rx);

                try std.testing.expectEqual(@as(usize, 512), try cdc_dev.write(node.dcd(), &dev_rx));
                try std.testing.expectEqual(@as(usize, 512), try hstack.hcd.bulkIn(pipe_in, &host_rx));
                try std.testing.expectEqualSlices(u8, &pkt, &host_rx);
                // Exact 512-byte MPS triggers terminating ZLP on IN!
                try std.testing.expectEqual(@as(usize, 0), try hstack.hcd.bulkIn(pipe_in, &host_rx));
            }

            try std.testing.expectEqual(@as(u64, frames * 512), bus.stats.bulk_out_bytes);
            try std.testing.expectEqual(@as(u64, frames * 512), bus.stats.bulk_in_bytes);
            try std.testing.expectEqual(@as(u64, frames * 2), bus.stats.bulk_in_xfers); // data + ZLP per frame
        }
    }

    test "EIL Isochronous Throughput: UAC2 96 kHz stereo 512-frame continuous speaker/mic + feedback" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        node.speed = .high;

        var audio = dev_uac2.Uac2AudioDevice.init(.{
            .high_speed = true,
            .default_sample_rate = 96000,
            .iso_mps = 384,
        });
        var cfg_buf: [512]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = audio.interfaceCount(), .configuration_value = 1 });
        try audio.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
                .vendor_id = 0x045B,
                .product_id = 0xE103,
            },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(audio.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();
        try hstack.setInterface(dev.address, audio.cfg.as_out_iface, 1);
        try hstack.setInterface(dev.address, audio.cfg.as_in_iface, 1);

        const pipe_spk = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .speed = .high,
            .ep_addr = audio.cfg.ep_iso_out,
            .xfer_type = .isochronous,
            .max_packet_size = 384,
        });
        const pipe_mic = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .speed = .high,
            .ep_addr = audio.cfg.ep_iso_in,
            .xfer_type = .isochronous,
            .max_packet_size = 384,
        });
        const pipe_fb = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .speed = .high,
            .ep_addr = audio.cfg.ep_fb_in.?,
            .xfer_type = .isochronous,
            .max_packet_size = 4,
        });
        bus.resetStats();

        var spk_tx: [384]u8 = undefined;
        var spk_rx: [384]u8 = undefined;
        var mic_rx: [384]u8 = undefined;
        var fb_raw: [4]u8 = undefined;
        const num_frames: usize = 512; // 512 * 384 B = 192 KiB each way!

        for (0..num_frames) |frame| {
            for (&spk_tx, 0..) |*b, idx| b.* = @truncate((frame * 17) +% idx);
            try std.testing.expectEqual(@as(usize, 384), try hstack.hcd.isoOut(pipe_spk, &spk_tx));
            try std.testing.expectEqual(@as(usize, 384), audio.readSpeakerPcm(node.dcd(), &spk_rx));
            try std.testing.expectEqualSlices(u8, &spk_tx, &spk_rx);

            // Echo PCM back over Microphone Iso IN.
            try std.testing.expectEqual(@as(usize, 384), try audio.writeMicPcm(node.dcd(), &spk_rx));
            try std.testing.expectEqual(@as(usize, 384), try hstack.hcd.isoIn(pipe_mic, &mic_rx));
            try std.testing.expectEqualSlices(u8, &spk_tx, &mic_rx);

            // Sample explicit feedback every 8 frames.
            if (frame % 8 == 0) {
                try audio.queueFeedback(node.dcd());
                try std.testing.expectEqual(@as(usize, 4), try hstack.hcd.isoIn(pipe_fb, &fb_raw));
                const q16 = try dev_uac2.decodeFeedbackHs16_16(&fb_raw);
                try std.testing.expect(q16 > 0);
            }
        }

        try std.testing.expectEqual(@as(u64, 0), audio.rx_overruns);
        try std.testing.expectEqual(@as(u64, num_frames), audio.rx_packets);
        try std.testing.expectEqual(@as(u64, num_frames), audio.tx_packets);
        try std.testing.expectEqual(@as(u64, num_frames / 8), audio.fb_sent_count);
        try std.testing.expectEqual(@as(u64, num_frames * 384), bus.stats.iso_out_bytes);
        try std.testing.expectEqual(@as(u64, num_frames * 384 + (num_frames / 8) * 4), bus.stats.iso_in_bytes);
    }

    test "EIL USB/IP v1.1.1 virtual-bus attach, DEVLIST, IMPORT, and Control/Bulk URB submit" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        var cdc_dev = dev_cdc.CdcAcmDevice.init(.{});
        var cfg_buf: [128]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
        try cdc_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
                .vendor_id = 0x045B,
                .product_id = 0xE142,
            },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();

        var srv = usbip.VirtualUsbipServer.init(&hstack, dev.address, "1-1");
        var req_buf: [256]u8 = @splat(0);
        var rep_buf: [512]u8 = @splat(0);

        // 1. OP_REQ_DEVLIST -> OP_REP_DEVLIST with VID/PID/num_interfaces.
        _ = try (usbip.OpHeader{ .code = usbip.OpCode.req_devlist }).encode(req_buf[0..8]);
        const dl_n = try srv.handleOpDevlist(req_buf[0..8], &rep_buf);
        try std.testing.expectEqual(@as(usize, 8 + 4 + usbip.UsbIpDeviceInfo.wire_len), dl_n);
        const dl_hdr = try usbip.OpHeader.decode(rep_buf[0..8]);
        try std.testing.expectEqual(usbip.OpCode.rep_devlist, dl_hdr.code);
        try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, rep_buf[8..12], .big));
        const info = try usbip.UsbIpDeviceInfo.decode(rep_buf[12 .. 12 + usbip.UsbIpDeviceInfo.wire_len]);
        try std.testing.expectEqual(@as(u16, 0x045B), info.id_vendor);
        try std.testing.expectEqual(@as(u16, 0xE142), info.id_product);
        try std.testing.expectEqual(@as(u8, 2), info.num_interfaces);

        // 2. OP_REQ_IMPORT("1-1") -> OP_REP_IMPORT succeeds (unknown busid returns status=1).
        _ = try (usbip.OpHeader{ .code = usbip.OpCode.req_import }).encode(req_buf[0..8]);
        @memset(req_buf[8..40], 0);
        @memcpy(req_buf[8..11], "9-9");
        const bad_imp = try srv.handleOpImport(req_buf[0..40], &rep_buf);
        try std.testing.expectEqual(@as(usize, 8), bad_imp);
        try std.testing.expectEqual(@as(u32, 1), (try usbip.OpHeader.decode(rep_buf[0..8])).status);

        @memset(req_buf[8..40], 0);
        @memcpy(req_buf[8..11], "1-1");
        const ok_imp = try srv.handleOpImport(req_buf[0..40], &rep_buf);
        try std.testing.expectEqual(@as(usize, 8 + usbip.UsbIpDeviceInfo.wire_len), ok_imp);
        try std.testing.expect(srv.imported);

        // 3. USBIP_CMD_SUBMIT: Control IN GET_DESCRIPTOR(Device) -> 18-byte descriptor.
        const get_dev = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.device)) << 8,
            .w_index = 0,
            .w_length = 18,
        };
        _ = try (usbip.CmdSubmit{
            .seqnum = 1,
            .direction = 1,
            .ep = 0,
            .transfer_buffer_length = 18,
            .setup = get_dev.encode(),
        }).encode(req_buf[0..48]);
        const ctrl_n = try srv.handleCmdSubmit(req_buf[0..48], .control, &rep_buf);
        try std.testing.expectEqual(@as(usize, 48 + 18), ctrl_n);
        const ctrl_ret = try usbip.RetSubmit.decode(rep_buf[0..48]);
        try std.testing.expectEqual(@as(i32, 0), ctrl_ret.status);
        try std.testing.expectEqual(@as(u32, 18), ctrl_ret.actual_length);
        const parsed_dd = try desc.DeviceDesc.decode(rep_buf[48 .. 48 + 18]);
        try std.testing.expectEqual(@as(u16, 0xE142), parsed_dd.product_id);

        // 4. USBIP_CMD_SUBMIT: Bulk OUT -> CDC RX, then CDC TX -> Bulk IN over USB/IP PDUs!
        const msg = "usbip-virtual-bus-ok";
        _ = try (usbip.CmdSubmit{
            .seqnum = 2,
            .direction = 0,
            .ep = cdc_dev.cfg.ep_out.num(),
            .transfer_buffer_length = msg.len,
        }).encode(req_buf[0..48]);
        @memcpy(req_buf[48 .. 48 + msg.len], msg);
        const out_n = try srv.handleCmdSubmit(req_buf[0 .. 48 + msg.len], .bulk, &rep_buf);
        try std.testing.expectEqual(@as(usize, 48), out_n);
        try std.testing.expectEqual(@as(u32, msg.len), (try usbip.RetSubmit.decode(rep_buf[0..48])).actual_length);

        var cdc_rx: [32]u8 = undefined;
        try std.testing.expectEqualStrings(msg, cdc_rx[0..cdc_dev.read(node.dcd(), &cdc_rx)]);

        _ = try cdc_dev.write(node.dcd(), "usbip-reply");
        _ = try (usbip.CmdSubmit{
            .seqnum = 3,
            .direction = 1,
            .ep = cdc_dev.cfg.ep_in.num(),
            .transfer_buffer_length = 32,
        }).encode(req_buf[0..48]);
        const in_n = try srv.handleCmdSubmit(req_buf[0..48], .bulk, &rep_buf);
        const in_ret = try usbip.RetSubmit.decode(rep_buf[0..48]);
        try std.testing.expectEqual(@as(i32, 0), in_ret.status);
        try std.testing.expectEqual(@as(usize, 48 + 11), in_n);
        try std.testing.expectEqualStrings("usbip-reply", rep_buf[48 .. 48 + in_ret.actual_length]);
        try std.testing.expectEqual(@as(u64, 3), srv.submitted_urbs);
    }
};
