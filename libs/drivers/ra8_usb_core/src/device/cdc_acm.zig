//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Device CDC-ACM (Communications Device Class - Abstract Control Model).
//! Implements PSTN line coding, control line state (DTR/RTS), break, SERIAL_STATE
//! notification, and zero-allocation static TX/RX ring streaming.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");
const dev_stack = @import("stack.zig");

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;

/// CDC-ACM PSTN class requests.
pub const CdcRequest = struct {
    pub const set_line_coding: u8 = 0x20;
    pub const get_line_coding: u8 = 0x21;
    pub const set_control_line_state: u8 = 0x22;
    pub const send_break: u8 = 0x23;
};

/// CDC-ACM 7-byte Line Coding structure (PSTN 1.2 sec 6.3.11).
pub const LineCoding = struct {
    baud_rate: u32 = 115200,
    stop_bits: u8 = 0, // 0=1 stop bit, 1=1.5, 2=2
    parity: u8 = 0, // 0=None, 1=Odd, 2=Even, 3=Mark, 4=Space
    data_bits: u8 = 8,

    pub const wire_len: usize = 7;

    pub fn encode(self: LineCoding, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        std.mem.writeInt(u32, out[0..4], self.baud_rate, .little);
        out[4] = self.stop_bits;
        out[5] = self.parity;
        out[6] = self.data_bits;
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!LineCoding {
        if (data.len < wire_len) return error.InvalidArg;
        return .{
            .baud_rate = std.mem.readInt(u32, data[0..4], .little),
            .stop_bits = data[4],
            .parity = data[5],
            .data_bits = data[6],
        };
    }
};

/// DTR / RTS lines controlled by host `SET_CONTROL_LINE_STATE`.
pub const ControlLineState = struct {
    dtr: bool = false,
    rts: bool = false,

    pub fn fromWValue(w_value: u16) ControlLineState {
        return .{
            .dtr = (w_value & 0x0001) != 0,
            .rts = (w_value & 0x0002) != 0,
        };
    }
};

/// CDC-ACM endpoint & interface assignment.
pub const CdcAcmConfig = struct {
    comm_iface: u8 = 0,
    data_iface: u8 = 1,
    ep_notif: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),
    ep_in: ch9.EndpointAddr = ch9.EndpointAddr.init(2, .in),
    ep_out: ch9.EndpointAddr = ch9.EndpointAddr.init(2, .out),
    bulk_mps: u16 = 64,
    notif_mps: u16 = 16,
};

