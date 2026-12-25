//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NVIC + ICU IELSR slot allocator (RA8FW-760). One slot per IELSR route;
//! slot n drives NVIC line n. Generic over `hw`, which provides
//! nvicEnable/nvicDisable/nvicClearPending/nvicSetPriority(n, prio) and
//! ielsrRead/ielsrWrite(slot, value).

pub const ok: u16 = 0;
pub const err_no_mem: u16 = 0x102;
pub const err_invalid_arg: u16 = 0x103;
pub const err_not_found: u16 = 0x106;
pub const err_exists: u16 = 0x10C;

pub const slot_count: u16 = 96;
const slot_none: u16 = 0xFFFF;
pub const prio_max: u8 = 15;

pub const iels_mask: u32 = 0x0000_03FF;
pub const ir_bit: u5 = 16;
pub const dtce_mask: u32 = 0x0100_0000;

pub const Handler = *const fn (ctx: ?*anyopaque) callconv(.c) void;

pub const Slot = struct {
    handler: ?Handler = null,
    ctx: ?*anyopaque = null,
    event: u16 = 0,
    priority: u8 = 0,
    in_use: bool = false,
};

pub const Pool = [slot_count]Slot;

pub fn init(pool: *Pool, hw: anytype) void {
    for (pool, 0..) |*s, i| {
        const n: u16 = @intCast(i);
        s.* = .{};
        hw.nvicDisable(n);
        hw.nvicClearPending(n);
        hw.ielsrWrite(n, 0);
    }
}

pub fn findEvent(pool: *const Pool, event: u16) u16 {
    for (pool, 0..) |s, i| {
        if (s.in_use and s.event == event) return @intCast(i);
    }
    return slot_none;
}

fn findFree(pool: *const Pool) u16 {
    for (pool, 0..) |s, i| {
        if (!s.in_use) return @intCast(i);
    }
    return slot_none;
}

/// Caller has already rejected a null handler.
pub fn register(pool: *Pool, hw: anytype, event: u16, handler: Handler, ctx: ?*anyopaque, priority: u8, out_slot: ?*u16) u16 {
    if (priority > prio_max) return err_invalid_arg;
    if (findEvent(pool, event) != slot_none) return err_exists;
    const slot = findFree(pool);
    if (slot == slot_none) return err_no_mem;
    pool[slot] = .{ .handler = handler, .ctx = ctx, .event = event, .priority = priority, .in_use = true };
    hw.ielsrWrite(slot, @as(u32, event) & iels_mask);
    hw.nvicClearPending(slot);
    hw.nvicSetPriority(slot, priority);
    hw.nvicEnable(slot);
    if (out_slot) |o| o.* = slot;
    return ok;
}

pub fn unregister(pool: *Pool, hw: anytype, event: u16) u16 {
    const slot = findEvent(pool, event);
    if (slot == slot_none) return err_not_found;
    hw.nvicDisable(slot);
    const HwT = if (@typeInfo(@TypeOf(hw)) == .pointer) @typeInfo(@TypeOf(hw)).pointer.child else @TypeOf(hw);
    if (@hasDecl(HwT, "dsbIsb")) hw.dsbIsb();
    hw.ielsrWrite(slot, 0);
    hw.nvicClearPending(slot);
    pool[slot] = .{};
    return ok;
}

/// Clears the IR flag (W0C) before calling the slot's handler.
pub fn dispatch(pool: *const Pool, hw: anytype, slot: u16) void {
    if (slot >= slot_count) return;
    const s = pool[slot];
    hw.ielsrWrite(slot, hw.ielsrRead(slot) & ~(@as(u32, 1) << ir_bit));
    if (s.handler) |h| h(s.ctx);
}

pub fn setPriority(pool: *Pool, hw: anytype, event: u16, priority: u8) u16 {
    if (priority > prio_max) return err_invalid_arg;
    const slot = findEvent(pool, event);
    if (slot == slot_none) return err_not_found;
    pool[slot].priority = priority;
    hw.nvicSetPriority(slot, priority);
    return ok;
}

