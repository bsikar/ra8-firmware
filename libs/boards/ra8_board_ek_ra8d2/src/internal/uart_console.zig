//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The J-Link OB VCOM serial bridge (board UM Table 13, p 24): SCI8 out on
//! PD02/PD03, the only console the board has before an application brings up
//! one of its own.
//!
//! The baud generator is fed by PCLKA on RA8D2 (chip HUM Ch 38.2 "SCI
//! registers"), not PCLKB as on the lower-end RA parts, and the rate is read
//! from CGC at init rather than assumed. Assuming it was the bug behind every
//! garbled-UART report from an app that retunes its clock tree: the BRR came
//! out for 60 MHz against a real 125 MHz clock, so the line ran twice too fast.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

/// Where the console sits on this board, and what it needs to work.
pub const Console = struct {
    /// PD02/PD03 route to SCI8, verified on real EK-RA8D2 v1 silicon.
    pub const sci_channel: u8 = 8;
    /// PD02 TXD, chip coordinate P1302.
    pub const pin_txd: u16 = vocab.Pin.pack(13, 2);
    /// PD03 RXD, chip coordinate P1303.
    pub const pin_rxd: u16 = vocab.Pin.pack(13, 3);
    /// Floor for a usable 115200 BRR. Set above MOCO (~8 MHz), which the chip
    /// sits on before CGC runs, and well below the 125 MHz PLL1 target, so a
    /// different clock tree can still bring the console up.
    pub const min_pclka_hz: u32 = 16_000_000;
};

/// True once `init` has configured SCI8 and routed the two pins. The write,
/// read and flush paths refuse while it is false, so no caller can drive an
/// unconfigured channel.
var console_up: bool = false;

/// Whether the console has ever come up. Published as a predicate rather than
/// a mutable flag: a caller can ask, and cannot lie about it.
pub fn isUp() bool {
    return console_up;
}

/// Configure SCI8 and route PD02/PD03 for the console.
pub fn init(baud: u32) u16 {
    if (baud == 0) return vocab.Err.invalid_arg;

    var pclka_hz: u32 = 0;
    const clock_err = hal.ra8_cgc_get_clock_hz(vocab.ClockId.pclka, &pclka_hz);
    if (clock_err != vocab.Err.ok) return clock_err;
    if (pclka_hz < Console.min_pclka_hz) return vocab.Err.not_initialized;

    // PSEL 00100b covers SCI async TXD/RXD per the chip HUM Multiplexed Pin
    // Function Selector.
    const txd_err = hal.ra8_pfs_route_peripheral(
        Console.pin_txd,
        vocab.Psel.sci_async,
        "ra8_board.uart.console.txd",
    );
    if (txd_err != vocab.Err.ok) return txd_err;
    const rxd_err = hal.ra8_pfs_route_peripheral(
        Console.pin_rxd,
        vocab.Psel.sci_async,
        "ra8_board.uart.console.rxd",
    );
    if (rxd_err != vocab.Err.ok) return rxd_err;

    const cfg: hal.SciCfg = .{
        .baud = baud,
        .data_bits = hal.Sci.data_8,
        .parity = hal.Sci.parity_none,
        .stop_bits = hal.Sci.stop_1,
        .pclk_hz = pclka_hz,
    };
    const sci_err = hal.ra8_sci_init(Console.sci_channel, &cfg);
    if (sci_err != vocab.Err.ok) return sci_err;

    console_up = true;
    return vocab.Err.ok;
}

/// Write the whole slice to the console, blocking until the SCI takes it.
pub fn write(data: []const u8) u16 {
    if (!console_up) return vocab.Err.not_initialized;
    return hal.ra8_sci_write_polling(Console.sci_channel, data.ptr, @intCast(data.len));
}

/// Drain whatever the console has, without blocking for more.
///
/// Pulls bytes while the SCI keeps reporting one, and stops the moment it does
/// not. The slice bounds the loop. Returns the filled prefix of `out`; an empty
/// prefix means nothing had arrived, which is not an error.
pub fn read(out: []u8) struct { err: u16, filled: usize } {
    if (!console_up) return .{ .err = vocab.Err.not_initialized, .filled = 0 };
    for (out, 0..) |*slot, i| {
        var byte: u8 = 0;
        if (hal.ra8_sci_getc_polling(Console.sci_channel, &byte) != vocab.Err.ok) {
            return .{ .err = vocab.Err.ok, .filled = i };
        }
        slot.* = byte;
    }
    return .{ .err = vocab.Err.ok, .filled = out.len };
}

/// Spin until the console's transmit path has drained to the wire. Lets a
/// panic path flush its failure log before WFI gates the SCI clock.
pub fn flush() u16 {
    if (!console_up) return vocab.Err.not_initialized;
    return hal.ra8_sci_flush(Console.sci_channel);
}

test "a zero baud is refused before anything is read or routed" {
    reset();
    try std.testing.expectEqual(@as(u32, 0x103), uart.init(0));
    try std.testing.expectEqual(@as(usize, 0), routed_len);
}

const std = @import("std");
const uart = @This();

const SciCfg = uart.hooks.SciCfg;

var test_pclka_hz: u32 = 125_000_000;
var clock_result: u16 = 0;
var route_result: u16 = 0;
var routed: [4]u16 = undefined;
var routed_len: usize = 0;
var sci_result: u16 = 0;
var last_cfg: SciCfg = undefined;
var written: [32]u8 = undefined;
var written_len: usize = 0;
var rx_queue: []const u8 = &.{};
var rx_taken: usize = 0;
var flush_calls: usize = 0;

