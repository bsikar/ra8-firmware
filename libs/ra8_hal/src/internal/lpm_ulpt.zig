//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure ULPT0 deep-idle (Software Standby self-wake) sequence (RA8FW-249).
//! Parameterized over `ops` so native Zig tests verify every edge path without
//! real MMIO or C globals, while `lpm_ulpt_abi.zig` binds it to `ra8_ulpt`,
//! `ra8_lpm`, `ra8_isr`, and `ra8_fake_mmio_wait_eval`.

const std = @import("std");

pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_not_found: u16 = 0x106;
pub const err_hw_timeout: u16 = 0x203;
pub const err_null_ptr: u16 = 0x504;

pub const channel: u8 = 0;
pub const clock_loco: u8 = 2;
const mode_software_std: u8 = 0x5;
pub const elc_event_ulpt0_ulpti: u16 = 0x080;
pub const wupen1_ulpt0u: u32 = 1 << 8;
const tcstf_mask: u8 = 0x02;
pub const ulpt0_cr_addr: usize = 0x4022000C;
const start_poll_max: u32 = 0x40000;
pub const isr_slot_none: u16 = 0xFFFF;
pub const isr_prio_max: u8 = 15;
pub const loco_hz: u64 = 32768;
pub const ms_per_sec: u64 = 1000;

/// Round-up ms -> 32-bit ULPT0 LOCO ticks, rejecting zero and u32 overflow.
pub fn msToTicks(period_ms: u32, out_ticks: ?*u32) u16 {
    const out = out_ticks orelse return err_null_ptr;
    if (period_ms == 0) return err_invalid_arg;
    const ticks = (@as(u64, period_ms) * loco_hz + (ms_per_sec - 1)) / ms_per_sec;
    if (ticks > std.math.maxInt(u32)) return err_invalid_arg;
    out.* = @intCast(ticks);
    return ok;
}

/// Arm ULPT0, LOCO retention, ICU/NVIC interrupt route, and WUPEN1.ULP0U.
pub fn prepare(ops: anytype, prio: u8) u16 {
    if (prio > isr_prio_max) return err_invalid_arg;

    var err = ops.ulptInit();
    if (err != ok) return err;

    err = ops.keepLoco(false);
    if (err != ok) return err;

    var slot: u16 = isr_slot_none;
    err = ops.isrLookup(elc_event_ulpt0_ulpti, &slot);
    if (err != ok) return err;
    if (slot != isr_slot_none) {
        err = ops.isrUnregister(elc_event_ulpt0_ulpti);
        if (err != ok and err != err_not_found) return err;
    }

    err = ops.isrRegister(elc_event_ulpt0_ulpti, prio);
    if (err != ok) return err;

    err = ops.armWupen1(wupen1_ulpt0u);
    if (err != ok) {
        _ = ops.isrUnregister(elc_event_ulpt0_ulpti);
        return err;
    }
    return ok;
}

/// Boundedly confirm ULPT0 started counting (ULPTCR.TCSTF = 1, HUM 25.4.7 p 1214).
pub fn waitCountStarted(ops: anytype) u16 {
    for (0..start_poll_max) |i| {
        var status: u8 = 0;
        const err = ops.ulptGetStatus(channel, &status);
        if (err != ok) return err;
        const cond = (status & tcstf_mask) != 0;
        if (ops.waitEval(@intCast(i), cond)) return ok;
    }
    return err_hw_timeout;
}

/// Execute one ULPT0-timed Software Standby sleep cycle and clean up ULPT0/PRCR.
pub fn standbyTicks(ops: anytype, period_ticks: u32) u16 {
    if (period_ticks == 0) return err_invalid_arg;

    const start_err = ops.ulptStart(channel, period_ticks);
    if (start_err != ok) return start_err;

    const wait_err = waitCountStarted(ops);
    if (wait_err != ok) {
        _ = ops.ulptStop(channel);
        return wait_err;
    }

    const unlock_err = ops.prcrUnlock();
    if (unlock_err != ok) {
        _ = ops.ulptStop(channel);
        return unlock_err;
    }

    const sleep_err = ops.enterSleep(mode_software_std);
    const relock_err = ops.prcrRelock();
    const stop_err = ops.ulptStop(channel);

    if (sleep_err != ok) return sleep_err;
    if (relock_err != ok) return relock_err;
    return stop_err;
}

/// Convert `period_ms` to ULPT0 ticks and execute one Software Standby cycle.
pub fn standbyMs(ops: anytype, period_ms: u32) u16 {
    var ticks: u32 = 0;
    const conv_err = msToTicks(period_ms, &ticks);
    if (conv_err != ok) return conv_err;
    return standbyTicks(ops, ticks);
}

