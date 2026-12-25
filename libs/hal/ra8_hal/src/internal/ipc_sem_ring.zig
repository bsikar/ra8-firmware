//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! IPC hardware semaphores, cross-core NMI and the semaphore-guarded
//! SPSC ring (HUM Ch 3), RA8FW-606. Pure logic; the HAL exports live in
//! ipc_sem_ring.zig. `hw` provides read32(addr), write32(addr, u32),
//! barrier(), sendEvent(channel, event) u16 and err(msg).

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const busy: u16 = 0x109;
pub const no_data: u16 = 0x10A;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const base: usize = 0x4002_0000;
const nmi_base: usize = base + 0x80;
const nmi_stride: usize = 0x10;
pub const off_nmista: usize = 0x0;
const off_nmiset: usize = 0x4;
pub const off_nmiclr: usize = 0x8;
pub const sem_count: u8 = 16;
pub const nmi_unit_count: u8 = 2;
pub const channel_count: u8 = 4;
pub const irq_event_count: u8 = 8;
pub const sem_take_max: u16 = 1024;
const lock: u32 = 1;
const nmi_bit: u32 = 1;

pub const NmiFn = *const fn (ctx: ?*anyopaque, unit: u8) callconv(.c) void;

/// The attached NMI handler; file-static state in the C.
pub const NmiSlot = struct {
    func: ?NmiFn = null,
    ctx: ?*anyopaque = null,
};

/// `ra8_ipc_ring_t`.
pub const Ring = extern struct {
    slots: ?[*]u32 = null,
    head: ?*u32 = null,
    tail: ?*u32 = null,
    capacity: u32 = 0,
    channel: u8 = 0,
    sem_id: u8 = 0,
    notify_id: u8 = 0,
};

pub fn semAddr(id: u8) usize {
    return base + @as(usize, id) * 4;
}

fn nmiAddr(unit: u8) usize {
    return nmi_base + @as(usize, unit) * nmi_stride;
}

/// `ra8_ipc_sem_try_take`: the 32-bit read sets LOCK and returns the
/// previous state.
pub fn semTryTake(hw: anytype, id: u8) u16 {
    if (id >= sem_count) return invalid_arg;
    if (hw.read32(semAddr(id)) & lock != 0) return busy;
    hw.barrier();
    return ok;
}

/// `ra8_ipc_sem_take_timeout`: spin up to `max_spins` (capped at 1024).
pub fn semTakeTimeout(hw: anytype, id: u8, max_spins: u16) u16 {
    if (id >= sem_count or max_spins == 0) return invalid_arg;
    const spins = @min(max_spins, sem_take_max);
    var i: u16 = 0;
    while (i < spins) : (i += 1) {
        if (hw.read32(semAddr(id)) & lock == 0) {
            hw.barrier();
            return ok;
        }
    }
    return hw_timeout;
}

/// `ra8_ipc_sem_release`: release barrier, then W1C LOCK.
pub fn semRelease(hw: anytype, id: u8) u16 {
    if (id >= sem_count) return invalid_arg;
    hw.barrier();
    hw.write32(semAddr(id), lock);
    return ok;
}

/// `ra8_ipc_sem_is_locked`: the probe read takes the lock, so give it
/// back when it was free.
pub fn semIsLocked(hw: anytype, id: u8, out_opt: ?*bool) u16 {
    const out = out_opt orelse {
        hw.err("out_locked must not be nullptr");
        return null_ptr;
    };
    if (id >= sem_count) return invalid_arg;
    const prev = hw.read32(semAddr(id)) & lock;
    out.* = prev != 0;
    if (prev == 0) hw.write32(semAddr(id), lock);
    return ok;
}

/// `ra8_ipc_nmi_send`.
pub fn nmiSend(hw: anytype, unit: u8) u16 {
    if (unit >= nmi_unit_count) return invalid_arg;
    hw.write32(nmiAddr(unit) + off_nmiset, nmi_bit);
    return ok;
}

/// `ra8_ipc_nmi_clear`.
pub fn nmiClear(hw: anytype, unit: u8) u16 {
    if (unit >= nmi_unit_count) return invalid_arg;
    hw.write32(nmiAddr(unit) + off_nmiclr, nmi_bit);
    return ok;
}

