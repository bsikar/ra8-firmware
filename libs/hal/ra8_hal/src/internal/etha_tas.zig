//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ETHA time-aware shaper flows (RA8FW-590). Pure: one
//! port's ETHA block comes in through a `regs` value (read32/write32 by
//! offset) and logging through an `ops` value. Implements three HUM flows
//! verbatim: TAS RAM reset (Figure 32.8 p 1667), TAS setting with the
//! per-entry learn (Figures 32.11 / 32.14 p 1675-1677) and TAS entry read
//! (Figure 32.15 p 1678).

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const busy: u16 = 0x109;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const port_bases = [_]usize{ 0x403C_A000, 0x403C_C000 };

const off_tasc: usize = 0x300;
pub const off_igsc: usize = 0x304;
pub const off_enc: usize = 0x320; // EATASENC[8], stride 4
pub const off_cstc0: usize = 0x3A0;
pub const off_cstc1: usize = 0x3A4;
pub const off_ctc: usize = 0x3B0;
const off_gl0: usize = 0x3C0;
const off_gl1: usize = 0x3C4;
const off_glr: usize = 0x3C8;
const off_gr: usize = 0x3D0;
const off_grr: usize = 0x3D4;
const off_rirm: usize = 0x3E4;

pub const tc_count = 8;
pub const entries_max: u32 = 119;
pub const spins: u32 = 100_000;
pub const mask_gtl: u32 = 0x0FFF_FFFF;
pub const mask_gal: u32 = 0xFF;
pub const mask_aen: u32 = 0x1FF;
const gate_state_bit: u32 = 1 << 28; // EATASGL1.TASGSL / EATASGRR.TASGSR
const busy_bit: u32 = 1 << 31; // EATASGLR.GL / EATASGRR.GR
const rirm_start: u32 = 1 << 0; // EATASRIRM.TASRIOG
const rirm_ready: u32 = 1 << 1; // EATASRIRM.TASRR
const tasc_tase: u32 = 1 << 0;
const tasc_tascc: u32 = 1 << 1;
const tasc_tasci: u32 = 1 << 2;

/// `ra8_etha_tas_entry_t`.
pub const Entry = extern struct { gate_time_ns: u32 = 0, gate_open: bool = false };
/// `ra8_etha_tas_queue_t`.
pub const Queue = extern struct { entries: ?[*]const Entry = null, count: u16 = 0 };
pub const Queues = [tc_count]Queue;

pub fn portBase(port: u8) ?usize {
    return if (port < port_bases.len) port_bases[port] else null;
}

/// ra8_hw_wait_flag_set32 / clear32: `budget` reads via `regs.eval`, then hw_timeout.
pub fn wait(regs: anytype, off: usize, mask: u32, want_set: bool, budget: u32) u16 {
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        const cond = (regs.read32(off) & mask != 0) == want_set;
        if (regs.eval(off, i, cond)) return ok;
    }
    return hw_timeout;
}

/// Figure 32.14: address, then GL1 (which raises GL), then poll GL clear.
fn learnEntry(regs: anytype, ops: anytype, address: u32, entry: *const Entry) u16 {
    regs.write32(off_gl0, address & mask_gal);
    var gl1 = entry.gate_time_ns & mask_gtl;
    if (entry.gate_open) gl1 |= gate_state_bit;
    regs.write32(off_gl1, gl1);
    const e = wait(regs, off_glr, busy_bit, false, spins);
    if (e != ok) ops.logError("etha_tas: EATASGLR.GL never cleared");
    return e;
}

/// Rejects the whole schedule before any write: per-queue entry pointers,
/// TASGTL[27:0] gate times and the TAS RAM capacity (HUM p 1647).
pub fn validate(ops: anytype, queues: *const Queues) u16 {
    var total: u32 = 0;
    for (queues) |q| {
        if (q.count == 0) continue;
        const entries = q.entries orelse {
            ops.logError("etha_tas: queue entries null");
            return null_ptr;
        };
        total += q.count;
        if (total > entries_max) {
            ops.logError("etha_tas: total entries exceed TAS RAM capacity");
            return invalid_arg;
        }
        for (entries[0..q.count]) |en| {
            if (en.gate_time_ns > mask_gtl) {
                ops.logError("etha_tas: gate time exceeds TASGTL[27:0]");
                return invalid_arg;
            }
        }
    }
    return ok;
}

/// Queues' blocks sit back to back from the hardware's TASCA base.
fn learnAll(regs: anytype, ops: anytype, queues: *const Queues, base: u32) u16 {
    var address = base;
    for (queues) |q| {
        const entries = q.entries orelse continue;
        for (entries[0..q.count]) |*en| {
            const e = learnEntry(regs, ops, address, en);
            if (e != ok) return e;
            address += 1;
        }
    }
    return ok;
}

