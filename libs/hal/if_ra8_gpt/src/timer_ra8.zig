//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The RA8 GPT32 binding of the neutral timer port.
//!
//! Supports saw-wave free-run, saw-wave one-shot, capture (GTCCRA and GTCCRB),
//! and triangle-wave PWM modes 1..3. Every op but `get_caps` refuses a channel
//! this port has not claimed, so a channel the PWM adapter holds reads
//! `invalid_state` here.

const std = @import("std");
const Err = @import("err").Err;
const claim = @import("claim");
const hal = @import("ra8_hal");
const fw_timer = @import("fw_if_api").timer;
const capture = @import("timer_capture.zig");
const gpt_backend = @import("gpt_backend.zig");

pub const GptBackend = gpt_backend.GptBackend;
pub const Ccr = capture.Ccr;

/// Hardware limits for the RA8 GPT32 timer binding.
pub const Limits = struct {
    pub const channel_count: u8 = claim.channel_count;
    pub const counter_bits: u8 = 32;
    pub const counter_max: u32 = 0xFFFF_FFFF;
};

/// Supported timer modes for `open`.
pub const Mode = struct {
    pub const free_run: u8 = 1;
    pub const one_shot: u8 = 2;
    pub const capture: u8 = 3;
    pub const triangle_1: u8 = 4;
    pub const triangle_2: u8 = 5;
    pub const triangle_3: u8 = 6;
};

/// RA8 GPT32 `GTCR.MD[2:0]` hardware waveform modes (HUM Ch 22.2.12).
pub const GptMode = enum(u8) {
    saw_pwm = 0,
    saw_one_shot = 1,
    triangle_pwm_1 = 4,
    triangle_pwm_2 = 5,
    triangle_pwm_3 = 6,
};

/// Default GTICASR edge source when opened via portable `Mode.capture`
/// (GTIOCA rising edge while GTIOCB is 0, bit 8).
pub const default_capture_src: u32 = 0x0000_0100;

pub const Ch = fw_timer.Ch;
pub const Caps = fw_timer.Caps;
pub const Iface = fw_timer.Iface;
pub const Timer = fw_timer.Timer;

fn isOpen(ch: Ch) bool {
    return claim.ownedBy(ch.index, .timer);
}

fn getCaps(_: ?*anyopaque, out: ?*Caps) u16 {
    const caps = out orelse return Err.invalid_arg;
    caps.* = .{
        .channel_count = Limits.channel_count,
        .counter_bits = Limits.counter_bits,
        .counter_max = Limits.counter_max,
        .has_capture = true,
        .has_one_shot = true,
    };
    return Err.ok;
}

pub fn openModeWith(be: GptBackend, ch: Ch, gpt_mode: GptMode, period: u32) u16 {
    if (ch.index >= Limits.channel_count) return Err.not_found;
    if (period == 0) return Err.invalid_arg;

    const claimed = claim.claim(ch.index, .timer);
    if (claimed != Err.ok) return claimed;

    const cfg = hal.gpt.sawCfg(@backingInt(gpt_mode), period);
    const err = be.init(ch.index, &cfg);
    if (err != Err.ok) claim.release(ch.index, .timer);
    return err;
}

pub fn openMode(ch: Ch, gpt_mode: GptMode, period: u32) u16 {
    return openModeWith(GptBackend.hardware(), ch, gpt_mode, period);
}

pub fn openWith(be: GptBackend, ch: Ch, mode: u8, period: u32) u16 {
    if (mode == Mode.capture) {
        return openCaptureCcrWith(be, ch, Ccr.a, period, default_capture_src);
    }
    const gpt_mode: GptMode = switch (mode) {
        Mode.free_run => .saw_pwm,
        Mode.one_shot => .saw_one_shot,
        Mode.triangle_1 => .triangle_pwm_1,
        Mode.triangle_2 => .triangle_pwm_2,
        Mode.triangle_3 => .triangle_pwm_3,
        else => return Err.not_supported,
    };
    return openModeWith(be, ch, gpt_mode, period);
}

fn open(_: ?*anyopaque, ch: Ch, mode: u8, period: u32) u16 {
    return openWith(GptBackend.hardware(), ch, mode, period);
}

pub fn closeWith(be: GptBackend, ch: Ch) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    capture.disarmWith(be, ch.index);
    claim.release(ch.index, .timer);
    return be.deinit(ch.index);
}

