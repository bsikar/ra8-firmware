//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 release, halt and run-state over the CPU_CTRL block (RA8FW-766).
//! Register access, the ACT poll and logging
//! go through a `hw` value so host tests run on in-memory registers.
//! HUM Ch 2.9.1 (CPU1INITVTOR, CPU1WAITCR, CPU1ACTCSR).

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;
pub const timeout: u16 = 0x108;
pub const null_ptr: u16 = 0x504;

/// `ra8_dual_core_field_t`.
const waitcr_cpuwait: u8 = 1 << 0;
const actcsr_actreq: u16 = 1 << 0;
const actcsr_act: u16 = 1 << 7;
pub const actcsr_key_shift: u4 = 8;
pub const actcsr_key: u16 = 0xA5;
/// Maximum poll iterations waiting for CPU1 release.
const release_poll_max: u32 = 1_000_000;
/// CPU1INITVTOR wants a 128 B aligned vector table; the stack is AAPCS 8 B.
pub const align_vtor: usize = 128;
pub const align_sp: usize = 8;

/// The keyed ACTREQ write: 0xA5 in the key byte, ACTREQ set.
const actreq_word: u16 = (actcsr_key << actcsr_key_shift) | actcsr_actreq;

fn waitAct(hw: anytype) u16 {
    var i: u32 = 0;
    while (i < release_poll_max) : (i += 1) {
        const act_set = (hw.actcsrRead() & actcsr_act) != 0;
        if (hw.actPoll(i, act_set)) return ok;
    }
    hw.logError("release: ACTCSR.ACT did not assert");
    return timeout;
}

/// Argument checks, cache clean, CPU1INITVTOR, DSB, CPU1WAITCR = 0, DSB, and
/// the keyed ACTREQ, then a bounded poll for ACT (HUM Ch 2.9.1.9 p 130).
pub fn release(hw: anytype, is_cpu0: bool, entry: ?*anyopaque, sp: ?*anyopaque) u16 {
    if (entry == null or sp == null) {
        hw.logError("release: NULL entry or sp");
        return null_ptr;
    }
    const e = @intFromPtr(entry);
    if (e & (align_vtor - 1) != 0) {
        hw.logError("release: entry not 128-byte aligned");
        return invalid_arg;
    }
    if (@intFromPtr(sp) & (align_sp - 1) != 0) {
        hw.logError("release: sp not 8-byte aligned");
        return invalid_arg;
    }
    if (!is_cpu0) {
        hw.logError("release: caller is not CPU0");
        return not_supported;
    }
    hw.cacheClean();
    hw.initvtorWrite(@truncate(e));
    hw.dsb();
    hw.waitcrWrite(0);
    hw.dsb();
    hw.actcsrWrite(actreq_word);
    return waitAct(hw);
}

pub fn halt(hw: anytype, is_cpu0: bool) u16 {
    if (!is_cpu0) {
        hw.logError("halt: caller is not CPU0");
        return not_supported;
    }
    hw.dsb();
    hw.waitcrWrite(waitcr_cpuwait);
    return ok;
}

/// Running means ACT is set and CPUWAIT is clear.
pub fn isRunning(hw: anytype) bool {
    if (hw.actcsrRead() & actcsr_act == 0) return false;
    return hw.waitcrRead() & waitcr_cpuwait == 0;
}

/// The off-target register model: a write without the 0xA5 key is
/// ignored, ACTREQ latches ACT, and WAITCR keeps only CPUWAIT.
pub const Fake = extern struct {
    initvtor: u32 = 0,
    actcsr: u16 = 0,
    waitcr: u8 = 0,

    pub fn writeActcsr(f: *Fake, value: u16) void {
        if ((value >> actcsr_key_shift) & 0xFF != actcsr_key) return;
        if (value & actcsr_actreq != 0) f.actcsr |= actcsr_act;
    }
    pub fn writeWaitcr(f: *Fake, value: u8) void {
        f.waitcr = value & waitcr_cpuwait;
    }
};

const std = @import("std");
const dc = @This();