fn programTiming(regs: anytype, queues: *const Queues, igs: u8, cycle_ns: u32, start: u64) void {
    regs.write32(off_igsc, igs);
    for (queues, 0..) |q, i| regs.write32(off_enc + 4 * i, q.count & mask_aen);
    regs.write32(off_cstc0, @truncate(start));
    regs.write32(off_cstc1, @truncate(start >> 32));
    regs.write32(off_ctc, cycle_ns);
}

/// Figure 32.8: start the TAS RAM init, wait for TASRR.
pub fn ramReset(regs: anytype, ops: anytype) u16 {
    regs.write32(off_rirm, rirm_start);
    const e = wait(regs, off_rirm, rirm_ready, true, spins);
    if (e != ok) ops.logError("etha_tas_ram_reset: EATASRIRM.TASRR never asserted");
    return e;
}

/// Figure 32.11. Commit sets TASE always and TASCC only when this replaces
/// a running schedule.
pub fn setSchedule(regs: anytype, ops: anytype, queues: *const Queues, igs: u8, cycle_ns: u32, start: u64) u16 {
    const v = validate(ops, queues);
    if (v != ok) return v;
    const tasc = regs.read32(off_tasc);
    if (tasc & tasc_tasci != 0) {
        ops.logError("etha_set_tas_schedule: EATASC.TASCI set");
        return busy;
    }
    programTiming(regs, queues, igs, cycle_ns, start);
    const l = learnAll(regs, ops, queues, (tasc >> 16) & mask_gal);
    if (l != ok) return l;
    var commit = tasc | tasc_tase;
    if (tasc & tasc_tase != 0) commit |= tasc_tascc else commit &= ~tasc_tascc;
    regs.write32(off_tasc, commit);
    return ok;
}

/// Figure 32.15: address, poll GR clear, then read the result.
pub fn readEntry(regs: anytype, ops: anytype, address: u8, out: *Entry) u16 {
    regs.write32(off_gr, address);
    const e = wait(regs, off_grr, busy_bit, false, spins);
    if (e != ok) {
        ops.logError("etha_read_tas_entry: EATASGRR.GR never cleared");
        return e;
    }
    const grr = regs.read32(off_grr);
    out.* = .{ .gate_time_ns = grr & mask_gtl, .gate_open = grr & gate_state_bit != 0 };
    return ok;
}

pub fn enable(regs: anytype, on: bool) u16 {
    const tasc = regs.read32(off_tasc);
    regs.write32(off_tasc, if (on) tasc | tasc_tase else tasc & ~tasc_tase);
    return ok;
}

const std = @import("std");
const tas = @This();

/// One port's ETHA block. GLR/GRR report busy for `busy_reads` reads after
/// each GL1/GR write; RIRM reports ready after `ready_reads` reads. A
/// negative count never settles. Writes are logged in order.
const Regs = struct {
    mem: [0x400]u32 = @splat(0),
    log: [64][2]u32 = undefined,
    n: usize = 0,
    busy_reads: i32 = 2,
    ready_reads: i32 = 1,
    left: i32 = 0,
    learned: [8]u32 = undefined,
    nl: usize = 0,
    force_eval: ?bool = null,
    eval_calls: u32 = 0,

    pub fn read32(self: *Regs, off: usize) u32 {
        if (off == tas.off_glr or off == tas.off_grr) {
            if (self.left != 0) {
                if (self.left > 0) self.left -= 1;
                return self.mem[off / 4] | (1 << 31);
            }
        }
        if (off == tas.off_rirm) {
            if (self.left != 0) {
                if (self.left > 0) self.left -= 1;
                return 0;
            }
            return 2;
        }
        return self.mem[off / 4];
    }
    pub fn write32(self: *Regs, off: usize, v: u32) void {
        if (self.n < self.log.len) self.log[self.n] = .{ @intCast(off), v };
        self.n += 1;
        self.mem[off / 4] = v;
        if (off == tas.off_gl1 or off == tas.off_gr) self.left = self.busy_reads;
        if (off == tas.off_rirm) self.left = self.ready_reads;
        if (off == tas.off_gl1 and self.nl < self.learned.len) {
            self.learned[self.nl] = self.mem[tas.off_gl0 / 4];
            self.nl += 1;
        }
    }
    pub fn eval(self: *Regs, _: usize, _: u32, cond: bool) bool {
        self.eval_calls += 1;
        return self.force_eval orelse cond;
    }
    fn lastWrite(self: *Regs, off: usize) ?u32 {
        var i = @min(self.n, self.log.len);
        while (i > 0) : (i -= 1) if (self.log[i - 1][0] == off) return self.log[i - 1][1];
        return null;
    }
};

