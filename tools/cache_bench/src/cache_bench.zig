//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Eviction-policy benchmark: exact-accounting replay engine.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");

comptime {
    _ = @import("cache_bench_host.zig");
    _ = @import("cache_bench_io.zig");
    _ = @import("policies.zig");
    _ = @import("policy_scanresist.zig");
    _ = @import("sweep_block.zig");
    _ = @import("sweep_block_backends.zig");
    _ = @import("sweep_block_payload.zig");
    _ = @import("sweep_block_report.zig");
    _ = @import("trace.zig");
}

const k_hash_mix_mul: u64 = 0xFF51AFD7ED558CCD;
const k_hash_shift: u6 = 33;
const k_index_bucket_factor: u32 = 4;

const CbIndex = struct {
    bucket: [*]i32 = undefined,
    next: [*]i32 = undefined,
    mask: u32 = 0,
};

fn internalPow2Ceil(v: u32) u32 {
    var p: u32 = 1;
    while (p < v) {
        p <<= 1;
    }
    return p;
}

fn internalHash(k: internal.cb_key_t) u32 {
    var h: u64 = (@as(u64, k.object_id) << 32) | @as(u64, k.page);
    h ^= h >> k_hash_shift;
    h *%= k_hash_mix_mul;
    h ^= h >> k_hash_shift;
    return @truncate(h);
}

fn internalKeyEq(a: internal.cb_key_t, b: internal.cb_key_t) bool {
    return a.object_id == b.object_id and a.page == b.page;
}

fn internalIndexFind(idx: *const CbIndex, frames: [*]const internal.cb_frame_t, key: internal.cb_key_t) i32 {
    const b = internalHash(key) & idx.mask;
    var j = idx.bucket[b];
    while (j != -1) : (j = idx.next[@intCast(j)]) {
        if (internalKeyEq(frames[@intCast(j)].key, key)) {
            return j;
        }
    }
    return -1;
}

fn internalIndexRemove(idx: *CbIndex, frames: [*]const internal.cb_frame_t, frame: u32) void {
    const ob = internalHash(frames[frame].key) & idx.mask;
    var prev: i32 = -1;
    var j = idx.bucket[ob];
    while (j != -1) {
        if (j == @as(i32, @intCast(frame))) {
            if (prev == -1) {
                idx.bucket[ob] = idx.next[@intCast(j)];
            } else {
                idx.next[@intCast(prev)] = idx.next[@intCast(j)];
            }
            break;
        }
        prev = j;
        j = idx.next[@intCast(j)];
    }
}

fn internalIndexPush(idx: *CbIndex, frame: u32, key: internal.cb_key_t) void {
    const b = internalHash(key) & idx.mask;
    idx.next[frame] = idx.bucket[b];
    idx.bucket[b] = @intCast(frame);
}

fn internalReplayTakeFrame(
    pol: *const internal.cache_policy_t,
    cache: *internal.cb_cache_t,
    idx: *CbIndex,
    filled: *u32,
    out: *internal.cb_result_t,
) u32 {
    if (filled.* < cache.capacity) {
        const frame = filled.*;
        filled.* += 1;
        return frame;
    }
    var scanned: u32 = 0;
    const frame = pol.pick_victim.?(cache, &scanned);
    out.evictions += 1;
    out.total_scan += scanned;
    if (scanned > out.worst_scan) {
        out.worst_scan = scanned;
    }
    internalIndexRemove(idx, cache.frames, frame);
    return frame;
}

fn internalAlignSize(value: usize) usize {
    const alignment: usize = @alignOf(c.max_align_t);
    if (value > (std.math.maxInt(usize) - (alignment - 1))) {
        return 0;
    }
    return (value + alignment - 1) & ~(alignment - 1);
}

fn internalWorkspaceRequire(
    workspace: *internal.cb_workspace_t,
    used: *usize,
    bytes: usize,
) ?[*]u8 {
    const aligned = internalAlignSize(bytes);
    if (aligned == 0 and bytes != 0) {
        return null;
    }
    if (used.* > workspace.capacity or aligned > (workspace.capacity - used.*)) {
        return null;
    }
    const region = workspace.data + used.*;
    used.* += aligned;
    return region;
}

