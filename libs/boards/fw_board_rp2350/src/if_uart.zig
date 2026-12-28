//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RP2350 PL011 UART0/UART1 HAL adapter implementing `fw_if_api.uart` and
//! `fw_if.stream` (RA8FW-1829).

const std = @import("std");
const builtin = @import("builtin");
const fw_if_api = @import("fw_if_api");
const fw_if = @import("fw_if");

const core = fw_if_api.err;
const uart = fw_if_api.uart;
const stream = fw_if.stream;

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

pub const instance_count: usize = 2;
pub const default_peri_clk_hz: u32 = 150_000_000;

/// RP2350 PL011 UART0/UART1 register map (RP2350 Datasheet Ch. 12.1).
pub const regs = struct {
    pub const uart0_base: usize = 0x4007_0000;
    pub const uart1_base: usize = 0x4007_8000;

    pub const dr_off: usize = 0x000;
    pub const fr_off: usize = 0x018;
    pub const ibrd_off: usize = 0x024;
    pub const fbrd_off: usize = 0x028;
    pub const lcr_h_off: usize = 0x02C;
    pub const cr_off: usize = 0x030;

    pub const fr_txff: u32 = 1 << 5;
    pub const fr_rxfe: u32 = 1 << 4;
    pub const fr_busy: u32 = 1 << 3;

    pub const lcr_fen: u32 = 1 << 4;
    pub const lcr_stp2: u32 = 1 << 3;
    pub const lcr_eps: u32 = 1 << 2;
    pub const lcr_pen: u32 = 1 << 1;
    pub const lcr_wlen_7: u32 = 0b10 << 5;
    pub const lcr_wlen_8: u32 = 0b11 << 5;

    pub const cr_uarten_txe_rxe: u32 = (1 << 0) | (1 << 8) | (1 << 9);

    pub fn baseFor(index: u8) ?usize {
        return switch (index) {
            0 => uart0_base,
            1 => uart1_base,
            else => null,
        };
    }
};

pub const BaudDivisors = struct {
    ibrd: u16,
    fbrd: u6,
};

/// Compute PL011 integer (`IBRD`) and 6-bit fractional (`FBRD`) divisors:
/// `div = (8 * peri_clk_hz / baud) + 1`, `ibrd = div >> 7`, `fbrd = (div & 0x7F) >> 1`.
fn computeBaudDivisors(peri_clk_hz: u32, baud: u32) ?BaudDivisors {
    if (peri_clk_hz == 0 or baud == 0) return null;
    const baud_div: u64 = (@as(u64, peri_clk_hz) * 8) / @as(u64, baud) + 1;
    const ibrd_full = baud_div >> 7;
    if (ibrd_full == 0 or ibrd_full > 0xFFFF) return null;
    return .{
        .ibrd = @intCast(ibrd_full),
        .fbrd = @intCast((baud_div & 0x7F) >> 1),
    };
}

/// Encode `fw_if_api.uart.Config` into PL011 `UARTLCR_H`.
fn encodeLcrH(cfg: uart.Config) ?u32 {
    var lcr: u32 = regs.lcr_fen;
    lcr |= switch (cfg.data_bits) {
        uart.DataBits.seven => regs.lcr_wlen_7,
        uart.DataBits.eight => regs.lcr_wlen_8,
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
        uart.StopBits.two => lcr |= regs.lcr_stp2,
        else => return null,
    }
    return lcr;
}

