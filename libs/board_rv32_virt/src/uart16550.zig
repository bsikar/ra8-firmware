//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! QEMU `virt` NS16550A UART0 driver (`0x1000_0000`) implementing both direct
//! polling console I/O and the neutral `libs/if` `fw_if_api.uart` +
//! `fw_if.stream` interfaces (RA8FW-1830).

const std = @import("std");
const builtin = @import("builtin");
const fw_if_api = @import("fw_if_api");
const fw_if = @import("fw_if");

const core = fw_if_api.err;
const uart = fw_if_api.uart;
const stream = fw_if.stream;

pub const is_riscv32_target: bool =
    builtin.target.cpu.arch == .riscv32 and builtin.target.os.tag == .freestanding;

pub const regs = struct {
    pub const uart0_base: usize = 0x1000_0000;

    pub const rbr_thr_dll: usize = 0;
    pub const ier_dlm: usize = 1;
    pub const iir_fcr: usize = 2;
    pub const lcr: usize = 3;
    pub const mcr: usize = 4;
    pub const lsr: usize = 5;

    pub const lcr_wls_7: u8 = 0x02;
    pub const lcr_wls_8: u8 = 0x03;
    pub const lcr_stb_2: u8 = 1 << 2;
    pub const lcr_pen: u8 = 1 << 3;
    pub const lcr_eps: u8 = 1 << 4;
    pub const lcr_dlab: u8 = 1 << 7;

    pub const fcr_enable_clear: u8 = 0x07;
    pub const lsr_dr: u8 = 1 << 0;
    pub const lsr_thre: u8 = 1 << 5;
    pub const lsr_temt: u8 = 1 << 6;
};

pub const default_clk_hz: u32 = 3_686_400;

pub fn computeDivisor(clk_hz: u32, baud: u32) ?u16 {
    if (clk_hz == 0 or baud == 0) return null;
    const div = clk_hz / (16 * baud);
    if (div == 0 or div > 0xFFFF) return null;
    return @intCast(div);
}

pub fn encodeLcr(cfg: uart.Config) ?u8 {
    var lcr: u8 = switch (cfg.data_bits) {
        uart.DataBits.seven => regs.lcr_wls_7,
        uart.DataBits.eight => regs.lcr_wls_8,
        else => return null,
    };
    switch (cfg.parity) {
        uart.Parity.none => {},
        uart.Parity.even => lcr |= regs.lcr_pen | regs.lcr_eps,
        uart.Parity.odd => lcr |= regs.lcr_pen,
        else => return null,
    }
    switch (cfg.stop_bits) {
        uart.StopBits.one => {},
        uart.StopBits.two => lcr |= regs.lcr_stb_2,
        else => return null,
    }
    return lcr;
}

pub const RingBuf = struct {
    buf: [256]u8 = @splat(0),
    len: usize = 0,

    pub fn push(self: *RingBuf, byte: u8) void {
        if (self.len < self.buf.len) {
            self.buf[self.len] = byte;
            self.len += 1;
        }
    }

    pub fn pop(self: *RingBuf) ?u8 {
        if (self.len == 0) return null;
        const b = self.buf[0];
        for (1..self.len) |i| self.buf[i - 1] = self.buf[i];
        self.len -= 1;
        return b;
    }
};

pub const Controller = struct {
    base_addr: usize = regs.uart0_base,
    clk_hz: u32 = default_clk_hz,
    configured: bool = false,
    last_lcr: u8 = 0,
    last_divisor: u16 = 0,
    tx_log: RingBuf = .{},
    rx_queue: RingBuf = .{},
    hardware_mmio: bool = is_riscv32_target,

    pub fn init(hardware_mmio: bool) Controller {
        return .{ .hardware_mmio = hardware_mmio and is_riscv32_target };
    }

    pub fn bind(self: *Controller, out: *uart.Uart) core.Err {
        return uart.bind(out, &vtable, self);
    }

    pub fn asStream(self: *Controller) stream.Stream {
        return .{ .iface = &stream_vtable, .ctx = self };
    }

    inline fn regRead(self: *const Controller, offset: usize) u8 {
        return @as(*volatile u8, @ptrFromInt(self.base_addr + offset)).*;
    }

    inline fn regWrite(self: *const Controller, offset: usize, val: u8) void {
        @as(*volatile u8, @ptrFromInt(self.base_addr + offset)).* = val;
    }

    pub fn configurePort(self: *Controller, index: u8, cfg: uart.Config) core.Err {
        if (index != 0) return core.err_not_found;
        const div = computeDivisor(self.clk_hz, cfg.baud) orelse return core.err_invalid_arg;
        const lcr = encodeLcr(cfg) orelse return core.err_invalid_arg;

        self.last_divisor = div;
        self.last_lcr = lcr;
        self.configured = true;

        if (self.hardware_mmio) {
            self.regWrite(regs.ier_dlm, 0x00);
            self.regWrite(regs.lcr, regs.lcr_dlab);
            self.regWrite(regs.rbr_thr_dll, @truncate(div));
            self.regWrite(regs.ier_dlm, @truncate(div >> 8));
            self.regWrite(regs.lcr, lcr);
            self.regWrite(regs.iir_fcr, regs.fcr_enable_clear);
        }
        return core.ok;
    }

    pub fn writeBytes(self: *Controller, index: u8, bytes: [*]const u8, len: usize) core.Err {
        if (index != 0) return core.err_not_found;
        if (!self.configured) return core.err_invalid_state;

        for (0..len) |i| {
            const b = bytes[i];
            if (self.hardware_mmio) {
                while ((self.regRead(regs.lsr) & regs.lsr_thre) == 0) {}
                self.regWrite(regs.rbr_thr_dll, b);
            } else {
                self.tx_log.push(b);
            }
        }
        return core.ok;
    }

    pub fn readBytes(self: *Controller, index: u8, out: [*]u8, len: usize, out_count: *usize) core.Err {
        if (index != 0) return core.err_not_found;
        if (!self.configured) return core.err_invalid_state;

        var n: usize = 0;
        while (n < len) {
            if (self.hardware_mmio) {
                if ((self.regRead(regs.lsr) & regs.lsr_dr) == 0) break;
                out[n] = self.regRead(regs.rbr_thr_dll);
                n += 1;
            } else {
                const byte = self.rx_queue.pop() orelse break;
                out[n] = byte;
                n += 1;
            }
        }
        out_count.* = n;
        return core.ok;
    }

    pub fn writeSlice(self: *Controller, text: []const u8) void {
        _ = self.writeBytes(0, text.ptr, text.len);
    }
};

