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

pub const UsbError = ch9.UsbError;
pub const Dcd = dcd_mod.Dcd;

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