pub const RingBuf = struct {
    buf: [128]u8 = @splat(0),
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
    peri_clk_hz: u32 = default_peri_clk_hz,
    configured: [instance_count]bool = @splat(false),
    last_lcr_h: [instance_count]u32 = @splat(0),
    last_ibrd: [instance_count]u16 = @splat(0),
    last_fbrd: [instance_count]u6 = @splat(0),
    tx_log: [instance_count]RingBuf = @splat(.{}),
    rx_queue: [instance_count]RingBuf = @splat(.{}),
    stream_uart_index: u8 = 0,
    hardware_mmio: bool = is_cortex_m33,

    pub fn init(peri_clk_hz: u32, hardware_mmio: bool) Controller {
        return .{
            .peri_clk_hz = peri_clk_hz,
            .hardware_mmio = hardware_mmio and is_cortex_m33,
        };
    }

    pub fn bind(self: *Controller, out: *uart.Uart) core.Err {
        return uart.bind(out, &vtable, self);
    }

    pub fn asStream(self: *Controller) stream.Stream {
        return .{ .iface = &stream_vtable, .ctx = self };
    }

    pub fn configurePort(self: *Controller, index: u8, cfg: uart.Config) core.Err {
        const base = regs.baseFor(index) orelse return core.err_not_found;
        const div = computeBaudDivisors(self.peri_clk_hz, cfg.baud) orelse return core.err_invalid_arg;
        const lcr = encodeLcrH(cfg) orelse return core.err_invalid_arg;

        self.last_ibrd[index] = div.ibrd;
        self.last_fbrd[index] = div.fbrd;
        self.last_lcr_h[index] = lcr;
        self.configured[index] = true;

        if (self.hardware_mmio) {
            @as(*volatile u32, @ptrFromInt(base + regs.cr_off)).* = 0;
            @as(*volatile u32, @ptrFromInt(base + regs.ibrd_off)).* = div.ibrd;
            @as(*volatile u32, @ptrFromInt(base + regs.fbrd_off)).* = div.fbrd;
            @as(*volatile u32, @ptrFromInt(base + regs.lcr_h_off)).* = lcr;
            @as(*volatile u32, @ptrFromInt(base + regs.cr_off)).* = regs.cr_uarten_txe_rxe;
        }
        return core.ok;
    }

    pub fn writeBytes(self: *Controller, index: u8, bytes: []const u8) core.Err {
        const base = regs.baseFor(index) orelse return core.err_not_found;
        if (!self.configured[index]) return core.err_invalid_state;

        for (0..bytes.len) |i| {
            const b = bytes[i];
            if (self.hardware_mmio) {
                while ((@as(*volatile u32, @ptrFromInt(base + regs.fr_off)).* & regs.fr_txff) != 0) {}
                @as(*volatile u32, @ptrFromInt(base + regs.dr_off)).* = b;
            } else {
                self.tx_log[index].push(b);
            }
        }
        return core.ok;
    }

    pub fn readBytes(self: *Controller, index: u8, out: []u8, out_count: *usize) core.Err {
        const base = regs.baseFor(index) orelse return core.err_not_found;
        if (!self.configured[index]) return core.err_invalid_state;

        var n: usize = 0;
        while (n < out.len) {
            if (self.hardware_mmio) {
                if ((@as(*volatile u32, @ptrFromInt(base + regs.fr_off)).* & regs.fr_rxfe) != 0) break;
                out[n] = @truncate(@as(*volatile u32, @ptrFromInt(base + regs.dr_off)).*);
                n += 1;
            } else {
                const byte = self.rx_queue[index].pop() orelse break;
                out[n] = byte;
                n += 1;
            }
        }
        out_count.* = n;
        return core.ok;
    }
};

fn ifaceConfigure(ctx: ?*anyopaque, index: u8, cfg: uart.Config) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.configurePort(index, cfg);
}

fn ifaceWrite(ctx: ?*anyopaque, index: u8, bytes: ?[*]const u8, len: usize) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    const ptr = bytes orelse return core.err_invalid_arg;
    return ctrl.writeBytes(index, ptr[0..len]);
}

fn ifaceRead(
    ctx: ?*anyopaque,
    index: u8,
    out: ?[*]u8,
    len: usize,
    out_count: ?*usize,
) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    const ptr = out orelse return core.err_invalid_arg;
    return ctrl.readBytes(
        index,
        ptr[0..len],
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
    const rc = ctrl.writeBytes(ctrl.stream_uart_index, ptr[0..len]);
    if (rc == core.ok) {
        if (out_written) |slot| slot.* = len;
    }
    return rc;
}