/// Disarm ULPT0 wake path: stop timer, clear WUPEN1.ULP0U, release ISR slot.
pub fn disarm(ops: anytype) u16 {
    var first_err = ops.ulptStop(channel);

    const clear_err = ops.clearWupen1(wupen1_ulpt0u);
    if (clear_err != ok and first_err == ok) first_err = clear_err;

    var slot: u16 = isr_slot_none;
    const lookup_err = ops.isrLookup(elc_event_ulpt0_ulpti, &slot);
    if (lookup_err != ok) {
        if (first_err == ok) first_err = lookup_err;
        return first_err;
    }
    if (slot != isr_slot_none) {
        const unreg_err = ops.isrUnregister(elc_event_ulpt0_ulpti);
        if (unreg_err != ok and unreg_err != err_not_found and first_err == ok) {
            first_err = unreg_err;
        }
    }
    return first_err;
}

// --- tests ---

const lu = @This();

const Step = enum {
    ulpt_init,
    keep_loco_off,
    isr_lookup,
    isr_unreg,
    isr_reg,
    arm_wupen1,
    ulpt_start,
    ulpt_get_status,
    wait_eval,
    prcr_unlock,
    enter_sleep,
    prcr_relock,
    ulpt_stop,
    clear_wupen1,
};

const FakeOps = struct {
    steps: [32]Step = undefined,
    n: usize = 0,
    last_step: Step = .ulpt_init,
    stop_calls: u32 = 0,
    slot_lookup: u16 = lu.isr_slot_none,
    status_val: u8 = lu.tcstf_mask,
    status_after_n: u32 = 0,
    status_reads: u32 = 0,
    fail_ulpt_init: u16 = lu.ok,
    fail_keep_loco: u16 = lu.ok,
    fail_isr_lookup: u16 = lu.ok,
    fail_isr_unreg: u16 = lu.ok,
    fail_isr_reg: u16 = lu.ok,
    fail_arm_wupen1: u16 = lu.ok,
    fail_ulpt_start: u16 = lu.ok,
    fail_ulpt_status: u16 = lu.ok,
    fail_prcr_unlock: u16 = lu.ok,
    fail_enter_sleep: u16 = lu.ok,
    fail_prcr_relock: u16 = lu.ok,
    fail_ulpt_stop: u16 = lu.ok,
    fail_clear_wupen1: u16 = lu.ok,
    last_ticks: u32 = 0,
    last_mode: u8 = 0,
    last_prio: u8 = 0,

    fn push(self: *FakeOps, s: Step) void {
        self.last_step = s;
        if (self.n < self.steps.len) {
            self.steps[self.n] = s;
            self.n += 1;
        }
    }

    pub fn ulptInit(self: *FakeOps) u16 {
        self.push(.ulpt_init);
        return self.fail_ulpt_init;
    }
    pub fn keepLoco(self: *FakeOps, stop: bool) u16 {
        if (!stop) self.push(.keep_loco_off);
        return self.fail_keep_loco;
    }
    pub fn isrLookup(self: *FakeOps, _: u16, out_slot: *u16) u16 {
        self.push(.isr_lookup);
        out_slot.* = self.slot_lookup;
        return self.fail_isr_lookup;
    }
    pub fn isrUnregister(self: *FakeOps, _: u16) u16 {
        self.push(.isr_unreg);
        self.slot_lookup = lu.isr_slot_none;
        return self.fail_isr_unreg;
    }
    pub fn isrRegister(self: *FakeOps, _: u16, prio: u8) u16 {
        self.push(.isr_reg);
        self.last_prio = prio;
        if (self.fail_isr_reg == lu.ok) self.slot_lookup = 3;
        return self.fail_isr_reg;
    }
    pub fn armWupen1(self: *FakeOps, _: u32) u16 {
        self.push(.arm_wupen1);
        return self.fail_arm_wupen1;
    }
    pub fn ulptStart(self: *FakeOps, _: u8, period: u32) u16 {
        self.push(.ulpt_start);
        self.last_ticks = period;
        return self.fail_ulpt_start;
    }
    pub fn ulptGetStatus(self: *FakeOps, _: u8, out: *u8) u16 {
        self.push(.ulpt_get_status);
        out.* = if (self.status_reads >= self.status_after_n) self.status_val else 0;
        self.status_reads += 1;
        return self.fail_ulpt_status;
    }
    pub fn waitEval(self: *FakeOps, _: u32, cond: bool) bool {
        self.push(.wait_eval);
        return cond;
    }
    pub fn prcrUnlock(self: *FakeOps) u16 {
        self.push(.prcr_unlock);
        return self.fail_prcr_unlock;
    }
    pub fn enterSleep(self: *FakeOps, mode: u8) u16 {
        self.push(.enter_sleep);
        self.last_mode = mode;
        return self.fail_enter_sleep;
    }
    pub fn prcrRelock(self: *FakeOps) u16 {
        self.push(.prcr_relock);
        return self.fail_prcr_relock;
    }
    pub fn ulptStop(self: *FakeOps, _: u8) u16 {
        self.push(.ulpt_stop);
        self.stop_calls += 1;
        return self.fail_ulpt_stop;
    }
    pub fn clearWupen1(self: *FakeOps, _: u32) u16 {
        self.push(.clear_wupen1);
        return self.fail_clear_wupen1;
    }
};