const Ops = struct {
    err: ?[]const u8 = null,
    pub fn logError(self: *Ops, msg: [:0]const u8) void {
        self.err = msg;
    }
};

const two = [_]tas.Entry{ .{ .gate_time_ns = 500, .gate_open = true }, .{ .gate_time_ns = 1500, .gate_open = false } };
const one = [_]tas.Entry{.{ .gate_time_ns = 0x0FFF_FFFF, .gate_open = true }};

fn queuesOf() tas.Queues {
    var q: tas.Queues = @splat(.{ .entries = null, .count = 0 });
    q[0] = .{ .entries = &two, .count = 2 };
    q[3] = .{ .entries = &one, .count = 1 };
    return q;
}

test "the ABI structs match the ETHA TAS layout on the host" {
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(tas.Entry));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(tas.Entry, "gate_open"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(tas.Queue, "count"));
    try std.testing.expectEqual(@as(?usize, 0x403C_C000), tas.portBase(1));
    try std.testing.expectEqual(@as(?usize, null), tas.portBase(2));
}

test "ram reset starts TASRIOG and waits for TASRR" {
    var r = Regs{ .ready_reads = 3 };
    var o = Ops{};
    try std.testing.expectEqual(tas.ok, tas.ramReset(&r, &o));
    try std.testing.expectEqual([2]u32{ 0x3E4, 1 }, r.log[0]);
    r = .{ .ready_reads = -1 };
    try std.testing.expectEqual(tas.hw_timeout, tas.ramReset(&r, &o));
    try std.testing.expectEqualStrings("etha_tas_ram_reset: EATASRIRM.TASRR never asserted", o.err.?);
}

test "wait gives up after exactly the budget" {
    var r = Regs{ .busy_reads = 5 };
    r.write32(tas.off_gl1, 0);
    try std.testing.expectEqual(tas.hw_timeout, tas.wait(&r, tas.off_glr, 1 << 31, false, 5));
    try std.testing.expectEqual(tas.ok, tas.wait(&r, tas.off_glr, 1 << 31, false, 1));
}

test "validate rejects null entries, wide gate times and an over-full RAM" {
    var o = Ops{};
    var q = queuesOf();
    try std.testing.expectEqual(tas.ok, tas.validate(&o, &q));
    q[5] = .{ .entries = null, .count = 1 };
    try std.testing.expectEqual(tas.null_ptr, tas.validate(&o, &q));
    try std.testing.expectEqualStrings("etha_tas: queue entries null", o.err.?);
    const wide = [_]tas.Entry{.{ .gate_time_ns = 0x1000_0000, .gate_open = false }};
    q[5] = .{ .entries = &wide, .count = 1 };
    try std.testing.expectEqual(tas.invalid_arg, tas.validate(&o, &q));
    try std.testing.expectEqualStrings("etha_tas: gate time exceeds TASGTL[27:0]", o.err.?);
    var many: [120]tas.Entry = @splat(.{ .gate_time_ns = 1, .gate_open = false });
    q = queuesOf();
    q[7] = .{ .entries = &many, .count = 117 };
    try std.testing.expectEqual(tas.invalid_arg, tas.validate(&o, &q));
    try std.testing.expectEqualStrings("etha_tas: total entries exceed TAS RAM capacity", o.err.?);
    q[7].count = 116;
    try std.testing.expectEqual(tas.ok, tas.validate(&o, &q));
}

test "set_schedule programs timing, learns from TASCA and commits TASE" {
    var r = Regs{};
    var o = Ops{};
    r.mem[tas.off_tasc / 4] = 0x0010_0000 | (1 << 1); // TASCA = 0x10, stale TASCC
    var q = queuesOf();
    try std.testing.expectEqual(tas.ok, tas.setSchedule(&r, &o, &q, 0xA5, 1_000_000, 0x1_2345_6789));
    try std.testing.expectEqual([2]u32{ 0x304, 0xA5 }, r.log[0]);
    try std.testing.expectEqual(@as(?u32, 2), r.lastWrite(0x320));
    try std.testing.expectEqual(@as(?u32, 1), r.lastWrite(0x320 + 4 * 3));
    try std.testing.expectEqual(@as(?u32, 0), r.lastWrite(0x320 + 4 * 7));
    try std.testing.expectEqual(@as(?u32, 0x2345_6789), r.lastWrite(0x3A0));
    try std.testing.expectEqual(@as(?u32, 1), r.lastWrite(0x3A4));
    try std.testing.expectEqual(@as(?u32, 1_000_000), r.lastWrite(0x3B0));
    try std.testing.expectEqual(@as(usize, 3), r.nl);
    try std.testing.expectEqual([3]u32{ 0x10, 0x11, 0x12 }, r.learned[0..3].*);
    try std.testing.expectEqual(@as(?u32, 0x1000_0000 | 0x0FFF_FFFF), r.lastWrite(0x3C4));
    try std.testing.expectEqual(@as(?u32, 0x0010_0001), r.lastWrite(0x300));
}