const Rec = struct {
    regs: dc.Fake = .{},
    order: [8]u8 = undefined,
    n: usize = 0,
    polls: u32 = 0,
    errors: u8 = 0,
    stuck: bool = false,

    fn note(r: *Rec, c: u8) void {
        r.order[r.n] = c;
        r.n += 1;
    }
    pub fn cacheClean(r: *Rec) void {
        r.note('c');
    }
    pub fn dsb(r: *Rec) void {
        r.note('d');
    }
    pub fn actcsrRead(r: *Rec) u16 {
        return r.regs.actcsr;
    }
    pub fn actcsrWrite(r: *Rec, v: u16) void {
        r.note('a');
        if (!r.stuck) r.regs.writeActcsr(v);
    }
    pub fn waitcrRead(r: *Rec) u8 {
        return r.regs.waitcr;
    }
    pub fn waitcrWrite(r: *Rec, v: u8) void {
        r.note('w');
        r.regs.writeWaitcr(v);
    }
    pub fn initvtorWrite(r: *Rec, v: u32) void {
        r.note('v');
        r.regs.initvtor = v;
    }
    pub fn actPoll(r: *Rec, _: u32, cond: bool) bool {
        r.polls += 1;
        return cond;
    }
    pub fn logError(r: *Rec, _: [:0]const u8) void {
        r.errors += 1;
    }
};

const test_entry: ?*anyopaque = @ptrFromInt(0x020C_0000);
const stack: ?*anyopaque = @ptrFromInt(0x2204_0000);

test "release rejects null, misaligned and non-CPU0 callers before any write" {
    var r = Rec{};
    try std.testing.expectEqual(dc.null_ptr, dc.release(&r, true, null, stack));
    try std.testing.expectEqual(dc.null_ptr, dc.release(&r, true, test_entry, null));
    try std.testing.expectEqual(dc.invalid_arg, dc.release(&r, true, @ptrFromInt(0x020C_0040), stack));
    try std.testing.expectEqual(dc.invalid_arg, dc.release(&r, true, test_entry, @ptrFromInt(0x2204_0004)));
    try std.testing.expectEqual(dc.not_supported, dc.release(&r, false, test_entry, stack));
    try std.testing.expectEqual(@as(usize, 0), r.n);
    try std.testing.expectEqual(@as(u8, 5), r.errors);
}

test "release cleans cache, barriers, writes INITVTOR, WAITCR, ACTCSR in order and sees ACT" {
    var r = Rec{};
    r.regs.waitcr = dc.waitcr_cpuwait;
    try std.testing.expectEqual(dc.ok, dc.release(&r, true, test_entry, stack));
    try std.testing.expectEqualSlices(u8, "cvdwda", r.order[0..r.n]);
    try std.testing.expectEqual(@as(u32, 0x020C_0000), r.regs.initvtor);
    try std.testing.expectEqual(@as(u8, 0), r.regs.waitcr);
    try std.testing.expectEqual(@as(u32, 1), r.polls);
    try std.testing.expect(dc.isRunning(&r));
}

test "release times out after the poll budget when ACT never asserts" {
    var r = Rec{ .stuck = true };
    try std.testing.expectEqual(dc.timeout, dc.release(&r, true, test_entry, stack));
    try std.testing.expectEqual(dc.release_poll_max, r.polls);
    try std.testing.expectEqual(@as(u8, 1), r.errors);
}

test "halt sets CPUWAIT and isRunning follows ACT and CPUWAIT" {
    var r = Rec{};
    try std.testing.expect(!dc.isRunning(&r));
    r.regs.actcsr = dc.actcsr_act;
    try std.testing.expect(dc.isRunning(&r));
    try std.testing.expectEqual(dc.ok, dc.halt(&r, true));
    try std.testing.expectEqualSlices(u8, "dw", r.order[0..r.n]);
    try std.testing.expectEqual(dc.waitcr_cpuwait, r.regs.waitcr);
    try std.testing.expect(!dc.isRunning(&r));
    try std.testing.expectEqual(dc.not_supported, dc.halt(&r, false));
}

test "fake ACTCSR ignores unkeyed writes and latches ACT on ACTREQ" {
    var f = dc.Fake{};
    f.writeActcsr(dc.actcsr_actreq);
    try std.testing.expectEqual(@as(u16, 0), f.actcsr);
    f.writeActcsr(dc.actreq_word);
    try std.testing.expectEqual(dc.actcsr_act, f.actcsr);
    f.writeWaitcr(0xFF);
    try std.testing.expectEqual(dc.waitcr_cpuwait, f.waitcr);
}