pub fn setDtc(pool: *const Pool, hw: anytype, slot: u16, enable: bool) u16 {
    if (slot >= slot_count) return err_invalid_arg;
    if (!pool[slot].in_use) return err_not_found;
    const cur = hw.ielsrRead(slot);
    hw.ielsrWrite(slot, if (enable) cur | dtce_mask else cur & ~dtce_mask);
    return ok;
}

const std = @import("std");
const isr = @This();

const Op = enum { enable, disable, clear, prio, ielsr };

const Fake = struct {
    ielsr: [isr.slot_count]u32 = @splat(0xFFFF_FFFF),
    enabled: [isr.slot_count]bool = @splat(true),
    prio: [isr.slot_count]u8 = @splat(0),
    log: [8]Op = undefined,
    n: usize = 0,

    fn rec(self: *Fake, op: Op) void {
        if (self.n < self.log.len) self.log[self.n] = op;
        self.n += 1;
    }
    pub fn nvicEnable(self: *Fake, n: u16) void {
        self.enabled[n] = true;
        self.rec(.enable);
    }
    pub fn nvicDisable(self: *Fake, n: u16) void {
        self.enabled[n] = false;
        self.rec(.disable);
    }
    pub fn nvicClearPending(self: *Fake, _: u16) void {
        self.rec(.clear);
    }
    pub fn nvicSetPriority(self: *Fake, n: u16, p: u8) void {
        self.prio[n] = p;
        self.rec(.prio);
    }
    pub fn ielsrRead(self: *Fake, slot: u16) u32 {
        return self.ielsr[slot];
    }
    pub fn ielsrWrite(self: *Fake, slot: u16, v: u32) void {
        self.ielsr[slot] = v;
        self.rec(.ielsr);
    }
};

var hits: u32 = 0;
var last_ctx: ?*anyopaque = null;
fn testHandler(ctx: ?*anyopaque) callconv(.c) void {
    hits += 1;
    last_ctx = ctx;
}

fn fresh(f: *Fake) isr.Pool {
    var pool: isr.Pool = undefined;
    isr.init(&pool, f);
    f.n = 0;
    return pool;
}

test "init clears every slot, NVIC line and IELSR" {
    var f = Fake{};
    var pool: isr.Pool = undefined;
    isr.init(&pool, &f);
    for (0..isr.slot_count) |i| {
        try std.testing.expect(!pool[i].in_use);
        try std.testing.expect(!f.enabled[i]);
        try std.testing.expectEqual(@as(u32, 0), f.ielsr[i]);
    }
    try std.testing.expectEqual(@as(usize, 3 * isr.slot_count), f.n);
}

test "register binds the first free slot in hardware order" {
    var f = Fake{};
    var pool = fresh(&f);
    var slot: u16 = 0xAAAA;
    try std.testing.expectEqual(isr.ok, isr.register(&pool, &f, 0x1405, testHandler, null, 5, &slot));
    try std.testing.expectEqual(@as(u16, 0), slot);
    try std.testing.expectEqual(@as(u32, 0x005), f.ielsr[0]); // IELS masked to 10 bits
    try std.testing.expectEqual(@as(u8, 5), f.prio[0]);
    try std.testing.expect(f.enabled[0]);
    try std.testing.expectEqualSlices(Op, &.{ .ielsr, .clear, .prio, .enable }, f.log[0..4]);
    try std.testing.expectEqual(isr.ok, isr.register(&pool, &f, 0x20, testHandler, null, 0, null));
    try std.testing.expectEqual(@as(u16, 1), isr.findEvent(&pool, 0x20));
}