/// `ra8_ipc_nmi_get_status`.
pub fn nmiGetStatus(hw: anytype, unit: u8, out_opt: ?*bool) u16 {
    const out = out_opt orelse {
        hw.err("out_pending must not be nullptr");
        return null_ptr;
    };
    if (unit >= nmi_unit_count) return invalid_arg;
    out.* = hw.read32(nmiAddr(unit) + off_nmista) & nmi_bit != 0;
    return ok;
}

/// `ra8_ipc_dispatch_nmi`: run the handler only when NMISTA is set,
/// then acknowledge with NMICLR.
pub fn dispatchNmi(hw: anytype, slot: *const NmiSlot, unit: u8) void {
    if (unit >= nmi_unit_count) return;
    if (hw.read32(nmiAddr(unit) + off_nmista) & nmi_bit == 0) return;
    const func = slot.func;
    const ctx = slot.ctx;
    if (func) |f| f(ctx, unit);
    hw.write32(nmiAddr(unit) + off_nmiclr, nmi_bit);
}

fn validate(ring: *const Ring) u16 {
    const cap = ring.capacity;
    if (cap == 0 or (cap & (cap - 1)) != 0) return invalid_arg;
    if (ring.channel >= channel_count) return invalid_arg;
    if (ring.sem_id >= sem_count) return invalid_arg;
    if (ring.notify_id >= irq_event_count) return invalid_arg;
    return ok;
}

/// `ra8_ipc_ring_init`.
pub fn ringInit(hw: anytype, ring_opt: ?*Ring) u16 {
    const ring = ring_opt orelse return nullErr(hw, "ring must not be nullptr");
    if (ring.slots == null) return nullErr(hw, "ring slots must not be nullptr");
    const head = ring.head orelse return nullErr(hw, "ring head must not be nullptr");
    const tail = ring.tail orelse return nullErr(hw, "ring tail must not be nullptr");
    const rc = validate(ring);
    if (rc != ok) return rc;
    head.* = 0;
    tail.* = 0;
    return ok;
}

fn nullErr(hw: anytype, msg: [*:0]const u8) u16 {
    hw.err(msg);
    return null_ptr;
}

/// `ra8_ipc_ring_produce`: append under the semaphore, then raise the
/// notify event on the peer channel.
pub fn ringProduce(hw: anytype, ring_opt: ?*Ring, payload: u32) u16 {
    const ring = ring_opt orelse return nullErr(hw, "ring must not be nullptr");
    const head_ptr = ring.head orelse return nullErr(hw, "ring.head must not be nullptr");
    const tail_ptr = ring.tail orelse return nullErr(hw, "ring.tail must not be nullptr");
    const ring_slots = ring.slots orelse return nullErr(hw, "ring.slots must not be nullptr");
    if (ring.capacity == 0 or (ring.capacity & (ring.capacity - 1)) != 0) return invalid_arg;
    const take = semTryTake(hw, ring.sem_id);
    if (take != ok) return take;
    const head = head_ptr.*;
    const tail = tail_ptr.*;
    if (head -% tail >= ring.capacity) {
        _ = semRelease(hw, ring.sem_id);
        return busy;
    }
    ring_slots[head & (ring.capacity -% 1)] = payload;
    head_ptr.* = head +% 1;
    const rel = semRelease(hw, ring.sem_id);
    if (rel != ok) return rel;
    return hw.sendEvent(ring.channel, ring.notify_id);
}

/// `ra8_ipc_ring_consume`.
pub fn ringConsume(hw: anytype, ring_opt: ?*Ring, out_opt: ?*u32) u16 {
    const ring = ring_opt orelse return nullErr(hw, "ring must not be nullptr");
    const out = out_opt orelse return nullErr(hw, "out_payload must not be nullptr");
    const head_ptr = ring.head orelse return nullErr(hw, "ring.head must not be nullptr");
    const tail_ptr = ring.tail orelse return nullErr(hw, "ring.tail must not be nullptr");
    const ring_slots = ring.slots orelse return nullErr(hw, "ring.slots must not be nullptr");
    if (ring.capacity == 0 or (ring.capacity & (ring.capacity - 1)) != 0) return invalid_arg;
    const take = semTryTake(hw, ring.sem_id);
    if (take != ok) return take;
    const head = head_ptr.*;
    const tail = tail_ptr.*;
    if (head == tail) {
        _ = semRelease(hw, ring.sem_id);
        return no_data;
    }
    out.* = ring_slots[tail & (ring.capacity -% 1)];
    tail_ptr.* = tail +% 1;
    return semRelease(hw, ring.sem_id);
}