fn close(_: ?*anyopaque, ch: Ch) u16 {
    return closeWith(GptBackend.hardware(), ch);
}

fn start(_: ?*anyopaque, ch: Ch) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    return hal.abi.ra8_gpt_start(ch.index);
}

fn stop(_: ?*anyopaque, ch: Ch) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    return hal.abi.ra8_gpt_stop(ch.index);
}

fn read(_: ?*anyopaque, ch: Ch, out_counts: ?*u32) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    return hal.abi.ra8_gpt_read(ch.index, out_counts);
}

fn setPeriod(_: ?*anyopaque, ch: Ch, period: u32) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    return hal.abi.ra8_gpt_period_set(ch.index, period);
}

pub fn captureReadCcrWith(be: GptBackend, ch: Ch, ccr: u8, out_counts: ?*u32) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    return capture.readCcrWith(be, ch.index, ccr, out_counts);
}

pub fn captureReadCcr(ch: Ch, ccr: u8, out_counts: ?*u32) u16 {
    return captureReadCcrWith(GptBackend.hardware(), ch, ccr, out_counts);
}

pub fn captureReadB(ch: Ch, out_counts: ?*u32) u16 {
    return captureReadCcr(ch, Ccr.b, out_counts);
}

fn captureRead(_: ?*anyopaque, ch: Ch, out_counts: ?*u32) u16 {
    return captureReadCcr(ch, Ccr.a, out_counts);
}

fn takeWrap(_: ?*anyopaque, ch: Ch, out_wrapped: ?*bool) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    const wrapped = out_wrapped orelse return Err.invalid_arg;

    var status: u32 = 0;
    const err = hal.abi.ra8_gpt_get_status(ch.index, &status);
    if (err != Err.ok) return err;

    wrapped.* = (status & hal.gpt.Status.overflow) != 0;
    if (!wrapped.*) return Err.ok;
    return hal.abi.ra8_gpt_clear_status(ch.index, hal.gpt.Status.overflow);
}

/// Static, context-free: the GPT block is a chip singleton.
const iface: Iface = .{
    .get_caps = &getCaps,
    .open = &open,
    .close = &close,
    .start = &start,
    .stop = &stop,
    .read = &read,
    .set_period = &setPeriod,
    .capture_read = &captureRead,
    .take_wrap = &takeWrap,
};

pub fn ifacePtr() *const Iface {
    return &iface;
}

pub fn bind(tmr: ?*Timer) u16 {
    return fw_timer.bind(tmr, &iface, null);
}

/// Open `ch` free-running with GTCCRA (`ccr=0`) or GTCCRB (`ccr=1`) capturing
/// on `source_mask` (`ra8_gpt_capture_src` bits). Undone by `close`.
pub fn openCaptureCcrWith(be: GptBackend, ch: Ch, ccr: u8, period: u32, source_mask: u32) u16 {
    if (ch.index >= Limits.channel_count) return Err.not_found;
    if (ccr >= Ccr.count or period == 0 or !capture.validSources(source_mask)) return Err.invalid_arg;

    const opened = openModeWith(be, ch, .saw_pwm, period);
    if (opened != Err.ok) return opened;

    const err = capture.armCcrWith(be, ch.index, ccr, source_mask);
    if (err != Err.ok) _ = closeWith(be, ch);
    return err;
}

pub fn openCaptureCcr(ch: Ch, ccr: u8, period: u32, source_mask: u32) u16 {
    return openCaptureCcrWith(GptBackend.hardware(), ch, ccr, period, source_mask);
}

/// Arm GTCCRA (`ccr=0`) or GTCCRB (`ccr=1`) capture on an already-open timer channel.
pub fn armCaptureCcrWith(be: GptBackend, ch: Ch, ccr: u8, source_mask: u32) u16 {
    if (!isOpen(ch)) return Err.invalid_state;
    if (ccr >= Ccr.count or !capture.validSources(source_mask)) return Err.invalid_arg;
    return capture.armCcrWith(be, ch.index, ccr, source_mask);
}

pub fn armCaptureCcr(ch: Ch, ccr: u8, source_mask: u32) u16 {
    return armCaptureCcrWith(GptBackend.hardware(), ch, ccr, source_mask);
}