test "register rejects bad priority, duplicates and exhaustion" {
    var f = Fake{};
    var pool = fresh(&f);
    try std.testing.expectEqual(isr.err_invalid_arg, isr.register(&pool, &f, 1, testHandler, null, 16, null));
    try std.testing.expectEqual(isr.ok, isr.register(&pool, &f, 1, testHandler, null, 15, null));
    try std.testing.expectEqual(isr.err_exists, isr.register(&pool, &f, 1, testHandler, null, 1, null));
    for (2..isr.slot_count + 1) |e| {
        try std.testing.expectEqual(isr.ok, isr.register(&pool, &f, @intCast(e), testHandler, null, 1, null));
    }
    var slot: u16 = 7;
    try std.testing.expectEqual(isr.err_no_mem, isr.register(&pool, &f, 500, testHandler, null, 1, &slot));
    try std.testing.expectEqual(@as(u16, 7), slot);
}

test "unregister frees the slot and quiesces it" {
    var f = Fake{};
    var pool = fresh(&f);
    _ = isr.register(&pool, &f, 9, testHandler, null, 3, null);
    f.n = 0;
    try std.testing.expectEqual(isr.ok, isr.unregister(&pool, &f, 9));
    try std.testing.expectEqualSlices(Op, &.{ .disable, .ielsr, .clear }, f.log[0..3]);
    try std.testing.expect(!pool[0].in_use);
    try std.testing.expectEqual(@as(u32, 0), f.ielsr[0]);
    try std.testing.expectEqual(isr.err_not_found, isr.unregister(&pool, &f, 9));
    try std.testing.expectEqual(isr.slot_none, isr.findEvent(&pool, 9));
}

test "dispatch clears IR then calls the testHandler with its context" {
    var f = Fake{};
    var pool = fresh(&f);
    var token: u8 = 0;
    _ = isr.register(&pool, &f, 0x33, testHandler, &token, 2, null);
    f.ielsr[0] = 0x0101_0033;
    hits = 0;
    isr.dispatch(&pool, &f, 0);
    try std.testing.expectEqual(@as(u32, 0x0100_0033), f.ielsr[0]);
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(?*anyopaque, &token), last_ctx);
}

test "dispatch ignores out-of-range slots and empty handlers" {
    var f = Fake{};
    var pool = fresh(&f);
    hits = 0;
    isr.dispatch(&pool, &f, isr.slot_count);
    try std.testing.expectEqual(@as(usize, 0), f.n);
    isr.dispatch(&pool, &f, 4);
    try std.testing.expectEqual(@as(u32, 0), hits);
    try std.testing.expectEqual(@as(usize, 1), f.n);
}

test "setPriority updates a bound event only" {
    var f = Fake{};
    var pool = fresh(&f);
    try std.testing.expectEqual(isr.err_invalid_arg, isr.setPriority(&pool, &f, 1, 16));
    try std.testing.expectEqual(isr.err_not_found, isr.setPriority(&pool, &f, 1, 3));
    _ = isr.register(&pool, &f, 1, testHandler, null, 3, null);
    try std.testing.expectEqual(isr.ok, isr.setPriority(&pool, &f, 1, 12));
    try std.testing.expectEqual(@as(u8, 12), pool[0].priority);
    try std.testing.expectEqual(@as(u8, 12), f.prio[0]);
}

test "setDtc toggles DTCE on bound slots" {
    var f = Fake{};
    var pool = fresh(&f);
    try std.testing.expectEqual(isr.err_invalid_arg, isr.setDtc(&pool, &f, isr.slot_count, true));
    try std.testing.expectEqual(isr.err_not_found, isr.setDtc(&pool, &f, 0, true));
    _ = isr.register(&pool, &f, 0x44, testHandler, null, 1, null);
    try std.testing.expectEqual(isr.ok, isr.setDtc(&pool, &f, 0, true));
    try std.testing.expectEqual(@as(u32, 0x0100_0044), f.ielsr[0]);
    try std.testing.expectEqual(isr.ok, isr.setDtc(&pool, &f, 0, false));
    try std.testing.expectEqual(@as(u32, 0x044), f.ielsr[0]);
}