/// `ra8_ipc_ring_is_empty`.
pub fn ringIsEmpty(hw: anytype, ring_opt: ?*const Ring, out_opt: ?*bool) u16 {
    const ring = ring_opt orelse return nullErr(hw, "ring must not be nullptr");
    const out = out_opt orelse return nullErr(hw, "out_empty must not be nullptr");
    const head_ptr = ring.head orelse return nullErr(hw, "ring.head must not be nullptr");
    const tail_ptr = ring.tail orelse return nullErr(hw, "ring.tail must not be nullptr");
    out.* = head_ptr.* == tail_ptr.*;
    return ok;
}

/// `ra8_ipc_ring_is_full`.
pub fn ringIsFull(hw: anytype, ring_opt: ?*const Ring, out_opt: ?*bool) u16 {
    const ring = ring_opt orelse return nullErr(hw, "ring must not be nullptr");
    const out = out_opt orelse return nullErr(hw, "out_full must not be nullptr");
    const head_ptr = ring.head orelse return nullErr(hw, "ring.head must not be nullptr");
    const tail_ptr = ring.tail orelse return nullErr(hw, "ring.tail must not be nullptr");
    out.* = head_ptr.* -% tail_ptr.* >= ring.capacity;
    return ok;
}

const std = @import("std");
const ipc = @This();

/// Models IPCSEMn read-to-set / W1C and the NMI windows.
const Fake = struct {
    sem: [16]u32 = @splat(0),
    nmista: [2]u32 = .{ 0, 0 },
    nmiset: [2]u32 = .{ 0, 0 },
    nmiclr: [2]u32 = .{ 0, 0 },
    reads: usize = 0,
    barriers: usize = 0,
    events: [4]struct { ch: u8, ev: u8 } = undefined,
    event_n: usize = 0,
    errs: usize = 0,
    pub fn read32(self: *Fake, addr: usize) u32 {
        self.reads += 1;
        if (addr < ipc.nmi_base) {
            const i = (addr - ipc.base) / 4;
            const prev = self.sem[i];
            self.sem[i] = 1;
            return prev;
        }
        const u = (addr - ipc.nmi_base) / ipc.nmi_stride;
        return self.nmista[u];
    }
    pub fn write32(self: *Fake, addr: usize, value: u32) void {
        if (addr < ipc.nmi_base) {
            const i = (addr - ipc.base) / 4;
            self.sem[i] &= ~value;
            return;
        }
        const u = (addr - ipc.nmi_base) / ipc.nmi_stride;
        switch ((addr - ipc.nmi_base) % ipc.nmi_stride) {
            ipc.off_nmiset => self.nmiset[u] = value,
            ipc.off_nmiclr => self.nmiclr[u] = value,
            else => unreachable,
        }
    }
    pub fn barrier(self: *Fake) void {
        self.barriers += 1;
    }
    pub fn sendEvent(self: *Fake, ch: u8, ev: u8) u16 {
        self.events[self.event_n] = .{ .ch = ch, .ev = ev };
        self.event_n += 1;
        return ipc.ok;
    }
    pub fn err(self: *Fake, _: [*:0]const u8) void {
        self.errs += 1;
    }
};

test "register addresses match the HUM map" {
    try std.testing.expectEqual(@as(usize, 0x4002_003C), ipc.semAddr(15));
    try std.testing.expectEqual(@as(usize, 0x4002_0090), ipc.nmiAddr(1));
}

test "try take acquires once, then reports busy until released" {
    var f = Fake{};
    try std.testing.expectEqual(ipc.ok, ipc.semTryTake(&f, 3));
    try std.testing.expectEqual(ipc.busy, ipc.semTryTake(&f, 3));
    try std.testing.expectEqual(@as(usize, 1), f.barriers);
    try std.testing.expectEqual(ipc.ok, ipc.semRelease(&f, 3));
    try std.testing.expectEqual(@as(u32, 0), f.sem[3]);
    try std.testing.expectEqual(@as(usize, 2), f.barriers);
    try std.testing.expectEqual(ipc.invalid_arg, ipc.semTryTake(&f, 16));
    try std.testing.expectEqual(ipc.invalid_arg, ipc.semRelease(&f, 16));
}

