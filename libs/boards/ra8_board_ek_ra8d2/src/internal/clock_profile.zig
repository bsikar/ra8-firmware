//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! What this board routes, per clock-module kind, and the `fw_if_clock`
//! binding over it. Board index is the subscript, chip instance is the value:
//! an explicit list rather than a base and a stride, because the wired SCI
//! channels are scattered (0, 2, 7, 8) and no arithmetic reproduces them.

const clock = @import("clock_types.zig");
const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
const vocab = @import("vocab.zig");

pub const Err = vocab.Err;
pub const ErrCode = clock.ErrCode;
pub const Module = clock.Module;
pub const Kind = clock.Kind;
pub const FwClock = clock.FwClock;
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
pub const Iface = clock.FwClockIface;

fn errCode(err: u16) ErrCode {
    return @intCast(err);
}

/// Longest wired run on this board, which is the four SCI channels.
const max_wired = 4;

/// One kind's wiring: board index -> chip instance, in board order.
const Wiring = struct {
    count: u8 = 0,
    chip_index: [max_wired]u8 = @splat(0),
};

/// Each wired row takes its chip instance from the board constant that already
/// names that channel, so a connector that moves moves here with it.
///
/// uart 0..3 are SCI 0, 2, 7, 8: Pmod2 J25, Pmod1 J26, mikroBUS, and the
/// J-Link OB VCOM console. Ordered by chip instance so the numbering stays
/// stable as connectors are added, not by any notion of importance. i2c 0 is
/// RIIC1, the J35 camera SCCB bus; the touch panel is deliberately not a
/// second row, because it is I3C in I2C-compatible mode, a different block
/// with its own module-stop bit, and presenting it as I2C 1 would gate the
/// wrong peripheral. camera, display, ethernet and memory are single-instance
/// blocks, so board and chip numbering agree; the rows exist so the profile
/// answers for them rather than refusing. Absent on purpose because the board
/// routes none: spi (both Pmods take SPI from SCI in Simple-SPI mode), can,
/// adc, dac, usb, timer, pwm, dma, rtc, watchdog, crypto.
const wiring = blk: {
    var table: [Kind.count]Wiring = @splat(.{});
    table[Kind.core] = .{ .count = 1, .chip_index = .{ 0, 0, 0, 0 } };
    table[Kind.uart] = .{ .count = 4, .chip_index = .{ 0, 2, 7, 8 } };
    table[Kind.i2c] = .{ .count = 1, .chip_index = .{ 1, 0, 0, 0 } };
    table[Kind.sdhost] = .{ .count = 1, .chip_index = .{ 0, 0, 0, 0 } };
    table[Kind.camera] = .{ .count = 1, .chip_index = .{ 0, 0, 0, 0 } };
    table[Kind.display] = .{ .count = 1, .chip_index = .{ 0, 0, 0, 0 } };
    table[Kind.ethernet] = .{ .count = 1, .chip_index = .{ 0, 0, 0, 0 } };
    table[Kind.memory] = .{ .count = 1, .chip_index = .{ 0, 0, 0, 0 } };
    break :blk table;
};

fn kindValid(kind: u8) bool {
    return kind < Kind.count;
}

/// Translate a board-numbered module to the chip instance behind it.
pub fn toChip(module: Module, out_chip: ?*Module) ErrCode {
    const dst = out_chip orelse return errCode(Err.invalid_arg);
    if (!kindValid(module.kind)) return errCode(Err.not_found);
    const row = wiring[module.kind];
    if (module.index >= row.count) return errCode(Err.not_found);
    dst.* = .{ .kind = module.kind, .index = row.chip_index[module.index] };
    return errCode(Err.ok);
}

/// How many instances of @p kind this board wires.
pub fn count(kind: u8) u8 {
    if (!kindValid(kind)) return 0;
    return wiring[kind].count;
}

fn rateFor(ctx: ?*anyopaque, module: Module, out_hz: ?*u32) ErrCode {
    _ = ctx;
    var chip: Module = .{ .kind = Kind.none, .index = 0 };
    const err = toChip(module, &chip);
    if (err != Err.ok) return err;
    return hal.fw_clock_ra8_iface().rate_for.?(null, chip, out_hz);
}