test "msToTicks validates null, zero, exact rates, and u32 overflow" {
    try std.testing.expectEqual(lu.err_null_ptr, lu.msToTicks(100, null));

    var ticks: u32 = 99;
    try std.testing.expectEqual(lu.err_invalid_arg, lu.msToTicks(0, &ticks));
    try std.testing.expectEqual(@as(u32, 99), ticks);

    try std.testing.expectEqual(lu.ok, lu.msToTicks(500, &ticks));
    try std.testing.expectEqual(@as(u32, 16384), ticks);

    try std.testing.expectEqual(lu.ok, lu.msToTicks(1, &ticks));
    try std.testing.expectEqual(@as(u32, 33), ticks);

    try std.testing.expectEqual(lu.ok, lu.msToTicks(131_071_999, &ticks));
    try std.testing.expectEqual(@as(u32, 4_294_967_264), ticks);

    try std.testing.expectEqual(lu.err_invalid_arg, lu.msToTicks(131_072_000, &ticks));
}

test "prepare arms ULPT0, keeps LOCO on, registers ISR, and sets WUPEN1" {
    var ops = FakeOps{};
    try std.testing.expectEqual(lu.ok, lu.prepare(&ops, 4));
    try std.testing.expectEqualSlices(Step, &.{
        .ulpt_init, .keep_loco_off, .isr_lookup, .isr_reg, .arm_wupen1,
    }, ops.steps[0..ops.n]);
    try std.testing.expectEqual(@as(u8, 4), ops.last_prio);
}

test "prepare unregisters prior slot cleanly and rolls back ISR on WUPEN failure" {
    var ops = FakeOps{ .slot_lookup = 2, .fail_arm_wupen1 = lu.err_invalid_arg };
    try std.testing.expectEqual(lu.err_invalid_arg, lu.prepare(&ops, 5));
    try std.testing.expectEqualSlices(Step, &.{
        .ulpt_init, .keep_loco_off, .isr_lookup, .isr_unreg, .isr_reg, .arm_wupen1, .isr_unreg,
    }, ops.steps[0..ops.n]);
    try std.testing.expectEqual(lu.err_invalid_arg, lu.prepare(&ops, 16));
}

test "standbyTicks confirms TCSTF, enters Software Standby, relocks PRCR, and stops ULPT0" {
    var ops = FakeOps{ .status_after_n = 1 };
    try std.testing.expectEqual(lu.ok, lu.standbyTicks(&ops, 16384));
    try std.testing.expectEqual(@as(u8, lu.mode_software_std), ops.last_mode);
    try std.testing.expectEqualSlices(Step, &.{
        .ulpt_start,
        .ulpt_get_status,
        .wait_eval,
        .ulpt_get_status,
        .wait_eval,
        .prcr_unlock,
        .enter_sleep,
        .prcr_relock,
        .ulpt_stop,
    }, ops.steps[0..ops.n]);
}

test "standbyTicks rejects zero and cleans up on timeout or sleep failure" {
    var ops = FakeOps{};
    try std.testing.expectEqual(lu.err_invalid_arg, lu.standbyTicks(&ops, 0));

    var timeout_ops = FakeOps{ .status_val = 0 };
    try std.testing.expectEqual(lu.err_hw_timeout, lu.standbyTicks(&timeout_ops, 100));
    try std.testing.expectEqual(@as(u32, lu.start_poll_max), timeout_ops.status_reads);
    try std.testing.expectEqual(@as(u32, 1), timeout_ops.stop_calls);
    try std.testing.expectEqual(Step.ulpt_stop, timeout_ops.last_step);

    var sleep_fail_ops = FakeOps{ .fail_enter_sleep = lu.err_invalid_arg };
    try std.testing.expectEqual(lu.err_invalid_arg, lu.standbyTicks(&sleep_fail_ops, 100));
    try std.testing.expectEqualSlices(Step, &.{
        .ulpt_start, .ulpt_get_status, .wait_eval, .prcr_unlock, .enter_sleep, .prcr_relock, .ulpt_stop,
    }, sleep_fail_ops.steps[0..sleep_fail_ops.n]);
}

test "standbyMs converts ms cleanly and disarm stops timer, clears WUPEN1, and releases ISR" {
    var ops = FakeOps{ .slot_lookup = 1 };
    try std.testing.expectEqual(lu.ok, lu.standbyMs(&ops, 250));
    try std.testing.expectEqual(@as(u32, 8192), ops.last_ticks);

    ops.n = 0;
    try std.testing.expectEqual(lu.ok, lu.disarm(&ops));
    try std.testing.expectEqualSlices(Step, &.{
        .ulpt_stop, .clear_wupen1, .isr_lookup, .isr_unreg,
    }, ops.steps[0..ops.n]);
    try std.testing.expectEqual(lu.isr_slot_none, ops.slot_lookup);
}