/// Zero-allocation CDC-ACM Device class driver.
pub const CdcAcmDevice = struct {
    pub const ring_cap: usize = 1024;
    pub const max_pkt: usize = 512;

    cfg: CdcAcmConfig,
    configured: bool = false,
    line_coding: LineCoding = .{},
    line_state: ControlLineState = .{},
    last_break_ms: u16 = 0,

    tx_ring: [ring_cap]u8 = @splat(0),
    tx_head: usize = 0,
    tx_tail: usize = 0,
    tx_len: usize = 0,
    tx_busy: bool = false,
    tx_need_zlp: bool = false,
    tx_pkt: [max_pkt]u8 = @splat(0),

    rx_ring: [ring_cap]u8 = @splat(0),
    rx_head: usize = 0,
    rx_tail: usize = 0,
    rx_len: usize = 0,
    rx_pkt: [max_pkt]u8 = @splat(0),
    rx_armed: bool = false,

    notif_buf: [10]u8 = @splat(0),

    pub fn init(cfg: CdcAcmConfig) CdcAcmDevice {
        return .{ .cfg = cfg };
    }

    /// Initialize in-place without materializing a ~3.1 KiB struct value on stack.
    pub fn initInPlace(self: *CdcAcmDevice, cfg: CdcAcmConfig) void {
        self.cfg = cfg;
        self.configured = false;
        self.line_coding = .{};
        self.line_state = .{};
        self.last_break_ms = 0;
        @memset(&self.tx_ring, 0);
        self.tx_head = 0;
        self.tx_tail = 0;
        self.tx_len = 0;
        self.tx_busy = false;
        self.tx_need_zlp = false;
        @memset(&self.tx_pkt, 0);
        @memset(&self.rx_ring, 0);
        self.rx_head = 0;
        self.rx_tail = 0;
        self.rx_len = 0;
        @memset(&self.rx_pkt, 0);
        self.rx_armed = false;
        @memset(&self.notif_buf, 0);
    }

    pub fn classDriver(self: *CdcAcmDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    /// Emit IAD + Comm Interface + CDC Functional Descriptors + Data Interface + Endpoints.
    pub fn writeDescriptors(self: *const CdcAcmDevice, w: *desc.DescWriter) UsbError!void {
        try w.writeIad(.{
            .first_interface = self.cfg.comm_iface,
            .interface_count = 2,
            .function_class = ch9.ClassCode.cdc,
            .function_subclass = 0x02, // ACM
            .function_protocol = 0x01, // AT commands
        });
        try w.writeInterface(.{
            .interface_number = self.cfg.comm_iface,
            .num_endpoints = 1,
            .interface_class = ch9.ClassCode.cdc,
            .interface_subclass = 0x02,
            .interface_protocol = 0x01,
        });
        try w.writeCdcHeader(0x0110);
        try w.writeCdcCallMgmt(0x00, self.cfg.data_iface);
        try w.writeCdcAcm(0x02);
        try w.writeCdcUnion(self.cfg.comm_iface, self.cfg.data_iface);
        try w.writeEndpoint(.{
            .address = self.cfg.ep_notif,
            .attributes = @backingInt(ch9.TransferType.interrupt),
            .max_packet_size = self.cfg.notif_mps,
            .interval = 16,
        });
        try w.writeInterface(.{
            .interface_number = self.cfg.data_iface,
            .num_endpoints = 2,
            .interface_class = ch9.ClassCode.cdc_data,
            .interface_subclass = 0x00,
            .interface_protocol = 0x00,
        });
        try w.writeEndpoint(.{
            .address = self.cfg.ep_out,
            .attributes = @backingInt(ch9.TransferType.bulk),
            .max_packet_size = self.cfg.bulk_mps,
            .interval = 0,
        });
        try w.writeEndpoint(.{
            .address = self.cfg.ep_in,
            .attributes = @backingInt(ch9.TransferType.bulk),
            .max_packet_size = self.cfg.bulk_mps,
            .interval = 0,
        });
    }

    /// Enqueue outgoing bytes into the TX ring and kick Bulk IN if idle.
    pub fn write(self: *CdcAcmDevice, dcd: Dcd, data: []const u8) UsbError!usize {
        if (!self.configured) return error.InvalidState;
        var written: usize = 0;
        for (data) |b| {
            if (self.tx_len >= ring_cap) break;
            self.tx_ring[self.tx_tail] = b;
            self.tx_tail = (self.tx_tail + 1) % ring_cap;
            self.tx_len += 1;
            written += 1;
        }
        try self.pumpTx(dcd);
        return written;
    }

    /// Read received bytes from the RX ring and re-arm Bulk OUT if room opened.
    pub fn read(self: *CdcAcmDevice, dcd: Dcd, out: []u8) usize {
        var count: usize = 0;
        while (count < out.len and self.rx_len > 0) : (count += 1) {
            out[count] = self.rx_ring[self.rx_head];
            self.rx_head = (self.rx_head + 1) % ring_cap;
            self.rx_len -= 1;
        }
        if (self.configured and !self.rx_armed and (ring_cap - self.rx_len) >= self.cfg.bulk_mps) {
            self.armRx(dcd);
        }
        return count;
    }

    pub fn rxAvailable(self: *const CdcAcmDevice) usize {
        return self.rx_len;
    }

    /// Send a 10-byte CDC SERIAL_STATE notification (bNotification = 0x20) over Interrupt IN.
    pub fn sendSerialState(self: *CdcAcmDevice, dcd: Dcd, uart_state_bitmap: u16) UsbError!void {
        if (!self.configured) return error.InvalidState;
        self.notif_buf[0] = ch9.makeRequestType(.in, .class, .interface);
        self.notif_buf[1] = 0x20; // SERIAL_STATE
        std.mem.writeInt(u16, self.notif_buf[2..4], 0, .little);
        std.mem.writeInt(u16, self.notif_buf[4..6], self.cfg.comm_iface, .little);
        std.mem.writeInt(u16, self.notif_buf[6..8], 2, .little);
        std.mem.writeInt(u16, self.notif_buf[8..10], uart_state_bitmap, .little);
        try dcd.queueIn(self.cfg.ep_notif, &self.notif_buf);
    }

    fn pumpTx(self: *CdcAcmDevice, dcd: Dcd) UsbError!void {
        if (self.tx_busy or !self.configured) return;
        const mps: usize = @min(@as(usize, self.cfg.bulk_mps), max_pkt);
        if (self.tx_len == 0) {
            if (self.tx_need_zlp) {
                self.tx_need_zlp = false;
                self.tx_busy = true;
                try dcd.queueIn(self.cfg.ep_in, self.tx_pkt[0..0]);
            }
            return;
        }
        const chunk = @min(self.tx_len, mps);
        for (0..chunk) |i| {
            self.tx_pkt[i] = self.tx_ring[self.tx_head];
            self.tx_head = (self.tx_head + 1) % ring_cap;
        }
        self.tx_len -= chunk;
        self.tx_need_zlp = (chunk == mps and self.tx_len == 0);
        self.tx_busy = true;
        try dcd.queueIn(self.cfg.ep_in, self.tx_pkt[0..chunk]);
    }

    fn armRx(self: *CdcAcmDevice, dcd: Dcd) void {
        const mps: usize = @min(@as(usize, self.cfg.bulk_mps), max_pkt);
        if (dcd.queueOut(self.cfg.ep_out, self.rx_pkt[0..mps])) {
            self.rx_armed = true;
        } else |_| {
            self.rx_armed = false;
        }
    }

    const vtable = dev_stack.ClassDriver.VTable{
        .onConfigure = vtOnConfigure,
        .onDeconfigure = vtOnDeconfigure,
        .onReset = vtOnReset,
        .onSetInterface = vtOnSetInterface,
        .onControlSetup = vtOnControlSetup,
        .onControlOutData = vtOnControlOutData,
        .onXferComplete = vtOnXferComplete,
    };

    fn fromCtx(ctx: *anyopaque) *CdcAcmDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(ctx: *anyopaque, dcd: Dcd, _: u8) UsbError!void {
        const self = fromCtx(ctx);
        self.configured = true;
        self.tx_busy = false;
        self.tx_need_zlp = false;
        self.rx_armed = false;
        self.armRx(dcd);
    }

    fn vtOnDeconfigure(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.tx_busy = false;
        self.tx_need_zlp = false;
        self.rx_armed = false;
    }

    fn vtOnReset(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.line_state = .{};
        self.tx_head = 0;
        self.tx_tail = 0;
        self.tx_len = 0;
        self.tx_busy = false;
        self.tx_need_zlp = false;
        self.rx_head = 0;
        self.rx_tail = 0;
        self.rx_len = 0;
        self.rx_armed = false;
    }

    fn vtOnSetInterface(_: *anyopaque, _: Dcd, _: u8, _: u8) UsbError!bool {
        return false;
    }

    fn vtOnControlSetup(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        const self = fromCtx(ctx);
        if (setup.requestType() != .class or setup.recipient() != .interface) return .unhandled;
        if (setup.w_index != self.cfg.comm_iface) return .unhandled;

        switch (setup.b_request) {
            CdcRequest.set_line_coding => {
                if (setup.direction() != .out or setup.w_length != LineCoding.wire_len) return .stall;
                return .{ .recv_out = LineCoding.wire_len };
            },
            CdcRequest.get_line_coding => {
                if (setup.direction() != .in) return .stall;
                const n = self.line_coding.encode(resp_buf) catch return .stall;
                return .{ .send_in = resp_buf[0..n] };
            },
            CdcRequest.set_control_line_state => {
                if (setup.direction() != .out or setup.w_length != 0) return .stall;
                self.line_state = ControlLineState.fromWValue(setup.w_value);
                return .ack;
            },
            CdcRequest.send_break => {
                if (setup.direction() != .out or setup.w_length != 0) return .stall;
                self.last_break_ms = setup.w_value;
                return .ack;
            },
            else => return .stall,
        }
    }

    fn vtOnControlOutData(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        data: []const u8,
    ) dev_stack.ControlOutResult {
        const self = fromCtx(ctx);
        if (setup.b_request == CdcRequest.set_line_coding) {
            const lc = LineCoding.decode(data) catch return .stall;
            if (lc.data_bits < 5 or lc.data_bits > 8) return .stall;
            self.line_coding = lc;
            return .ack;
        }
        return .stall;
    }

    fn vtOnXferComplete(
        ctx: *anyopaque,
        dcd: Dcd,
        ep_addr: ch9.EndpointAddr,
        status: ch9.XferStatus,
        bytes: usize,
    ) void {
        const self = fromCtx(ctx);
        if (ep_addr.raw == self.cfg.ep_in.raw) {
            self.tx_busy = false;
            if (status == .ok) {
                self.pumpTx(dcd) catch {};
            }
        } else if (ep_addr.raw == self.cfg.ep_out.raw) {
            self.rx_armed = false;
            if (status == .ok) {
                const n = @min(bytes, self.rx_pkt.len);
                for (self.rx_pkt[0..n]) |b| {
                    if (self.rx_len >= ring_cap) break;
                    self.rx_ring[self.rx_tail] = b;
                    self.rx_tail = (self.rx_tail + 1) % ring_cap;
                    self.rx_len += 1;
                }
            }
            if (self.configured and (ring_cap - self.rx_len) >= self.cfg.bulk_mps) {
                self.armRx(dcd);
            }
        }
    }
};

test {
    _ = device_cdc_tests;
}

const device_cdc_tests = struct {
    const usb = @import("../root.zig");
    const cdc = usb.device.cdc_acm;
    const host_stack = usb.host.stack;
    const wire = usb.sim.wire_bus;

    test "CDC-ACM full enumeration, line coding, DTR/RTS, SERIAL_STATE, and bulk streaming with ZLP" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var cdc_dev: cdc.CdcAcmDevice = undefined;
        cdc_dev.initInPlace(.{});
        var cfg_buf: [128]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
        try cdc_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        const strings = [_][]const u8{ "RA8 Labs", "RA8 CDC-ACM", "SN-0001" };
        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
                .vendor_id = 0x045B,
                .product_id = 0x2001,
            },
            .config_desc = w.written(),
            .strings = &strings,
            .remote_wakeup_capable = true,
        });
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();

        const enum_dev = try hstack.enumerateRoot();
        try std.testing.expectEqual(@as(u16, 0x045B), enum_dev.device_desc.vendor_id);
        try std.testing.expectEqual(@as(u16, 0x2001), enum_dev.device_desc.product_id);
        try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);
        try std.testing.expect(cdc_dev.configured);

        // String descriptor readback.
        var sbuf: [32]u8 = undefined;
        const prod_len = try hstack.getStringAscii(enum_dev.address, 2, &sbuf);
        try std.testing.expectEqualStrings("RA8 CDC-ACM", sbuf[0..prod_len]);

        // Standard GET_STATUS / SET_FEATURE(REMOTE_WAKEUP) / CLEAR_FEATURE.
        var st_buf: [2]u8 = undefined;
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(ch9.FeatureSelector.device_remote_wakeup),
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        const st = try hstack.hcd.controlIn(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = 0,
            .w_length = 2,
        }, &st_buf);
        try std.testing.expectEqual(@as(u16, 0x0002), std.mem.readInt(u16, st[0..2], .little));

        // CDC GET_LINE_CODING default (115200 8N1) -> SET_LINE_CODING (921600 8N1) -> verify.
        var lc_raw: [7]u8 = undefined;
        const got_lc = try hstack.hcd.controlIn(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = cdc.CdcRequest.get_line_coding,
            .w_value = 0,
            .w_index = 0,
            .w_length = 7,
        }, &lc_raw);
        const lc_def = try cdc.LineCoding.decode(got_lc);
        try std.testing.expectEqual(@as(u32, 115200), lc_def.baud_rate);

        const new_lc = cdc.LineCoding{ .baud_rate = 921600, .stop_bits = 0, .parity = 0, .data_bits = 8 };
        _ = try new_lc.encode(&lc_raw);
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = cdc.CdcRequest.set_line_coding,
            .w_value = 0,
            .w_index = 0,
            .w_length = 7,
        }, &lc_raw);
        try std.testing.expectEqual(@as(u32, 921600), cdc_dev.line_coding.baud_rate);

        // Invalid line coding (data_bits=3) stalls EP0.
        lc_raw[6] = 3;
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = cdc.CdcRequest.set_line_coding,
            .w_value = 0,
            .w_index = 0,
            .w_length = 7,
        }, &lc_raw));

        // SET_CONTROL_LINE_STATE (DTR=1, RTS=1) & SEND_BREAK.
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = cdc.CdcRequest.set_control_line_state,
            .w_value = 0x0003,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expect(cdc_dev.line_state.dtr and cdc_dev.line_state.rts);

        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = cdc.CdcRequest.send_break,
            .w_value = 250,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(@as(u16, 250), cdc_dev.last_break_ms);

        // Interrupt IN SERIAL_STATE notification.
        const pipe_notif = try hstack.hcd.openPipe(.{
            .dev_addr = enum_dev.address,
            .ep_addr = cdc_dev.cfg.ep_notif,
            .xfer_type = .interrupt,
            .max_packet_size = 16,
        });
        try cdc_dev.sendSerialState(node.dcd(), 0x0003); // DCD | DSR
        var notif_rx: [16]u8 = undefined;
        const nn = try hstack.hcd.interruptIn(pipe_notif, &notif_rx);
        try std.testing.expectEqual(@as(usize, 10), nn);
        try std.testing.expectEqual(@as(u8, 0x20), notif_rx[1]);
        try std.testing.expectEqual(@as(u16, 0x0003), std.mem.readInt(u16, notif_rx[8..10], .little));

        // Bulk OUT (host -> device) and Bulk IN (device -> host, exact 64B MPS + ZLP).
        const pipe_out = try hstack.hcd.openPipe(.{
            .dev_addr = enum_dev.address,
            .ep_addr = cdc_dev.cfg.ep_out,
            .xfer_type = .bulk,
            .max_packet_size = 64,
        });
        const pipe_in = try hstack.hcd.openPipe(.{
            .dev_addr = enum_dev.address,
            .ep_addr = cdc_dev.cfg.ep_in,
            .xfer_type = .bulk,
            .max_packet_size = 64,
        });

        const msg_out = "hello from usb host over cdc-acm!";
        _ = try hstack.hcd.bulkOut(pipe_out, msg_out);
        var dev_rx: [64]u8 = undefined;
        const rn = cdc_dev.read(node.dcd(), &dev_rx);
        try std.testing.expectEqualStrings(msg_out, dev_rx[0..rn]);

        var exact64: [64]u8 = undefined;
        for (&exact64, 0..) |*b, idx| b.* = @intCast(idx);
        try std.testing.expectEqual(@as(usize, 64), try cdc_dev.write(node.dcd(), &exact64));

        var host_rx: [64]u8 = undefined;
        const got1 = try hstack.hcd.bulkIn(pipe_in, &host_rx);
        try std.testing.expectEqual(@as(usize, 64), got1);
        try std.testing.expectEqualSlices(u8, &exact64, &host_rx);
        // Exact-MPS write must queue a trailing ZLP!
        const got_zlp = try hstack.hcd.bulkIn(pipe_in, &host_rx);
        try std.testing.expectEqual(@as(usize, 0), got_zlp);
    }

    test "CdcAcmDevice.initInPlace resets dirty storage identically to init" {
        const cfg: cdc.CdcAcmConfig = .{ .bulk_mps = 512, .comm_iface = 2, .data_iface = 3 };
        const ref = cdc.CdcAcmDevice.init(cfg);
        var dev: cdc.CdcAcmDevice = undefined;
        @memset(std.mem.asBytes(&dev), 0xA5);
        dev.initInPlace(cfg);
        try std.testing.expectEqualDeep(ref, dev);
    }
};
