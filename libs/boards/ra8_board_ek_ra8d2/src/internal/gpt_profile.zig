//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The board's split of its GPT channels between the timer and PWM ports, and
//! the `fw_if_timer` / `fw_if_pwm` bindings over the chip GPT adapters.
//!
//! Three channels have their GTIOCnA on an Arduino header pin and become PWM
//! outputs: GPT1 on D6, GPT2 on D10, GPT8 on D11. The other seven of GPT0..9
//! are timers. Board index is the subscript, chip channel is the value.

const gpt = @import("gpt_types.zig");
pub const hooks = @import("hooks.zig");
const seam = @import("gpt_hal.zig");
const vocab = @import("vocab.zig");

pub const ErrCode = gpt.ErrCode;
pub const TimerCh = gpt.TimerCh;
pub const PwmCh = gpt.PwmCh;
pub const FwTimer = gpt.FwTimer;
pub const FwPwm = gpt.FwPwm;
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;

/// `vocab.Psel.gpt0` (HUM Ch 20.6 "Register settings for
/// input/output pin function (PORT5)" p 861): 00011b, GTIOCnA/B timer I/O.
const psel_gtioc: u8 = @intCast(vocab.Psel.gpt0);

const ok: ErrCode = @intCast(vocab.Err.ok);
const invalid_arg: ErrCode = @intCast(vocab.Err.invalid_arg);
const not_found: ErrCode = @intCast(vocab.Err.not_found);

/// One PWM output: its GPT channel, the pin carrying GTIOCnA, and the
/// pin-validator owner name. Pins are `RA8_PIN(port, pin)`, port in the high
/// byte, matching the EK-RA8D2 connector mapping.
const PwmRow = struct { chip: u8, pin: u16, owner: [:0]const u8 };

pub const pwm_rows = [_]PwmRow{
    .{ .chip = 1, .pin = 0x0105, .owner = "board.pwm.d6" }, // P105
    .{ .chip = 2, .pin = 0x0103, .owner = "board.pwm.d10" }, // P103
    .{ .chip = 8, .pin = 0x0101, .owner = "board.pwm.d11" }, // P101
};

pub const timer_chips = [_]u8{ 0, 3, 4, 5, 6, 7, 9 };

pub const pwm_count: u8 = pwm_rows.len;
pub const timer_count: u8 = timer_chips.len;

/// Board timer @p index -> GPT channel.
pub fn timerToChip(index: u8, out_chip: ?*u8) ErrCode {
    const dst = out_chip orelse return invalid_arg;
    if (index >= timer_count) return not_found;
    dst.* = timer_chips[index];
    return ok;
}

/// Board PWM @p index -> GPT channel.
pub fn pwmToChip(index: u8, out_chip: ?*u8) ErrCode {
    const dst = out_chip orelse return invalid_arg;
    if (index >= pwm_count) return not_found;
    dst.* = pwm_rows[index].chip;
    return ok;
}

// timer --

/// The facade checks the index against `channel_count` before an op reaches
/// here, so an out-of-range lookup cannot happen; it maps to GPT0 regardless,
/// matching the C it replaces.
fn timerChip(ch: TimerCh) TimerCh {
    var chip: u8 = 0;
    _ = timerToChip(ch.index, &chip);
    return .{ .index = chip };
}

fn chipTimer() *const gpt.TimerIface {
    return seam.fw_timer_ra8_iface();
}

fn timerCaps(ctx: ?*anyopaque, out: ?*gpt.TimerCaps) ErrCode {
    _ = ctx;
    const dst = out orelse return invalid_arg;
    const err = chipTimer().get_caps.?(null, dst);
    if (err == ok) dst.channel_count = timer_count;
    return err;
}

fn timerOpen(ctx: ?*anyopaque, ch: TimerCh, mode: u8, period: u32) ErrCode {
    _ = ctx;
    return chipTimer().open.?(null, timerChip(ch), mode, period);
}

fn timerClose(ctx: ?*anyopaque, ch: TimerCh) ErrCode {
    _ = ctx;
    return chipTimer().close.?(null, timerChip(ch));
}

fn timerStart(ctx: ?*anyopaque, ch: TimerCh) ErrCode {
    _ = ctx;
    return chipTimer().start.?(null, timerChip(ch));
}

fn timerStop(ctx: ?*anyopaque, ch: TimerCh) ErrCode {
    _ = ctx;
    return chipTimer().stop.?(null, timerChip(ch));
}

fn timerRead(ctx: ?*anyopaque, ch: TimerCh, out: ?*u32) ErrCode {
    _ = ctx;
    return chipTimer().read.?(null, timerChip(ch), out);
}

fn timerSetPeriod(ctx: ?*anyopaque, ch: TimerCh, period: u32) ErrCode {
    _ = ctx;
    return chipTimer().set_period.?(null, timerChip(ch), period);
}

