//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Scan-resistant eviction policies: Segmented-LRU and SRRIP.

const std = @import("std");
const internal = @import("internal_types.zig");

const k_slru_probation: u8 = 0;
const k_slru_protected: u8 = 1;
const k_slru_protected_pct: u32 = 75;
const k_slru_pct_full_scale: u32 = 100;
const k_slru_meta_bytes: usize = 9;

const Slru = extern struct {
    prev: [*]i32,
    next: [*]i32,
    pb_head: i32,
    pb_tail: i32,
    pt_head: i32,
    pt_tail: i32,
    pt_count: u32,
    pt_cap: u32,
};

fn internalSlruUnlink(l: *Slru, f: i32, head: *i32, tail: *i32) void {
    const idx: usize = @intCast(f);
    if (l.prev[idx] != -1) {
        l.next[@intCast(l.prev[idx])] = l.next[idx];
    } else if (head.* == f) {
        head.* = l.next[idx];
    }
    if (l.next[idx] != -1) {
        l.prev[@intCast(l.next[idx])] = l.prev[idx];
    } else if (tail.* == f) {
        tail.* = l.prev[idx];
    }
}

fn internalSlruPushHead(l: *Slru, f: i32, head: *i32, tail: *i32) void {
    const idx: usize = @intCast(f);
    l.prev[idx] = -1;
    l.next[idx] = head.*;
    if (head.* != -1) {
        l.prev[@intCast(head.*)] = f;
    } else {
        tail.* = f;
    }
    head.* = f;
}

fn internalSlruInit(cache: *internal.cb_cache_t) i32 {
    const cap: usize = cache.capacity;
    const array_bytes = std.math.mul(usize, cap, 2 * @sizeOf(i32)) catch return 1;
    const required = std.math.add(usize, @sizeOf(Slru), array_bytes) catch return 1;
    const ws = cache.policy_workspace orelse return 1;
    if (cache.policy_workspace_bytes < required) {
        return 1;
    }
    const base_bytes: [*]u8 = @ptrCast(@alignCast(ws));
    const l: *Slru = @ptrCast(@alignCast(base_bytes));
    const arrays: [*]i32 = @ptrCast(@alignCast(base_bytes + @sizeOf(Slru)));
    l.prev = arrays;
    l.next = arrays + cap;
    l.pb_head = -1;
    l.pb_tail = -1;
    l.pt_head = -1;
    l.pt_tail = -1;
    l.pt_count = 0;
    l.pt_cap = @intCast((@as(u64, cache.capacity) * k_slru_protected_pct) / k_slru_pct_full_scale);
    cache.policy_data = l;
    return 0;
}

fn internalSlruDeinit(cache: *internal.cb_cache_t) void {
    cache.policy_data = null;
}

fn internalSlruInsert(cache: *internal.cb_cache_t, frame: u32) void {
    const l: *Slru = @ptrCast(@alignCast(cache.policy_data orelse return));
    const frames = cache.frames orelse return;
    if (frame >= cache.capacity) return;
    frames[frame].meta[0] = k_slru_probation;
    internalSlruPushHead(l, @intCast(frame), &l.pb_head, &l.pb_tail);
}

fn internalSlruAccess(cache: *internal.cb_cache_t, frame: u32) void {
    const l: *Slru = @ptrCast(@alignCast(cache.policy_data orelse return));
    const frames = cache.frames orelse return;
    if (frame >= cache.capacity) return;
    const f: i32 = @intCast(frame);
    if (frames[frame].meta[0] == k_slru_protected) {
        internalSlruUnlink(l, f, &l.pt_head, &l.pt_tail);
        internalSlruPushHead(l, f, &l.pt_head, &l.pt_tail);
        return;
    }
    internalSlruUnlink(l, f, &l.pb_head, &l.pb_tail);
    if (l.pt_cap > 0 and l.pt_count == l.pt_cap and l.pt_tail >= 0) {
        const d = l.pt_tail;
        internalSlruUnlink(l, d, &l.pt_head, &l.pt_tail);
        frames[@intCast(d)].meta[0] = k_slru_probation;
        internalSlruPushHead(l, d, &l.pb_head, &l.pb_tail);
        l.pt_count -= 1;
    }
    frames[frame].meta[0] = k_slru_protected;
    internalSlruPushHead(l, f, &l.pt_head, &l.pt_tail);
    l.pt_count += 1;
}