fn mockCgcGetClockHz(id: u8, out_hz: *u32) u16 {
    _ = id;
    out_hz.* = test_pclka_hz;
    return clock_result;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    _ = psel;
    _ = owner;
    routed[routed_len] = pin;
    routed_len += 1;
    return route_result;
}

fn mockSciInit(channel: u8, cfg: *const SciCfg) u16 {
    _ = channel;
    last_cfg = cfg.*;
    return sci_result;
}

fn mockSciWritePolling(channel: u8, data: [*]const u8, len: u32) u16 {
    _ = channel;
    for (data[0..len]) |byte| {
        written[written_len] = byte;
        written_len += 1;
    }
    return 0;
}

fn mockSciGetcPolling(channel: u8, out_byte: *u8) u16 {
    _ = channel;
    if (rx_taken >= rx_queue.len) return 0x10B;
    out_byte.* = rx_queue[rx_taken];
    rx_taken += 1;
    return 0;
}

fn mockSciFlush(channel: u8) u16 {
    _ = channel;
    flush_calls += 1;
    return 0;
}

fn reset() void {
    uart.setHooks(.{
        .cgc_get_clock_hz = &mockCgcGetClockHz,
        .pfs_route_peripheral = &mockPfsRoute,
        .sci_init = &mockSciInit,
        .sci_write_polling = &mockSciWritePolling,
        .sci_getc_polling = &mockSciGetcPolling,
        .sci_flush = &mockSciFlush,
    });
    test_pclka_hz = 125_000_000;
    clock_result = 0;
    route_result = 0;
    routed_len = 0;
    sci_result = 0;
    written_len = 0;
    rx_queue = &.{};
    rx_taken = 0;
    flush_calls = 0;
}

/// Puts the console in the state a board that booted properly would leave it.
fn bringUp() !void {
    reset();
    try std.testing.expectEqual(@as(u32, 0), uart.init(115200));
}

test "init routes TXD then RXD and hands the live PCLKA to the SCI" {
    try bringUp();
    try std.testing.expectEqual(@as(usize, 2), routed_len);
    try std.testing.expectEqual(uart.Console.pin_txd, routed[0]);
    try std.testing.expectEqual(uart.Console.pin_rxd, routed[1]);
    try std.testing.expectEqual(@as(u32, 115200), last_cfg.baud);
    try std.testing.expectEqual(@as(u32, 125_000_000), last_cfg.pclk_hz);
    try std.testing.expectEqual(@as(u8, 8), last_cfg.data_bits);
    try std.testing.expectEqual(@as(u8, 0), last_cfg.parity);
    try std.testing.expectEqual(@as(u8, 0), last_cfg.stop_bits);
    try std.testing.expect(uart.isUp());
}

test "a BRR computed from whatever CGC settled on, not from a constant" {
    reset();
    test_pclka_hz = 48_000_000;
    try std.testing.expectEqual(@as(u32, 0), uart.init(115200));
    try std.testing.expectEqual(@as(u32, 48_000_000), last_cfg.pclk_hz);
}

test "a tree still on MOCO is refused and nothing is routed" {
    reset();
    test_pclka_hz = 8_000_000;
    try std.testing.expectEqual(@as(u32, 0x10F), uart.init(115200));
    try std.testing.expectEqual(@as(usize, 0), routed_len);
}

test "a failed pin route stops the init before the SCI is configured" {
    reset();
    route_result = 0x106;
    try std.testing.expectEqual(@as(u32, 0x106), uart.init(115200));
    try std.testing.expectEqual(@as(usize, 1), routed_len);
}

test "a failed SCI init propagates" {
    reset();
    sci_result = 0x10B;
    try std.testing.expectEqual(@as(u32, 0x10B), uart.init(115200));
}

test "write forwards the whole slice once the console is up" {
    try bringUp();
    try std.testing.expectEqual(@as(u32, 0), uart.write("hi"));
    try std.testing.expectEqualStrings("hi", written[0..written_len]);
}

test "read drains what the SCI has and stops at the first empty poll" {
    try bringUp();
    rx_queue = "ab";
    var buf: [4]u8 = undefined;
    const result = uart.read(&buf);
    try std.testing.expectEqual(@as(u32, 0), result.err);
    try std.testing.expectEqual(@as(usize, 2), result.filled);
    try std.testing.expectEqualStrings("ab", buf[0..result.filled]);
}

test "read fills no more than the slice it was given" {
    try bringUp();
    rx_queue = "abcdef";
    var buf: [3]u8 = undefined;
    const result = uart.read(&buf);
    try std.testing.expectEqual(@as(usize, 3), result.filled);
    try std.testing.expectEqualStrings("abc", buf[0..result.filled]);
}

test "nothing available is ok with an empty prefix, not an error" {
    try bringUp();
    var buf: [4]u8 = undefined;
    const result = uart.read(&buf);
    try std.testing.expectEqual(@as(u32, 0), result.err);
    try std.testing.expectEqual(@as(usize, 0), result.filled);
}

test "flush defers to the SCI once the console is up" {
    try bringUp();
    try std.testing.expectEqual(@as(u32, 0), uart.flush());
    try std.testing.expectEqual(@as(usize, 1), flush_calls);
}

test "the console lives on SCI8 at PD02/PD03 with a 16 MHz PCLKA floor" {
    try std.testing.expectEqual(@as(u8, 8), uart.Console.sci_channel);
    try std.testing.expectEqual(@as(u16, 0x0D02), uart.Console.pin_txd);
    try std.testing.expectEqual(@as(u16, 0x0D03), uart.Console.pin_rxd);
    try std.testing.expectEqual(@as(u32, 16_000_000), uart.Console.min_pclka_hz);
}