test "take timeout spins at most the capped count" {
    var f = Fake{};
    f.sem[0] = 1;
    try std.testing.expectEqual(ipc.hw_timeout, ipc.semTakeTimeout(&f, 0, 5));
    try std.testing.expectEqual(@as(usize, 5), f.reads);
    f.reads = 0;
    try std.testing.expectEqual(ipc.hw_timeout, ipc.semTakeTimeout(&f, 0, 0xFFFF));
    try std.testing.expectEqual(@as(usize, 1024), f.reads);
    f.sem[1] = 0;
    try std.testing.expectEqual(ipc.ok, ipc.semTakeTimeout(&f, 1, 1));
    try std.testing.expectEqual(ipc.invalid_arg, ipc.semTakeTimeout(&f, 1, 0));
    try std.testing.expectEqual(ipc.invalid_arg, ipc.semTakeTimeout(&f, 16, 1));
}

test "is locked gives a free semaphore back and leaves a held one held" {
    var f = Fake{};
    var locked = true;
    try std.testing.expectEqual(ipc.ok, ipc.semIsLocked(&f, 2, &locked));
    try std.testing.expect(!locked);
    try std.testing.expectEqual(@as(u32, 0), f.sem[2]);
    f.sem[2] = 1;
    try std.testing.expectEqual(ipc.ok, ipc.semIsLocked(&f, 2, &locked));
    try std.testing.expect(locked);
    try std.testing.expectEqual(@as(u32, 1), f.sem[2]);
    try std.testing.expectEqual(ipc.null_ptr, ipc.semIsLocked(&f, 2, null));
    try std.testing.expectEqual(ipc.invalid_arg, ipc.semIsLocked(&f, 16, &locked));
    try std.testing.expectEqual(@as(usize, 1), f.errs);
}

test "nmi send, clear and status hit the unit's window" {
    var f = Fake{};
    try std.testing.expectEqual(ipc.ok, ipc.nmiSend(&f, 1));
    try std.testing.expectEqual(@as(u32, 1), f.nmiset[1]);
    try std.testing.expectEqual(ipc.ok, ipc.nmiClear(&f, 0));
    try std.testing.expectEqual(@as(u32, 1), f.nmiclr[0]);
    var pending = false;
    f.nmista[1] = 1;
    try std.testing.expectEqual(ipc.ok, ipc.nmiGetStatus(&f, 1, &pending));
    try std.testing.expect(pending);
    try std.testing.expectEqual(ipc.invalid_arg, ipc.nmiSend(&f, 2));
    try std.testing.expectEqual(ipc.invalid_arg, ipc.nmiClear(&f, 2));
    try std.testing.expectEqual(ipc.invalid_arg, ipc.nmiGetStatus(&f, 2, &pending));
    try std.testing.expectEqual(ipc.null_ptr, ipc.nmiGetStatus(&f, 0, null));
}

const Seen = struct {
    var unit: ?u8 = null;
    var seen_ctx: ?*anyopaque = null;
    fn handler(ctx: ?*anyopaque, unit_arg: u8) callconv(.c) void {
        unit = unit_arg;
        seen_ctx = ctx;
    }
};

test "dispatch runs the handler only when pending, then acks" {
    var f = Fake{};
    var token: u8 = 0;
    const slot = ipc.NmiSlot{ .func = Seen.handler, .ctx = &token };
    ipc.dispatchNmi(&f, &slot, 0);
    try std.testing.expectEqual(@as(?u8, null), Seen.unit);
    try std.testing.expectEqual(@as(u32, 0), f.nmiclr[0]);
    f.nmista[1] = 1;
    ipc.dispatchNmi(&f, &slot, 1);
    try std.testing.expectEqual(@as(?u8, 1), Seen.unit);
    try std.testing.expectEqual(@as(?*anyopaque, &token), Seen.seen_ctx);
    try std.testing.expectEqual(@as(u32, 1), f.nmiclr[1]);
    f.nmista[0] = 1;
    ipc.dispatchNmi(&f, &ipc.NmiSlot{}, 0);
    try std.testing.expectEqual(@as(u32, 1), f.nmiclr[0]);
    ipc.dispatchNmi(&f, &slot, 2);
}

var slots: [4]u32 = @splat(0);
var test_head: u32 = 7;
var test_tail: u32 = 7;

fn testRing() ipc.Ring {
    return .{ .slots = &slots, .head = &test_head, .tail = &test_tail, .capacity = 4, .channel = 1, .sem_id = 5, .notify_id = 2 };
}