fn ifaceConfigure(ctx: ?*anyopaque, index: u8, cfg: uart.Config) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.configurePort(index, cfg);
}

fn ifaceWrite(ctx: ?*anyopaque, index: u8, bytes: ?[*]const u8, len: usize) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.writeBytes(index, bytes orelse return core.err_invalid_arg, len);
}

fn ifaceRead(
    ctx: ?*anyopaque,
    index: u8,
    out: ?[*]u8,
    len: usize,
    out_count: ?*usize,
) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.readBytes(
        index,
        out orelse return core.err_invalid_arg,
        len,
        out_count orelse return core.err_invalid_arg,
    );
}

pub const vtable: uart.Iface = .{
    .configure = &ifaceConfigure,
    .write = &ifaceWrite,
    .read = &ifaceRead,
};

fn streamWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) callconv(.c) u16 {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return stream.err_null_ptr));
    const ptr = buf orelse return stream.err_null_ptr;
    const rc = ctrl.writeBytes(0, ptr, len);
    if (rc == core.ok) {
        if (out_written) |slot| slot.* = len;
    }
    return rc;
}

fn streamFlush(ctx: ?*anyopaque) callconv(.c) u16 {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return stream.err_null_ptr));
    if (ctrl.hardware_mmio) {
        while ((ctrl.regRead(regs.lsr) & regs.lsr_temt) == 0) {}
    }
    return core.ok;
}

pub const stream_vtable: stream.Iface = .{
    .write = &streamWrite,
    .flush = &streamFlush,
};

// --- tests ---

test "NS16550A divisor and LCR encoding match standard 115200 8N1" {
    try std.testing.expectEqual(@as(u16, 2), computeDivisor(default_clk_hz, 115_200).?);
    const lcr = encodeLcr(.{
        .baud = 115_200,
        .data_bits = uart.DataBits.eight,
        .parity = uart.Parity.none,
        .stop_bits = uart.StopBits.one,
    }).?;
    try std.testing.expectEqual(regs.lcr_wls_8, lcr);
}

test "UART16550 binds to fw_if_api.uart and fw_if.stream" {
    var ctrl = Controller.init(false);
    var handle: uart.Uart = .{ .iface = null, .ctx = null, .bound = false };
    try std.testing.expectEqual(core.ok, ctrl.bind(&handle));

    try std.testing.expectEqual(core.ok, uart.configure(&handle, 0, .{
        .baud = 115_200,
        .data_bits = uart.DataBits.eight,
        .parity = uart.Parity.none,
        .stop_bits = uart.StopBits.one,
    }));
    try std.testing.expectEqual(core.err_not_found, uart.configure(&handle, 1, .{
        .baud = 115_200,
        .data_bits = uart.DataBits.eight,
        .parity = uart.Parity.none,
        .stop_bits = uart.StopBits.one,
    }));

    const msg = "RV32 OK";
    try std.testing.expectEqual(core.ok, uart.write(&handle, 0, msg.ptr, msg.len));
    try std.testing.expectEqualSlices(u8, msg, ctrl.tx_log.buf[0..ctrl.tx_log.len]);

    ctrl.rx_queue.push('Z');
    var rx: [2]u8 = @splat(0);
    var n: usize = 0;
    try std.testing.expectEqual(core.ok, uart.read(&handle, 0, &rx, rx.len, &n));
    try std.testing.expectEqual(@as(usize, 1), n);
    try std.testing.expectEqual(@as(u8, 'Z'), rx[0]);

    const st = ctrl.asStream();
    var written: u32 = 0;
    try std.testing.expectEqual(core.ok, stream.dispatchWrite(&st, msg.ptr, msg.len, &written));
    try std.testing.expectEqual(@as(u32, msg.len), written);
    try std.testing.expectEqual(core.ok, stream.dispatchFlush(&st));
}