fn streamFlush(ctx: ?*anyopaque) callconv(.c) u16 {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return stream.err_null_ptr));
    if (ctrl.hardware_mmio) {
        if (regs.baseFor(ctrl.stream_uart_index)) |base| {
            while ((@as(*volatile u32, @ptrFromInt(base + regs.fr_off)).* & regs.fr_busy) != 0) {}
        }
    }
    return core.ok;
}

pub const stream_vtable: stream.Iface = .{
    .write = &streamWrite,
    .flush = &streamFlush,
};

test "PL011 baud divisor calculation matches 150 MHz @ 115200 baud" {
    const d = computeBaudDivisors(150_000_000, 115_200).?;
    try std.testing.expectEqual(@as(u16, 81), d.ibrd);
    try std.testing.expectEqual(@as(u6, 24), d.fbrd);
    try std.testing.expect(computeBaudDivisors(0, 115_200) == null);
}

test "RP2350 UART adapter binds to fw_if_api.uart and fw_if.stream" {
    var ctrl = Controller.init(default_peri_clk_hz, false);
    var handle: uart.Uart = .{ .iface = null, .ctx = null, .bound = false };
    try std.testing.expectEqual(core.ok, ctrl.bind(&handle));

    const cfg: uart.Config = .{
        .baud = 115_200,
        .data_bits = uart.DataBits.eight,
        .parity = uart.Parity.none,
        .stop_bits = uart.StopBits.one,
    };
    try std.testing.expectEqual(core.ok, uart.configure(&handle, 0, cfg));
    try std.testing.expectEqual(core.err_not_found, uart.configure(&handle, 3, cfg));

    const msg = "RP2350 OK";
    try std.testing.expectEqual(core.ok, uart.write(&handle, 0, msg.ptr, msg.len));
    try std.testing.expectEqualSlices(u8, msg, ctrl.tx_log[0].buf[0..ctrl.tx_log[0].len]);

    // Queue RX bytes and read back through neutral facade.
    ctrl.rx_queue[0].push('A');
    ctrl.rx_queue[0].push('B');
    var rx_buf: [4]u8 = @splat(0);
    var got: usize = 0;
    try std.testing.expectEqual(core.ok, uart.read(&handle, 0, &rx_buf, rx_buf.len, &got));
    try std.testing.expectEqual(@as(usize, 2), got);
    try std.testing.expectEqualSlices(u8, "AB", rx_buf[0..2]);

    // Stream facade write.
    const st = ctrl.asStream();
    var written: u32 = 0;
    const tag = "!";
    try std.testing.expectEqual(core.ok, stream.dispatchWrite(&st, tag.ptr, 1, &written));
    try std.testing.expectEqual(@as(u32, 1), written);
    try std.testing.expectEqual(core.ok, stream.dispatchFlush(&st));
}

test "inline uart encodeLcrH encodes parity/stop bits and rejects invalid framing" {
    const cfg_8n1 = uart.Config{ .baud = 115_200, .data_bits = uart.DataBits.eight, .parity = uart.Parity.none, .stop_bits = uart.StopBits.one };
    const cfg_7e2 = uart.Config{ .baud = 115_200, .data_bits = uart.DataBits.seven, .parity = uart.Parity.even, .stop_bits = uart.StopBits.two };
    const cfg_bad = uart.Config{ .baud = 115_200, .data_bits = 99, .parity = uart.Parity.none, .stop_bits = uart.StopBits.one };
    try std.testing.expectEqual(regs.lcr_fen | regs.lcr_wlen_8, encodeLcrH(cfg_8n1).?);
    try std.testing.expectEqual(regs.lcr_fen | regs.lcr_wlen_7 | regs.lcr_pen | regs.lcr_eps | regs.lcr_stp2, encodeLcrH(cfg_7e2).?);
    try std.testing.expect(encodeLcrH(cfg_bad) == null);
}