test "ring layout matches ra8_ipc_ring_t" {
    try std.testing.expectEqual(3 * @sizeOf(usize), @offsetOf(ipc.Ring, "capacity"));
    try std.testing.expectEqual(3 * @sizeOf(usize) + 4, @offsetOf(ipc.Ring, "channel"));
    try std.testing.expectEqual(3 * @sizeOf(usize) + 6, @offsetOf(ipc.Ring, "notify_id"));
}

test "ring init zeroes indices and validates its config" {
    var f = Fake{};
    var r = testRing();
    try std.testing.expectEqual(ipc.ok, ipc.ringInit(&f, &r));
    try std.testing.expectEqual(@as(u32, 0), test_head);
    try std.testing.expectEqual(@as(u32, 0), test_tail);
    inline for (.{ .{ "capacity", 0 }, .{ "capacity", 3 }, .{ "channel", 4 }, .{ "sem_id", 16 }, .{ "notify_id", 8 } }) |case| {
        var bad = testRing();
        @field(bad, case[0]) = case[1];
        try std.testing.expectEqual(ipc.invalid_arg, ipc.ringInit(&f, &bad));
    }
    var no_slots = testRing();
    no_slots.slots = null;
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringInit(&f, &no_slots));
    var no_tail = testRing();
    no_tail.tail = null;
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringInit(&f, &no_tail));
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringInit(&f, null));
    try std.testing.expectEqual(@as(usize, 3), f.errs);
}

test "ring produce and consume round trip, full and empty report" {
    var f = Fake{};
    var r = testRing();
    test_head = 0xFFFF_FFFE;
    test_tail = 0xFFFF_FFFE;
    for (0..4) |i| try std.testing.expectEqual(ipc.ok, ipc.ringProduce(&f, &r, @intCast(10 + i)));
    var full = false;
    try std.testing.expectEqual(ipc.ok, ipc.ringIsFull(&f, &r, &full));
    try std.testing.expect(full);
    try std.testing.expectEqual(ipc.busy, ipc.ringProduce(&f, &r, 99));
    try std.testing.expectEqual(@as(u32, 0), f.sem[5]);
    try std.testing.expectEqual(@as(usize, 4), f.event_n);
    try std.testing.expectEqual(@as(u8, 2), f.events[0].ev);
    var got: u32 = 0;
    for (0..4) |i| {
        try std.testing.expectEqual(ipc.ok, ipc.ringConsume(&f, &r, &got));
        try std.testing.expectEqual(@as(u32, @intCast(10 + i)), got);
    }
    var empty = false;
    try std.testing.expectEqual(ipc.ok, ipc.ringIsEmpty(&f, &r, &empty));
    try std.testing.expect(empty);
    try std.testing.expectEqual(ipc.no_data, ipc.ringConsume(&f, &r, &got));
    try std.testing.expectEqual(@as(u32, 0), f.sem[5]);
}

test "ring ops report busy when the semaphore is held and reject nulls" {
    var f = Fake{};
    var r = testRing();
    f.sem[5] = 1;
    var got: u32 = 0;
    try std.testing.expectEqual(ipc.busy, ipc.ringProduce(&f, &r, 1));
    try std.testing.expectEqual(ipc.busy, ipc.ringConsume(&f, &r, &got));
    try std.testing.expectEqual(@as(usize, 0), f.event_n);
    var b = false;
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringProduce(&f, null, 1));
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringConsume(&f, &r, null));
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringIsEmpty(&f, null, &b));
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringIsFull(&f, &r, null));
    try std.testing.expectEqual(@as(usize, 4), f.errs);
}

test "ringProduce and ringConsume reject uninitialized ring without leaking semaphore" {
    var f = Fake{};
    var uninit: ipc.Ring = .{ .sem_id = 3, .capacity = 4 };
    var out: u32 = 0;
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringProduce(&f, &uninit, 0x1234));
    try std.testing.expectEqual(@as(u32, 0), f.sem[3]);
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringConsume(&f, &uninit, &out));
    try std.testing.expectEqual(@as(u32, 0), f.sem[3]);
    var flag: bool = false;
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringIsEmpty(&f, &uninit, &flag));
    try std.testing.expectEqual(ipc.null_ptr, ipc.ringIsFull(&f, &uninit, &flag));
}