fn timerCapture(ctx: ?*anyopaque, ch: TimerCh, out: ?*u32) ErrCode {
    _ = ctx;
    return chipTimer().capture_read.?(null, timerChip(ch), out);
}

fn timerTakeWrap(ctx: ?*anyopaque, ch: TimerCh, out: ?*bool) ErrCode {
    _ = ctx;
    return chipTimer().take_wrap.?(null, timerChip(ch), out);
}

const timer_iface: gpt.TimerIface = .{
    .get_caps = timerCaps,
    .open = timerOpen,
    .close = timerClose,
    .start = timerStart,
    .stop = timerStop,
    .read = timerRead,
    .set_period = timerSetPeriod,
    .capture_read = timerCapture,
    .take_wrap = timerTakeWrap,
};

// pwm --

fn pwmChip(ch: PwmCh) PwmCh {
    return .{ .index = pwm_rows[ch.index].chip };
}

fn chipPwm() *const gpt.PwmIface {
    return seam.fw_pwm_ra8_iface();
}

fn pwmCaps(ctx: ?*anyopaque, out: ?*gpt.PwmCaps) ErrCode {
    _ = ctx;
    const dst = out orelse return invalid_arg;
    const err = chipPwm().get_caps.?(null, dst);
    if (err == ok) dst.channel_count = pwm_count;
    return err;
}

/// Route the pin first, so a refused pin never reaches the counter, and hand
/// it back if the adapter then refuses the open.
fn pwmOpen(ctx: ?*anyopaque, ch: PwmCh, period: u32, pol: u8) ErrCode {
    _ = ctx;
    const row = pwm_rows[ch.index];
    const routed = seam.ra8_pfs_route_peripheral(row.pin, psel_gtioc, row.owner);
    if (routed != ok) return routed;
    const err = chipPwm().open.?(null, pwmChip(ch), period, pol);
    if (err != ok) _ = seam.ra8_pin_validator_release(row.pin);
    return err;
}

/// Release the pin only once the counter is closed.
fn pwmClose(ctx: ?*anyopaque, ch: PwmCh) ErrCode {
    _ = ctx;
    const err = chipPwm().close.?(null, pwmChip(ch));
    if (err != ok) return err;
    return seam.ra8_pin_validator_release(pwm_rows[ch.index].pin);
}

fn pwmStart(ctx: ?*anyopaque, ch: PwmCh) ErrCode {
    _ = ctx;
    return chipPwm().start.?(null, pwmChip(ch));
}

fn pwmStop(ctx: ?*anyopaque, ch: PwmCh) ErrCode {
    _ = ctx;
    return chipPwm().stop.?(null, pwmChip(ch));
}

fn pwmSetPeriod(ctx: ?*anyopaque, ch: PwmCh, period: u32) ErrCode {
    _ = ctx;
    return chipPwm().set_period.?(null, pwmChip(ch), period);
}

fn pwmSetDuty(ctx: ?*anyopaque, ch: PwmCh, duty: u32) ErrCode {
    _ = ctx;
    return chipPwm().set_duty.?(null, pwmChip(ch), duty);
}

const pwm_iface: gpt.PwmIface = .{
    .get_caps = pwmCaps,
    .open = pwmOpen,
    .close = pwmClose,
    .start = pwmStart,
    .stop = pwmStop,
    .set_period = pwmSetPeriod,
    .set_duty = pwmSetDuty,
};

// handles --

/// Bind @p tmr to the board timer profile. The facade rejects a null handle.
pub fn bindTimer(tmr: ?*FwTimer) ErrCode {
    const dst = tmr orelse return invalid_arg;
    return seam.fw_timer_bind(dst, &timer_iface, null);
}

/// Bind @p pwm to the board PWM profile.
pub fn bindPwm(pwm: ?*FwPwm) ErrCode {
    const dst = pwm orelse return invalid_arg;
    return seam.fw_pwm_bind(dst, &pwm_iface, null);
}

var board_timer: FwTimer = .{};
var board_pwm: FwPwm = .{};

/// The board timer handle, bound on first use. Binding cannot fail: this
/// file's own storage and a fully populated ops struct are all the facade
/// checks (see `clock_profile.handle`).
pub fn timerHandle() *const FwTimer {
    if (!board_timer.bound) _ = bindTimer(&board_timer);
    return &board_timer;
}

/// The board PWM handle, bound on first use, for the same reason.
pub fn pwmHandle() *const FwPwm {
    if (!board_pwm.bound) _ = bindPwm(&board_pwm);
    return &board_pwm;
}