fn internalSlruVictim(cache: *internal.cb_cache_t, scanned: *u32) u32 {
    const l: *Slru = @ptrCast(@alignCast(cache.policy_data orelse {
        scanned.* = 0;
        return 0;
    }));
    scanned.* = 1;
    if (l.pb_tail >= 0) {
        const f = l.pb_tail;
        internalSlruUnlink(l, f, &l.pb_head, &l.pb_tail);
        return @intCast(f);
    }
    const f = l.pt_tail;
    if (f < 0) return 0;
    internalSlruUnlink(l, f, &l.pt_head, &l.pt_tail);
    if (l.pt_count > 0) l.pt_count -= 1;
    return @intCast(f);
}

pub const g_cb_policy_slru: internal.cache_policy_t = .{
    .name = "SLRU",
    .meta_bytes = k_slru_meta_bytes,
    .state_base_bytes = @sizeOf(Slru),
    .state_frame_bytes = 2 * @sizeOf(i32),
    .init = internalSlruInit,
    .deinit = internalSlruDeinit,
    .on_access = internalSlruAccess,
    .on_insert = internalSlruInsert,
    .pick_victim = internalSlruVictim,
};

const k_rrip_near: u8 = 0;
const k_rrip_long: u8 = 2;
const k_rrip_max: u8 = 3;

fn internalSrripInit(cache: *internal.cb_cache_t) i32 {
    const hand: ?*u32 = @ptrCast(@alignCast(cache.policy_workspace));
    cache.policy_data = hand;
    return if (hand == null) 1 else 0;
}

fn internalSrripDeinit(cache: *internal.cb_cache_t) void {
    cache.policy_data = null;
}

fn internalSrripInsert(cache: *internal.cb_cache_t, frame: u32) void {
    const frames = cache.frames orelse return;
    if (frame >= cache.capacity) return;
    frames[frame].meta[0] = k_rrip_long;
}

fn internalSrripAccess(cache: *internal.cb_cache_t, frame: u32) void {
    const frames = cache.frames orelse return;
    if (frame >= cache.capacity) return;
    frames[frame].meta[0] = k_rrip_near;
}

fn internalSrripVictim(cache: *internal.cb_cache_t, scanned: *u32) u32 {
    const hand: *u32 = @ptrCast(@alignCast(cache.policy_data orelse {
        scanned.* = 0;
        return 0;
    }));
    const frames = cache.frames orelse {
        scanned.* = 0;
        return 0;
    };
    if (cache.capacity == 0) {
        scanned.* = 0;
        return 0;
    }
    var seen: u32 = 0;
    while (true) {
        const f = hand.* % cache.capacity;
        hand.* = (f + 1) % cache.capacity;
        seen += 1;
        if (frames[f].meta[0] == k_rrip_max) {
            scanned.* = seen;
            return f;
        }
        if (frames[f].meta[0] < k_rrip_max) {
            frames[f].meta[0] += 1;
        }
    }
}

pub const g_cb_policy_srrip: internal.cache_policy_t = .{
    .name = "SRRIP",
    .meta_bytes = 1,
    .state_base_bytes = @sizeOf(u32),
    .state_frame_bytes = 0,
    .init = internalSrripInit,
    .deinit = internalSrripDeinit,
    .on_access = internalSrripAccess,
    .on_insert = internalSrripInsert,
    .pick_victim = internalSrripVictim,
};
