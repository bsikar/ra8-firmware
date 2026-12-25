//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Reference eviction policies and policy registry for cache_bench.

const internal = @import("internal_types.zig");

// FIFO --

fn internalFifoInit(cache: *internal.cb_cache_t) i32 {
    const hand: ?*u32 = @ptrCast(@alignCast(cache.policy_workspace));
    cache.policy_data = hand;
    return if (hand == null) 1 else 0;
}

fn internalFifoDeinit(cache: *internal.cb_cache_t) void {
    cache.policy_data = null;
}

fn internalFifoVictim(cache: *internal.cb_cache_t, scanned: *u32) u32 {
    const hand: *u32 = @ptrCast(@alignCast(cache.policy_data.?));
    const f = hand.*;
    hand.* = (hand.* + 1) % cache.capacity;
    scanned.* = 1;
    return f;
}

const s_cb_policy_fifo: internal.cache_policy_t = .{
    .name = "FIFO",
    .meta_bytes = 0,
    .state_base_bytes = @sizeOf(u32),
    .state_frame_bytes = 0,
    .init = internalFifoInit,
    .deinit = internalFifoDeinit,
    .on_access = null,
    .on_insert = null,
    .pick_victim = internalFifoVictim,
};

// Random --

const k_rand_seed: u64 = 0x123456789ABCDEF0;
const k_rand_shift_a: u6 = 13;
const k_rand_shift_b: u6 = 7;
const k_rand_shift_c: u6 = 17;

fn internalRandInit(cache: *internal.cb_cache_t) i32 {
    const s: ?*u64 = @ptrCast(@alignCast(cache.policy_workspace));
    if (s) |ptr| {
        ptr.* = k_rand_seed;
    }
    cache.policy_data = s;
    return if (s == null) 1 else 0;
}

fn internalRandDeinit(cache: *internal.cb_cache_t) void {
    cache.policy_data = null;
}

fn internalRandVictim(cache: *internal.cb_cache_t, scanned: *u32) u32 {
    const s: *u64 = @ptrCast(@alignCast(cache.policy_data.?));
    var x = s.*;
    x ^= x << k_rand_shift_a;
    x ^= x >> k_rand_shift_b;
    x ^= x << k_rand_shift_c;
    s.* = x;
    scanned.* = 1;
    return @intCast(x % @as(u64, cache.capacity));
}

const s_cb_policy_random: internal.cache_policy_t = .{
    .name = "Random",
    .meta_bytes = 0,
    .state_base_bytes = @sizeOf(u64),
    .state_frame_bytes = 0,
    .init = internalRandInit,
    .deinit = internalRandDeinit,
    .on_access = null,
    .on_insert = null,
    .pick_victim = internalRandVictim,
};

// LRU --

const CbLru = extern struct {
    prev: [*]i32,
    next: [*]i32,
    head: i32,
    tail: i32,
};

fn internalLruInit(cache: *internal.cb_cache_t) i32 {
    const cap: usize = cache.capacity;
    const required = @sizeOf(CbLru) + (cap * 2 * @sizeOf(i32));
    if (cache.policy_workspace == null or cache.policy_workspace_bytes < required) {
        return 1;
    }
    const base_bytes: [*]u8 = @ptrCast(@alignCast(cache.policy_workspace.?));
    const l: *CbLru = @ptrCast(@alignCast(base_bytes));
    const arrays: [*]i32 = @ptrCast(@alignCast(base_bytes + @sizeOf(CbLru)));
    l.prev = arrays;
    l.next = arrays + cap;
    l.head = -1;
    l.tail = -1;
    cache.policy_data = l;
    return 0;
}

fn internalLruDeinit(cache: *internal.cb_cache_t) void {
    cache.policy_data = null;
}

fn internalLruUnlink(l: *CbLru, f: i32) void {
    const idx: usize = @intCast(f);
    if (l.prev[idx] != -1) {
        l.next[@intCast(l.prev[idx])] = l.next[idx];
    } else if (l.head == f) {
        l.head = l.next[idx];
    }
    if (l.next[idx] != -1) {
        l.prev[@intCast(l.next[idx])] = l.prev[idx];
    } else if (l.tail == f) {
        l.tail = l.prev[idx];
    }
}