test "timer and pwm indices map to the board's GPT split" {
    const timers = [_]u8{ 0, 3, 4, 5, 6, 7, 9 };
    for (timers, 0..) |want, i| {
        var chip: u8 = 0xFF;
        try std.testing.expectEqual(@as(ErrCode, 0), p.timerToChip(@intCast(i), &chip));
        try std.testing.expectEqual(want, chip);
    }
    const pwms = [_]u8{ 1, 2, 8 };
    for (pwms, 0..) |want, i| {
        var chip: u8 = 0xFF;
        try std.testing.expectEqual(@as(ErrCode, 0), p.pwmToChip(@intCast(i), &chip));
        try std.testing.expectEqual(want, chip);
    }
}

const std = @import("std");
const p = @This();

var last_chip: u8 = 0xFF;
var open_result: ErrCode = 0;
var close_result: ErrCode = 0;
var route_result: ErrCode = 0;
var routed_pin: u16 = 0;
var routed_psel: u8 = 0;
var released_pin: u16 = 0;
var release_calls: usize = 0;
var events: [4]u8 = .{ 0, 0, 0, 0 };
var event_len: usize = 0;

fn reset() void {
    p.setHooks(.{
        .fw_timer_ra8_iface = &mockTimerRa8Iface,
        .fw_pwm_ra8_iface = &mockPwmRa8Iface,
        .fw_timer_bind = &mockTimerBind,
        .fw_pwm_bind = &mockPwmBind,
        .pfs_route_peripheral = &mockPfsRoute,
        .pin_validator_release = &mockPinValidatorRelease,
    });
    last_chip = 0xFF;
    open_result = 0;
    close_result = 0;
    route_result = 0;
    routed_pin = 0;
    routed_psel = 0;
    released_pin = 0;
    release_calls = 0;
    event_len = 0;
}

fn note(e: u8) void {
    events[event_len] = e;
    event_len += 1;
}

const Timer = @typeInfo(@typeInfo(@FieldType(p.FwTimer, "iface")).optional.child).pointer.child;
const Pwm = @typeInfo(@typeInfo(@FieldType(p.FwPwm, "iface")).optional.child).pointer.child;
const TCaps = @typeInfo(@typeInfo(@typeInfo(@FieldType(Timer, "get_caps")).optional.child).pointer.child).@"fn".param_types[1].?;
const PCaps = @typeInfo(@typeInfo(@typeInfo(@FieldType(Pwm, "get_caps")).optional.child).pointer.child).@"fn".param_types[1].?;

fn tCaps(_: ?*anyopaque, out: TCaps) ErrCode {
    out.?.* = .{ .channel_count = 10, .counter_bits = 32, .counter_max = 0xFFFF_FFFF };
    return 0;
}
fn tOpen(_: ?*anyopaque, ch: TimerCh, _: u8, _: u32) ErrCode {
    last_chip = ch.index;
    return 0;
}
fn tCh(_: ?*anyopaque, ch: TimerCh) ErrCode {
    last_chip = ch.index;
    return 0;
}
fn tU32(_: ?*anyopaque, ch: TimerCh, _: u32) ErrCode {
    last_chip = ch.index;
    return 0;
}
fn tOut(_: ?*anyopaque, ch: TimerCh, _: ?*u32) ErrCode {
    last_chip = ch.index;
    return 0;
}
fn tWrap(_: ?*anyopaque, ch: TimerCh, _: ?*bool) ErrCode {
    last_chip = ch.index;
    return 0;
}

const fake_timer: Timer = .{
    .get_caps = tCaps,
    .open = tOpen,
    .close = tCh,
    .start = tCh,
    .stop = tCh,
    .read = tOut,
    .set_period = tU32,
    .capture_read = tOut,
    .take_wrap = tWrap,
};

fn pCaps(_: ?*anyopaque, out: PCaps) ErrCode {
    out.?.* = .{ .channel_count = 10, .counter_bits = 32, .period_max = 0xFFFF_FFFF };
    return 0;
}
fn pOpen(_: ?*anyopaque, ch: PwmCh, _: u32, _: u8) ErrCode {
    last_chip = ch.index;
    note('o');
    return open_result;
}
fn pClose(_: ?*anyopaque, ch: PwmCh) ErrCode {
    last_chip = ch.index;
    note('c');
    return close_result;
}
fn pCh(_: ?*anyopaque, ch: PwmCh) ErrCode {
    last_chip = ch.index;
    return 0;
}
fn pU32(_: ?*anyopaque, ch: PwmCh, _: u32) ErrCode {
    last_chip = ch.index;
    return 0;
}

const fake_pwm: Pwm = .{
    .get_caps = pCaps,
    .open = pOpen,
    .close = pClose,
    .start = pCh,
    .stop = pCh,
    .set_period = pU32,
    .set_duty = pU32,
};