test "set_schedule over a running schedule sets TASCC" {
    var r = Regs{};
    var o = Ops{};
    r.mem[tas.off_tasc / 4] = 1;
    var q = queuesOf();
    try std.testing.expectEqual(tas.ok, tas.setSchedule(&r, &o, &q, 0, 1, 0));
    try std.testing.expectEqual(@as(?u32, 3), r.lastWrite(0x300));
    try std.testing.expectEqual([2]u32{ 0x3C0, 0 }, r.log[12]);
}

test "set_schedule refuses while TASCI is set and writes nothing" {
    var r = Regs{};
    var o = Ops{};
    r.mem[tas.off_tasc / 4] = 1 << 2;
    var q = queuesOf();
    try std.testing.expectEqual(tas.busy, tas.setSchedule(&r, &o, &q, 0, 1, 0));
    try std.testing.expectEqualStrings("etha_set_tas_schedule: EATASC.TASCI set", o.err.?);
    try std.testing.expectEqual(@as(usize, 0), r.n);
}

test "a learn that never lands stops before the commit" {
    var r = Regs{ .busy_reads = -1 };
    var o = Ops{};
    var q = queuesOf();
    try std.testing.expectEqual(tas.hw_timeout, tas.setSchedule(&r, &o, &q, 0, 1, 0));
    try std.testing.expectEqualStrings("etha_tas: EATASGLR.GL never cleared", o.err.?);
    try std.testing.expectEqual(@as(usize, 1), r.nl);
    try std.testing.expectEqual(@as(?u32, null), r.lastWrite(0x300));
}

test "read_entry waits for GR then decodes time and gate state" {
    var r = Regs{};
    var o = Ops{};
    r.mem[tas.off_grr / 4] = 0x1000_0000 | 0x0ABC_DEF0;
    var e: tas.Entry = undefined;
    try std.testing.expectEqual(tas.ok, tas.readEntry(&r, &o, 0x42, &e));
    try std.testing.expectEqual([2]u32{ 0x3D0, 0x42 }, r.log[0]);
    try std.testing.expectEqual(@as(u32, 0x0ABC_DEF0), e.gate_time_ns);
    try std.testing.expect(e.gate_open);
    r.busy_reads = -1;
    try std.testing.expectEqual(tas.hw_timeout, tas.readEntry(&r, &o, 1, &e));
    try std.testing.expectEqualStrings("etha_read_tas_entry: EATASGRR.GR never cleared", o.err.?);
}

test "enable toggles only TASE" {
    var r = Regs{};
    r.mem[tas.off_tasc / 4] = 0x0010_0002;
    try std.testing.expectEqual(tas.ok, tas.enable(&r, true));
    try std.testing.expectEqual(@as(u32, 0x0010_0003), r.mem[tas.off_tasc / 4]);
    try std.testing.expectEqual(tas.ok, tas.enable(&r, false));
    try std.testing.expectEqual(@as(u32, 0x0010_0002), r.mem[tas.off_tasc / 4]);
}

test "wait honours Regs.eval override in ramReset" {
    var o = Ops{};
    var r_ok = Regs{ .ready_reads = -1, .force_eval = true };
    try std.testing.expectEqual(tas.ok, tas.ramReset(&r_ok, &o));
    try std.testing.expectEqual(@as(u32, 1), r_ok.eval_calls);

    var r_fail = Regs{ .ready_reads = 0, .force_eval = false };
    try std.testing.expectEqual(tas.hw_timeout, tas.ramReset(&r_fail, &o));
    try std.testing.expectEqual(tas.spins, r_fail.eval_calls);
}

test "validate rejects count past TAS RAM capacity before reading entries" {
    var o = Ops{};
    var q = queuesOf();
    const single = [_]tas.Entry{.{ .gate_time_ns = 1, .gate_open = true }};
    q[0] = .{ .entries = &single, .count = 500 };
    try std.testing.expectEqual(tas.invalid_arg, tas.validate(&o, &q));
    try std.testing.expectEqualStrings("etha_tas: total entries exceed TAS RAM capacity", o.err.?);
}