fn internalLruToHead(l: *CbLru, f: i32) void {
    const idx: usize = @intCast(f);
    l.prev[idx] = -1;
    l.next[idx] = l.head;
    if (l.head != -1) {
        l.prev[@intCast(l.head)] = f;
    } else {
        l.tail = f;
    }
    l.head = f;
}

fn internalLruTouch(cache: *internal.cb_cache_t, frame: u32) void {
    const l: *CbLru = @ptrCast(@alignCast(cache.policy_data.?));
    const f: i32 = @intCast(frame);
    if (l.head == f) {
        return;
    }
    internalLruUnlink(l, f);
    internalLruToHead(l, f);
}

fn internalLruInsert(cache: *internal.cb_cache_t, frame: u32) void {
    const l: *CbLru = @ptrCast(@alignCast(cache.policy_data.?));
    internalLruToHead(l, @intCast(frame));
}

fn internalLruVictim(cache: *internal.cb_cache_t, scanned: *u32) u32 {
    const l: *CbLru = @ptrCast(@alignCast(cache.policy_data.?));
    const f = l.tail;
    internalLruUnlink(l, f);
    scanned.* = 1;
    return @intCast(f);
}

const s_cb_policy_lru: internal.cache_policy_t = .{
    .name = "LRU",
    .meta_bytes = 2 * @sizeOf(i32),
    .state_base_bytes = @sizeOf(CbLru),
    .state_frame_bytes = 2 * @sizeOf(i32),
    .init = internalLruInit,
    .deinit = internalLruDeinit,
    .on_access = internalLruTouch,
    .on_insert = internalLruInsert,
    .pick_victim = internalLruVictim,
};

// CLOCK --

fn internalClockInit(cache: *internal.cb_cache_t) i32 {
    const hand: ?*u32 = @ptrCast(@alignCast(cache.policy_workspace));
    cache.policy_data = hand;
    return if (hand == null) 1 else 0;
}

fn internalClockDeinit(cache: *internal.cb_cache_t) void {
    cache.policy_data = null;
}

fn internalClockSet(cache: *internal.cb_cache_t, frame: u32) void {
    cache.frames.?[frame].meta[0] = 1;
}

fn internalClockVictim(cache: *internal.cb_cache_t, scanned: *u32) u32 {
    const hand: *u32 = @ptrCast(@alignCast(cache.policy_data.?));
    var seen: u32 = 0;
    while (true) {
        const f = hand.*;
        hand.* = (hand.* + 1) % cache.capacity;
        seen += 1;
        if (cache.frames.?[f].meta[0] != 0) {
            cache.frames.?[f].meta[0] = 0;
        } else {
            scanned.* = seen;
            return f;
        }
    }
}

const s_cb_policy_clock: internal.cache_policy_t = .{
    .name = "CLOCK",
    .meta_bytes = 1,
    .state_base_bytes = @sizeOf(u32),
    .state_frame_bytes = 0,
    .init = internalClockInit,
    .deinit = internalClockDeinit,
    .on_access = internalClockSet,
    .on_insert = internalClockSet,
    .pick_victim = internalClockVictim,
};

// registry --

pub const g_cb_policies = [_]*const internal.cache_policy_t{
    &s_cb_policy_fifo,
    &s_cb_policy_random,
    &s_cb_policy_lru,
    &s_cb_policy_clock,
    &internal.g_cb_policy_slru,
    &internal.g_cb_policy_srrip,
};

pub const g_cb_policy_count: u32 = g_cb_policies.len;

test "cache_bench policy registry exposes all six policies and FIFO wraps cleanly" {
    const std = @import("std");
    const testing = std.testing;
    try testing.expectEqual(@as(u32, 6), g_cb_policy_count);
    for (g_cb_policies) |pol| {
        try testing.expect(std.mem.span(pol.name).len > 0);
    }
    var hand: u32 = 0;
    var cache: internal.cb_cache_t = std.mem.zeroes(internal.cb_cache_t);
    cache.capacity = 3;
    cache.policy_workspace = &hand;
    try testing.expectEqual(@as(i32, 0), internalFifoInit(&cache));
    var scanned: u32 = 0;
    try testing.expectEqual(@as(u32, 0), internalFifoVictim(&cache, &scanned));
    try testing.expectEqual(@as(u32, 1), internalFifoVictim(&cache, &scanned));
    try testing.expectEqual(@as(u32, 2), internalFifoVictim(&cache, &scanned));
    try testing.expectEqual(@as(u32, 0), internalFifoVictim(&cache, &scanned));
}