fn setGate(ctx: ?*anyopaque, module: Module, on: bool) ErrCode {
    _ = ctx;
    var chip: Module = .{ .kind = Kind.none, .index = 0 };
    const err = toChip(module, &chip);
    if (err != Err.ok) return err;
    return hal.fw_clock_ra8_iface().set_gate.?(null, chip, on);
}

/// Whether this board wires @p module.
///
/// Answered from the wiring table alone, so "present" means the board routes
/// it, not that the chip binding happens to have a row. An unwired module is a
/// false answer, not an error: the caller asked a question and got one.
fn hasModule(ctx: ?*anyopaque, module: Module, out_present: ?*bool) ErrCode {
    _ = ctx;
    const dst = out_present orelse return errCode(Err.invalid_arg);
    var chip: Module = .{ .kind = Kind.none, .index = 0 };
    dst.* = toChip(module, &chip) == Err.ok;
    return errCode(Err.ok);
}

/// The profile's ops, filled once at compile time.
const iface: clock.FwClockIface = .{
    .rate_for = rateFor,
    .set_gate = setGate,
    .has_module = hasModule,
};

/// Bind @p clk to this board's profile.
pub fn bind(clk: ?*FwClock) ErrCode {
    const dst = clk orelse return errCode(Err.invalid_arg);
    return hal.fw_clock_bind(dst, &iface, null);
}

/// The board's one handle, bound on first acquisition.
var board_clock: FwClock = .{};

/// The board clock handle.
///
/// Binding cannot fail here: the argument is this file's own storage and a
/// non-null handle with a fully populated ops struct is all `fw_clock_bind`
/// checks. The status is dropped deliberately rather than surfaced, because
/// there is no failure for a caller to handle and a handle-returning accessor
/// that could answer null would make every call site carry a dead branch.
pub fn handle() *const FwClock {
    if (!board_clock.bound) _ = bind(&board_clock);
    return &board_clock;
}

test "a null out is refused" {
    const module: Module = .{ .kind = Kind.uart, .index = 0 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.invalid_arg)), clock_profile.toChip(module, null));
}

const std = @import("std");
const clock_profile = @This();

var bind_calls: usize = 0;
var bound_iface: ?*const anyopaque = null;
var chip_rate_calls: usize = 0;
var chip_gate_calls: usize = 0;
var last_chip: Module = .{ .kind = 0, .index = 0 };

fn chipRate(ctx: ?*anyopaque, module: Module, out_hz: ?*u32) ErrCode {
    _ = ctx;
    last_chip = module;
    chip_rate_calls += 1;
    out_hz.?.* = 125_000_000;
    return 0;
}

fn chipGate(ctx: ?*anyopaque, module: Module, on: bool) ErrCode {
    _ = ctx;
    _ = on;
    last_chip = module;
    chip_gate_calls += 1;
    return 0;
}

fn chipHas(ctx: ?*anyopaque, module: Module, out_present: ?*bool) ErrCode {
    _ = ctx;
    _ = module;
    out_present.?.* = true;
    return 0;
}

const chip_iface: clock_profile.Iface = .{
    .rate_for = chipRate,
    .set_gate = chipGate,
    .has_module = chipHas,
};

fn mockClockRa8Iface() *const clock_profile.Iface {
    return &chip_iface;
}

fn mockClockBind(clk: *clock_profile.FwClock, iface_arg: *const clock_profile.Iface, ctx: ?*anyopaque) ErrCode {
    bind_calls += 1;
    bound_iface = @ptrCast(iface_arg);
    clk.* = .{ .iface = iface_arg, .ctx = ctx, .bound = true };
    return 0;
}

fn installHooks() void {
    clock_profile.setHooks(.{
        .fw_clock_ra8_iface = &mockClockRa8Iface,
        .fw_clock_bind = &mockClockBind,
    });
}

test "a kind outside the table is not found" {
    var chip: Module = undefined;
    const module: Module = .{ .kind = 200, .index = 0 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.not_found)), clock_profile.toChip(module, &chip));
}

test "an index past what the board wires is not found" {
    var chip: Module = undefined;
    const module: Module = .{ .kind = Kind.uart, .index = 4 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.not_found)), clock_profile.toChip(module, &chip));
}