fn internalReplayWorkspaceBytes(pol: ?*const internal.cache_policy_t, capacity: u32) usize {
    if (pol == null or capacity == 0) {
        return 0;
    }
    const p = pol.?;
    const cap_sz: usize = capacity;
    if (cap_sz > (std.math.maxInt(u32) / k_index_bucket_factor)) {
        return 0;
    }
    const hsize: usize = internalPow2Ceil(capacity * k_index_bucket_factor);
    if (cap_sz > (std.math.maxInt(usize) / @sizeOf(internal.cb_frame_t))) {
        return 0;
    }
    const frames_bytes = internalAlignSize(cap_sz * @sizeOf(internal.cb_frame_t));
    if (hsize > (std.math.maxInt(usize) / @sizeOf(i32))) {
        return 0;
    }
    const bucket_bytes = internalAlignSize(hsize * @sizeOf(i32));
    if (cap_sz > (std.math.maxInt(usize) / @sizeOf(i32))) {
        return 0;
    }
    const next_bytes = internalAlignSize(cap_sz * @sizeOf(i32));
    if (p.state_frame_bytes != 0 and cap_sz > (std.math.maxInt(usize) / p.state_frame_bytes)) {
        return 0;
    }
    const state_var = cap_sz * p.state_frame_bytes;
    if (p.state_base_bytes > (std.math.maxInt(usize) - state_var)) {
        return 0;
    }
    const policy_bytes = internalAlignSize(p.state_base_bytes + state_var);
    if (frames_bytes == 0 or bucket_bytes == 0 or next_bytes == 0 or
        (policy_bytes == 0 and (p.state_base_bytes + state_var) != 0))
    {
        return 0;
    }
    var total = frames_bytes;
    if (bucket_bytes > (std.math.maxInt(usize) - total)) return 0;
    total += bucket_bytes;
    if (next_bytes > (std.math.maxInt(usize) - total)) return 0;
    total += next_bytes;
    if (policy_bytes > (std.math.maxInt(usize) - total)) return 0;
    total += policy_bytes;
    return total;
}

export fn cb_replay_workspace_required(
    pol: [*c]const internal.cache_policy_t,
    capacity: u32,
) callconv(.c) usize {
    return internalReplayWorkspaceBytes(if (pol != null) @ptrCast(pol) else null, capacity);
}

fn internalReplayOpen(
    idx: *CbIndex,
    frames: *?[*]internal.cb_frame_t,
    policy_data: *?*anyopaque,
    pol: *const internal.cache_policy_t,
    capacity: u32,
    workspace: *internal.cb_workspace_t,
) bool {
    const required = internalReplayWorkspaceBytes(pol, capacity);
    workspace.required = required;
    if (required == 0 or workspace.data == null or workspace.capacity < required) {
        return false;
    }
    const alignment = @alignOf(c.max_align_t);
    if (@intFromPtr(workspace.data) % alignment != 0) {
        return false;
    }
    const hsize = internalPow2Ceil(capacity * k_index_bucket_factor);
    var used: usize = 0;
    const frames_mem = internalWorkspaceRequire(workspace, &used, @as(usize, capacity) * @sizeOf(internal.cb_frame_t)) orelse return false;
    const bucket_mem = internalWorkspaceRequire(workspace, &used, @as(usize, hsize) * @sizeOf(i32)) orelse return false;
    const next_mem = internalWorkspaceRequire(workspace, &used, @as(usize, capacity) * @sizeOf(i32)) orelse return false;
    const pol_bytes = pol.state_base_bytes + (@as(usize, capacity) * pol.state_frame_bytes);
    const pol_mem = internalWorkspaceRequire(workspace, &used, pol_bytes) orelse return false;

    const frame_ptr: [*]internal.cb_frame_t = @ptrCast(@alignCast(frames_mem));
    frames.* = frame_ptr;
    idx.bucket = @ptrCast(@alignCast(bucket_mem));
    idx.next = @ptrCast(@alignCast(next_mem));
    idx.mask = hsize - 1;
    policy_data.* = @ptrCast(pol_mem);

    @memset(frames_mem[0 .. @as(usize, capacity) * @sizeOf(internal.cb_frame_t)], 0);
    @memset(pol_mem[0..pol_bytes], 0);
    @memset(idx.bucket[0..hsize], -1);
    if (used > workspace.high_water) {
        workspace.high_water = used;
    }
    return true;
}