fn mockTimerRa8Iface() *const Timer {
    return &fake_timer;
}
fn mockPwmRa8Iface() *const Pwm {
    return &fake_pwm;
}
fn mockTimerBind(tmr: *p.FwTimer, iface: *const Timer, ctx: ?*anyopaque) ErrCode {
    tmr.* = .{ .iface = iface, .ctx = ctx, .bound = true };
    return iface.get_caps.?(ctx, &tmr.caps);
}
fn mockPwmBind(pwm: *p.FwPwm, iface: *const Pwm, ctx: ?*anyopaque) ErrCode {
    pwm.* = .{ .iface = iface, .ctx = ctx, .bound = true };
    return iface.get_caps.?(ctx, &pwm.caps);
}
fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) ErrCode {
    _ = owner;
    routed_pin = pin;
    routed_psel = psel;
    note('r');
    return route_result;
}
fn mockPinValidatorRelease(pin: u16) ErrCode {
    released_pin = pin;
    release_calls += 1;
    note('x');
    return 0;
}

test "out of range is not_found and a null out-pointer is invalid_arg" {
    var chip: u8 = 0xAA;
    try std.testing.expectEqual(@as(ErrCode, 0x106), p.timerToChip(7, &chip));
    try std.testing.expectEqual(@as(ErrCode, 0x106), p.pwmToChip(3, &chip));
    try std.testing.expectEqual(@as(u8, 0xAA), chip);
    try std.testing.expectEqual(@as(ErrCode, 0x103), p.timerToChip(0, null));
    try std.testing.expectEqual(@as(ErrCode, 0x103), p.pwmToChip(0, null));
    try std.testing.expectEqual(@as(ErrCode, 0x103), p.bindTimer(null));
    try std.testing.expectEqual(@as(ErrCode, 0x103), p.bindPwm(null));
}

test "handles bind once and report the board's channel counts" {
    reset();
    const t = p.timerHandle();
    try std.testing.expect(t.bound);
    try std.testing.expectEqual(@as(u8, 7), t.caps.channel_count);
    try std.testing.expectEqual(t, p.timerHandle());
    const w = p.pwmHandle();
    try std.testing.expect(w.bound);
    try std.testing.expectEqual(@as(u8, 3), w.caps.channel_count);
}

test "timer ops land on the chip channel" {
    reset();
    const ops = p.timerHandle().iface.?;
    var counts: u32 = 0;
    try std.testing.expectEqual(@as(ErrCode, 0), ops.read.?(null, .{ .index = 6 }, &counts));
    try std.testing.expectEqual(@as(u8, 9), last_chip);
    try std.testing.expectEqual(@as(ErrCode, 0), ops.start.?(null, .{ .index = 1 }));
    try std.testing.expectEqual(@as(u8, 3), last_chip);
}

test "pwm open routes the GTIOC pin before the counter" {
    reset();
    const ops = p.pwmHandle().iface.?;
    try std.testing.expectEqual(@as(ErrCode, 0), ops.open.?(null, .{ .index = 1 }, 1000, 1));
    try std.testing.expectEqualSlices(u8, "ro", events[0..event_len]);
    try std.testing.expectEqual(@as(u16, 0x0103), routed_pin);
    try std.testing.expectEqual(@as(u8, 0x03), routed_psel);
    try std.testing.expectEqual(@as(u8, 2), last_chip);
}

test "a refused route never reaches the counter" {
    reset();
    route_result = 0x205;
    const ops = p.pwmHandle().iface.?;
    try std.testing.expectEqual(@as(ErrCode, 0x205), ops.open.?(null, .{ .index = 0 }, 1000, 1));
    try std.testing.expectEqualSlices(u8, "r", events[0..event_len]);
}

test "a refused open hands the pin back" {
    reset();
    open_result = 0x107;
    const ops = p.pwmHandle().iface.?;
    try std.testing.expectEqual(@as(ErrCode, 0x107), ops.open.?(null, .{ .index = 2 }, 1000, 1));
    try std.testing.expectEqualSlices(u8, "rox", events[0..event_len]);
    try std.testing.expectEqual(@as(u16, 0x0101), released_pin);
}

test "close releases the pin only after the counter closes" {
    reset();
    const ops = p.pwmHandle().iface.?;
    try std.testing.expectEqual(@as(ErrCode, 0), ops.close.?(null, .{ .index = 0 }));
    try std.testing.expectEqualSlices(u8, "cx", events[0..event_len]);
    try std.testing.expectEqual(@as(u16, 0x0105), released_pin);
    reset();
    close_result = 0x10F;
    try std.testing.expectEqual(@as(ErrCode, 0x10F), ops.close.?(null, .{ .index = 0 }));
    try std.testing.expectEqual(@as(usize, 0), release_calls);
}