test "the four wired UARTs are SCI 0, 2, 7 and 8" {
    const want = [_]u8{ 0, 2, 7, 8 };
    for (want, 0..) |chip_index, board_index| {
        var chip: Module = undefined;
        const module: Module = .{ .kind = Kind.uart, .index = @intCast(board_index) };
        try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.ok)), clock_profile.toChip(module, &chip));
        try std.testing.expectEqual(chip_index, chip.index);
        try std.testing.expectEqual(Kind.uart, chip.kind);
    }
}

test "the one wired I2C bus is RIIC1, not the I3C touch bus" {
    var chip: Module = undefined;
    const module: Module = .{ .kind = Kind.i2c, .index = 0 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.ok)), clock_profile.toChip(module, &chip));
    try std.testing.expectEqual(@as(u8, 1), chip.index);

    const second: Module = .{ .kind = Kind.i2c, .index = 1 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.not_found)), clock_profile.toChip(second, &chip));
}

test "single-instance blocks pass their numbering through" {
    const kinds = [_]u8{ Kind.core, Kind.sdhost, Kind.camera, Kind.display, Kind.ethernet, Kind.memory };
    for (kinds) |kind| {
        var chip: Module = undefined;
        const module: Module = .{ .kind = kind, .index = 0 };
        try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.ok)), clock_profile.toChip(module, &chip));
        try std.testing.expectEqual(@as(u8, 0), chip.index);
    }
}

test "the board routes none of these, so the profile says so" {
    const kinds = [_]u8{ Kind.spi, Kind.can, Kind.adc, Kind.dac, Kind.usb, Kind.timer, Kind.pwm, Kind.dma, Kind.rtc, Kind.watchdog, Kind.crypto };
    for (kinds) |kind| {
        try std.testing.expectEqual(@as(u8, 0), clock_profile.count(kind));
    }
}

test "counts match the wiring" {
    try std.testing.expectEqual(@as(u8, 4), clock_profile.count(Kind.uart));
    try std.testing.expectEqual(@as(u8, 1), clock_profile.count(Kind.i2c));
    try std.testing.expectEqual(@as(u8, 0), clock_profile.count(200));
}

test "binding refuses a null handle and otherwise reaches fw_clock_bind" {
    installHooks();
    bind_calls = 0;
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.invalid_arg)), clock_profile.bind(null));
    try std.testing.expectEqual(@as(usize, 0), bind_calls);

    var clk: clock_profile.FwClock = .{};
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.ok)), clock_profile.bind(&clk));
    try std.testing.expectEqual(@as(usize, 1), bind_calls);
    try std.testing.expect(clk.bound);
}

test "the board handle binds once and is reused" {
    installHooks();
    bind_calls = 0;
    const first = clock_profile.handle();
    const second = clock_profile.handle();
    try std.testing.expectEqual(first, second);
    try std.testing.expectEqual(@as(usize, 1), bind_calls);
}

test "a board-numbered read reaches the chip binding translated" {
    installHooks();
    chip_rate_calls = 0;
    var clk: clock_profile.FwClock = .{};
    _ = clock_profile.bind(&clk);
    var hz: u32 = 0;
    const module: Module = .{ .kind = Kind.uart, .index = 3 };
    try std.testing.expectEqual(@as(ErrCode, 0), clk.iface.?.rate_for.?(null, module, &hz));
    try std.testing.expectEqual(@as(u8, 8), last_chip.index);
    try std.testing.expectEqual(@as(u32, 125_000_000), hz);
}

test "an unwired module never reaches the chip binding" {
    installHooks();
    chip_gate_calls = 0;
    var clk: clock_profile.FwClock = .{};
    _ = clock_profile.bind(&clk);
    const module: Module = .{ .kind = Kind.spi, .index = 0 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.not_found)), clk.iface.?.set_gate.?(null, module, true));
    try std.testing.expectEqual(@as(usize, 0), chip_gate_calls);
}

test "presence is answered from the board wiring, not the chip" {
    installHooks();
    var clk: clock_profile.FwClock = .{};
    _ = clock_profile.bind(&clk);
    var present: bool = false;
    const wired: Module = .{ .kind = Kind.uart, .index = 2 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.ok)), clk.iface.?.has_module.?(null, wired, &present));
    try std.testing.expect(present);

    const unwired: Module = .{ .kind = Kind.can, .index = 0 };
    try std.testing.expectEqual(@as(ErrCode, @intCast(clock_profile.Err.ok)), clk.iface.?.has_module.?(null, unwired, &present));
    try std.testing.expect(!present);
}