fn internalReplayClose(idx: *CbIndex) void {
    idx.* = .{};
}

fn internalReplayStream(
    pol: *const internal.cache_policy_t,
    trace: *const internal.cb_trace_t,
    cache: *internal.cb_cache_t,
    idx: *CbIndex,
    out: *internal.cb_result_t,
) c_int {
    var cursor: internal.cb_trace_cursor_t = std.mem.zeroes(internal.cb_trace_cursor_t);
    if (internal.cb_trace_cursor_open(trace, &cursor) != internal.k_cb_io_ok) {
        return 1;
    }
    var filled: u32 = 0;
    var done = false;
    while (!done) {
        var key: internal.cb_key_t = std.mem.zeroes(internal.cb_key_t);
        if (internal.cb_trace_cursor_next(&cursor, &key, &done) != internal.k_cb_io_ok) {
            return 1;
        }
        if (done) {
            break;
        }
        const found = internalIndexFind(idx, cache.frames, key);
        out.accesses += 1;
        if (found != -1) {
            out.hits += 1;
            if (pol.on_access) |on_acc| {
                on_acc(cache, @intCast(found));
            }
            continue;
        }
        const frame = internalReplayTakeFrame(pol, cache, idx, &filled, out);
        cache.frames[frame].key = key;
        cache.frames[frame].live = true;
        internalIndexPush(idx, frame, key);
        if (pol.on_insert) |on_ins| {
            on_ins(cache, frame);
        }
    }
    return if (internal.cb_trace_cursor_finish(&cursor) == internal.k_cb_io_ok) 0 else 1;
}

export fn cb_replay(
    pol: [*c]const internal.cache_policy_t,
    trace: [*c]const internal.cb_trace_t,
    capacity: u32,
    workspace: [*c]internal.cb_workspace_t,
    out: [*c]internal.cb_result_t,
) callconv(.c) c_int {
    if (out != null) {
        out.* = std.mem.zeroes(internal.cb_result_t);
    }
    if (pol == null or trace == null or capacity == 0 or workspace == null or out == null) {
        return 1;
    }
    const pol_ptr: *const internal.cache_policy_t = @ptrCast(pol);
    const trace_ptr: *const internal.cb_trace_t = @ptrCast(trace);
    const ws_ptr: *internal.cb_workspace_t = @ptrCast(workspace);
    const out_ptr: *internal.cb_result_t = @ptrCast(out);

    var frames: ?[*]internal.cb_frame_t = null;
    var idx: CbIndex = .{};
    var policy_data: ?*anyopaque = null;
    const ready = internalReplayOpen(&idx, &frames, &policy_data, pol_ptr, capacity, ws_ptr);
    var cache: internal.cb_cache_t = .{
        .frames = if (frames) |f| f else null,
        .capacity = capacity,
        .policy_data = null,
        .policy_workspace = policy_data,
        .policy_workspace_bytes = pol_ptr.state_base_bytes + (@as(usize, capacity) * pol_ptr.state_frame_bytes),
    };
    if (!ready or (pol_ptr.init != null and pol_ptr.init.?(&cache) != 0)) {
        internalReplayClose(&idx);
        return 1;
    }
    const result = internalReplayStream(pol_ptr, trace_ptr, &cache, &idx, out_ptr);
    if (pol_ptr.deinit) |deinit_fn| {
        deinit_fn(&cache);
    }
    internalReplayClose(&idx);
    return result;
}