/// Open `ch` free-running with GTCCRA capturing on `source_mask`
/// (`ra8_gpt_capture_src` bits). Undone by the ordinary `close`.
pub fn openCapture(ch: Ch, period: u32, source_mask: u32) u16 {
    return openCaptureCcr(ch, Ccr.a, period, source_mask);
}

/// Open `ch` free-running with GTCCRB capturing on `source_mask`
/// (`ra8_gpt_capture_src` bits). Undone by the ordinary `close`.
pub fn openCaptureB(ch: Ch, period: u32, source_mask: u32) u16 {
    return openCaptureCcr(ch, Ccr.b, period, source_mask);
}

test "timer_ra8 supports triangle PWM modes 1..3 and portable capture mode" {
    var bank = hal.mmio.SparseBank(32){};
    var mmio_be: gpt_backend.MmioGptBackend = .{ .bus = bank.bus() };
    const be = mmio_be.backend();

    var caps: Caps = .{};
    try std.testing.expectEqual(Err.ok, getCaps(null, &caps));
    try std.testing.expect(caps.has_capture);
    try std.testing.expect(caps.has_one_shot);

    const ch0 = Ch{ .index = 0 };
    try std.testing.expectEqual(Err.ok, openWith(be, ch0, Mode.triangle_1, 1000));
    try std.testing.expectEqual(@as(u32, 4 << 16), bank.get(mmio_be.base + 0x2C));
    try std.testing.expectEqual(Err.ok, closeWith(be, ch0));

    try std.testing.expectEqual(Err.ok, openWith(be, ch0, Mode.triangle_2, 2000));
    try std.testing.expectEqual(@as(u32, 5 << 16), bank.get(mmio_be.base + 0x2C));
    try std.testing.expectEqual(Err.ok, closeWith(be, ch0));

    try std.testing.expectEqual(Err.ok, openWith(be, ch0, Mode.triangle_3, 3000));
    try std.testing.expectEqual(@as(u32, 6 << 16), bank.get(mmio_be.base + 0x2C));
    try std.testing.expectEqual(Err.ok, closeWith(be, ch0));

    try std.testing.expectEqual(Err.not_supported, openWith(be, ch0, 99, 1000));

    // Mode.capture opens free-run and arms GTCCRA with default_capture_src.
    try std.testing.expectEqual(Err.ok, openWith(be, ch0, Mode.capture, 5000));
    try std.testing.expectEqual(default_capture_src, bank.get(mmio_be.base + 0x20));
    try std.testing.expectEqual(Err.ok, closeWith(be, ch0));
}

test "timer_ra8 supports GTCCRB capture and dual-CCR capture on one channel" {
    var bank = hal.mmio.SparseBank(32){};
    var mmio_be: gpt_backend.MmioGptBackend = .{ .bus = bank.bus() };
    const be = mmio_be.backend();

    const ch2 = Ch{ .index = 2 };
    const base2 = mmio_be.base + 2 * 0x100;
    try std.testing.expectEqual(Err.ok, openCaptureCcrWith(be, ch2, Ccr.b, 4000, 0x200));
    try std.testing.expectEqual(@as(u32, 0x200), bank.get(base2 + 0x28));
    try std.testing.expectEqual(Err.ok, armCaptureCcrWith(be, ch2, Ccr.a, 0x100));
    try std.testing.expectEqual(@as(u32, 0x100), bank.get(base2 + 0x20));

    var a_val: u32 = 0;
    var b_val: u32 = 0;
    try std.testing.expectEqual(Err.would_block, captureReadCcrWith(be, ch2, Ccr.b, &b_val));

    bank.set(base2 + 0x34, capture.status_ccra | capture.status_ccrb);
    bank.set(base2 + 0x4C, 0x1111);
    bank.set(base2 + 0x50, 0x2222);

    try std.testing.expectEqual(Err.ok, captureReadCcrWith(be, ch2, Ccr.b, &b_val));
    try std.testing.expectEqual(@as(u32, 0x2222), b_val);
    try std.testing.expectEqual(Err.ok, captureReadCcrWith(be, ch2, Ccr.a, &a_val));
    try std.testing.expectEqual(@as(u32, 0x1111), a_val);

    try std.testing.expectEqual(Err.ok, closeWith(be, ch2));
    try std.testing.expectEqual(@as(u32, 0), bank.get(base2 + 0x20));
    try std.testing.expectEqual(@as(u32, 0), bank.get(base2 + 0x28));
}
