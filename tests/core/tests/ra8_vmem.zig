//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the fw_mem unified page cache (Layer 2).

const std = @import("std");
const fw_core = @import("fw_core");
const fw_mem = @import("fw_mem");

const Pages = fw_mem.vmem.Vmem(fw_mem.Engine);

fn vmemInit(vm: ?*fw_mem.vmem.State, cfg: ?*const fw_mem.vmem.Cfg) fw_core.err.Err {
    const self = vm orelse return fw_core.err.null_ptr;
    const config = cfg orelse return fw_core.err.null_ptr;
    return Pages.init(self, config).code();
}

fn vmemGet(vm: ?*fw_mem.vmem.State, object_id: u32, offset: u64, out_page: ?*?*anyopaque) fw_core.err.Err {
    const self = vm orelse return fw_core.err.null_ptr;
    const dst = out_page orelse return fw_core.err.null_ptr;
    return Pages.get(self, object_id, offset, dst).code();
}

fn vmemPut(vm: ?*fw_mem.vmem.State, page: ?*anyopaque) fw_core.err.Err {
    const self = vm orelse return fw_core.err.null_ptr;
    const frame = page orelse return fw_core.err.null_ptr;
    return Pages.put(self, @ptrCast(frame)).code();
}

fn vmemPrefetch(vm: ?*fw_mem.vmem.State, object_id: u32, offset: u64) fw_core.err.Err {
    const self = vm orelse return fw_core.err.null_ptr;
    return Pages.prefetch(self, object_id, offset).code();
}

fn vmemStats(vm: ?*const fw_mem.vmem.State, out_hits: ?*u32, out_misses: ?*u32, out_evictions: ?*u32) fw_core.err.Err {
    const self = vm orelse return fw_core.err.null_ptr;
    return Pages.stats(self, out_hits, out_misses, out_evictions).code();
}

const t_page_lo: u32 = 100;
const t_page_hi: u32 = 130;
const t_page_reuse: u32 = 5;
const t_obj_probe: u32 = 7;
const t_obj_free: u32 = 9;

const t_pct_over: u8 = 101;
const t_pct_narrow: u8 = 25;
const t_pct_wide: u8 = 50;

const t_frame_bytes: u32 = 64;
const t_frames: u32 = 8;
const t_buckets: u32 = 16;

const t_split_obj: u32 = 5;
const t_split_hot: u32 = 4;
const t_split_passes: u32 = 2;
const t_split_flood0: u32 = 200;
const t_split_flood_n: u32 = 40;

var frames: [t_frames * t_frame_bytes]u8 = @splat(0);
var state_meta: [t_frames]fw_mem.keycache.Cell = @splat(.{});
var state_keys: [t_frames]fw_mem.vmem.Key = @splat(.{});
var state_buckets: [t_buckets]i32 = @splat(0);

fn testLoader(
    ctx: ?*anyopaque,
    object_id: u32,
    offset: u64,
    frame: ?[*]u8,
    frame_bytes: u32,
) callconv(.c) fw_core.err.Err {
    _ = ctx;
    const page: u8 = @truncate(offset / @as(u64, t_frame_bytes));
    @memset(frame.?[0..frame_bytes], 0);
    frame.?[0] = @truncate(object_id);
    frame.?[1] = page;
    return fw_core.err.ok;
}

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn testCfg() fw_mem.vmem.Cfg {
    var cfg: fw_mem.vmem.Cfg = .{};
    cfg.frame_mem = &frames;
    cfg.frame_bytes = t_frame_bytes;
    cfg.frame_count = t_frames;
    cfg.meta = &state_meta;
    cfg.keys = &state_keys;
    cfg.buckets = &state_buckets;
    cfg.bucket_count = t_buckets;
    cfg.loader = testLoader;
    cfg.loader_ctx = null;
    return cfg;
}

fn testGet(vm: *fw_mem.vmem.State, obj: u32, page: u32) !?*anyopaque {
    var p: ?*anyopaque = null;
    const e = vmemGet(vm, obj, @as(u64, page) * @as(u64, t_frame_bytes), &p);
    try std.testing.expectEqual(fw_core.err.ok, e);
    return p;
}

fn splitHotSetSurvival(vm: *fw_mem.vmem.State) !u32 {
    for (0..t_split_passes) |_| {
        for (0..t_split_hot) |h| {
            const p = try testGet(vm, t_split_obj, @intCast(h));
            try std.testing.expectEqual(fw_core.err.ok, vmemPut(vm, p));
        }
    }
    for (0..t_split_flood_n) |i| {
        const pg: u32 = t_split_flood0 + @as(u32, @intCast(i));
        const p = try testGet(vm, t_split_obj, pg);
        try std.testing.expectEqual(fw_core.err.ok, vmemPut(vm, p));
    }
    var miss_before: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(vm, null, &miss_before, null));
    for (0..t_split_hot) |h| {
        const p = try testGet(vm, t_split_obj, @intCast(h));
        try std.testing.expectEqual(fw_core.err.ok, vmemPut(vm, p));
    }
    var miss_after: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(vm, null, &miss_after, null));
    return miss_after - miss_before;
}

// MC/DC:
// (no compound decisions under test -- a first get loads + pins, the loaded
// frame carries the page stamp, and a second get of the same key hits and
// yields the same frame pointer)
test "vmem miss/hit + content" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var vm: fw_mem.vmem.State = .{};
    var cfg = testCfg();
    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &cfg));

    const p = try testGet(&vm, 1, t_page_reuse);
    const bytes: [*]const u8 = @ptrCast(p.?);
    try std.testing.expectEqual(@as(u8, 1), bytes[0]);
    try std.testing.expectEqual(@as(u8, @truncate(t_page_reuse)), bytes[1]);
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, p));

    // Second get of the same page must be a hit -> same pointer.
    const q = try testGet(&vm, 1, t_page_reuse);
    try std.testing.expectEqual(p, q);
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, q));

    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(&vm, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);
}

// MC/DC:
// (no compound decisions under test -- the SLRU protected segment retains a
// re-referenced hot set across a probationary scan flood)
test "vmem SLRU scan resistance" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var vm: fw_mem.vmem.State = .{};
    var cfg = testCfg();
    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &cfg));

    // Promote a 2-page hot set into the protected segment (access each twice).
    for (0..2) |_| {
        try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, try testGet(&vm, 1, 0)));
        try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, try testGet(&vm, 1, 1)));
    }
    // Linear page-turn flood: 30 distinct probationary pages through 8 frames.
    for (t_page_lo..t_page_hi) |pg| {
        try std.testing.expectEqual(
            fw_core.err.ok,
            vmemPut(&vm, try testGet(&vm, 1, @intCast(pg))),
        );
    }
    // The hot set must have SURVIVED the flood (protected segment).
    var miss_before: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(&vm, null, &miss_before, null));
    const h0 = try testGet(&vm, 1, 0);
    const h1 = try testGet(&vm, 1, 1);
    const h0_bytes: [*]const u8 = @ptrCast(h0.?);
    const h1_bytes: [*]const u8 = @ptrCast(h1.?);
    try std.testing.expectEqual(@as(u8, 0), h0_bytes[1]);
    try std.testing.expectEqual(@as(u8, 1), h1_bytes[1]);

    var miss_after: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(&vm, null, &miss_after, null));
    try std.testing.expectEqual(miss_before, miss_after); // both were hits -> no new misses
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, h0));
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, h1));
}

// MC/DC:
// (no compound decisions under test -- a fully-pinned cache cannot evict for a
// new miss; releasing one pin makes the miss succeed)
test "vmem pin protection" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var vm: fw_mem.vmem.State = .{};
    var cfg = testCfg();
    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &cfg));

    // Pin every frame (get and do NOT put).
    var pins: [t_frames]?*anyopaque = @splat(null);
    for (0..t_frames) |i| {
        pins[i] = try testGet(&vm, 2, @intCast(i));
    }
    // A new distinct page cannot evict -> no_mem.
    var extra: ?*anyopaque = null;
    try std.testing.expectEqual(
        fw_core.err.no_mem,
        vmemGet(&vm, 2, @as(u64, t_frames) * @as(u64, t_frame_bytes), &extra),
    );
    // Release one pin; now the miss succeeds.
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, pins[0]));
    try std.testing.expectEqual(
        fw_core.err.ok,
        vmemGet(&vm, 2, @as(u64, t_frames) * @as(u64, t_frame_bytes), &extra),
    );
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, extra));
    for (1..t_frames) |i| {
        try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, pins[i]));
    }
}

// MC/DC:
// (no compound decisions under test -- each guard is an independent
// single-condition check)
test "vmem validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var vm: fw_mem.vmem.State = .{};
    var cfg = testCfg();
    var p: ?*anyopaque = null;
    try std.testing.expectEqual(fw_core.err.null_ptr, vmemInit(null, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, vmemInit(&vm, null));
    var bad = testCfg();
    bad.frame_count = 0;
    try std.testing.expectEqual(fw_core.err.invalid_size, vmemInit(&vm, &bad));

    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &cfg));
    try std.testing.expectEqual(fw_core.err.null_ptr, vmemGet(null, 0, 0, &p));
    try std.testing.expectEqual(fw_core.err.null_ptr, vmemGet(&vm, 0, 0, null));
    try std.testing.expectEqual(fw_core.err.null_ptr, vmemPut(&vm, null));
    // put of a non-frame pointer and of an unpinned frame
    try std.testing.expectEqual(fw_core.err.invalid_arg, vmemPut(&vm, &frames[1]));
    const fr = try testGet(&vm, t_obj_free, t_obj_free);
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, fr));
    try std.testing.expectEqual(fw_core.err.invalid_arg, vmemPut(&vm, fr));
}

// MC/DC:
// (no compound decisions under test -- prefetch is a straight-line get+put; the
// warmed page is proven resident by a subsequent get counting as a hit, and the
// null-vm guard is a single-condition check)
test "vmem prefetch warms cache" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var vm: fw_mem.vmem.State = .{};
    var cfg = testCfg();
    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &cfg));

    const off: u64 = 2 * @as(u64, t_frame_bytes);
    try std.testing.expectEqual(fw_core.err.ok, vmemPrefetch(&vm, 7, off));
    var hits: u32 = 0;
    var miss: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(&vm, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 0), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);

    const p = try testGet(&vm, t_obj_probe, 2);
    const bytes: [*]const u8 = @ptrCast(p.?);
    try std.testing.expectEqual(@as(u8, 7), bytes[0]);
    try std.testing.expectEqual(@as(u8, 2), bytes[1]);
    try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, p));
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(&vm, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 1), hits);
    try std.testing.expectEqual(@as(u32, 1), miss);

    // Re-prefetching a resident page is a hit and leaves it unpinned.
    try std.testing.expectEqual(fw_core.err.ok, vmemPrefetch(&vm, 7, off));
    try std.testing.expectEqual(fw_core.err.ok, vmemStats(&vm, &hits, &miss, null));
    try std.testing.expectEqual(@as(u32, 2), hits);

    // Null guard.
    try std.testing.expectEqual(fw_core.err.null_ptr, vmemPrefetch(null, 0, 0));
}

// MC/DC:
// Decision under test: `internal_validate_cfg_policy`'s `protected_pct > 100`
// guard (1 condition) plus `internal_protected_cap`'s `protected_pct == 0`
// default selector (1 condition, single-condition decisions -- no compound `&&`/`||`).
test "vmem protected/probationary split knob" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var vm: fw_mem.vmem.State = .{};

    // Reject an out-of-range split (guard: protected_pct > 100).
    var bad = testCfg();
    bad.protected_pct = t_pct_over;
    try std.testing.expectEqual(fw_core.err.invalid_arg, vmemInit(&vm, &bad));

    // A 50% split over 8 frames sizes a 4-frame protected segment: it holds the
    // whole 4-page hot set, so every hot page survives the flood.
    var wide = testCfg();
    wide.protected_pct = t_pct_wide;
    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &wide));
    try std.testing.expectEqual(@as(u32, 4), vm.protected_cap);
    const wide_reread = try splitHotSetSurvival(&vm);
    try std.testing.expectEqual(@as(u32, 0), wide_reread);

    // A 25% split sizes only a 2-frame protected segment: two hot pages are
    // demoted to probation during warmup and then thrashed out by the flood.
    var narrow = testCfg();
    narrow.protected_pct = t_pct_narrow;
    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &narrow));
    try std.testing.expectEqual(@as(u32, 2), vm.protected_cap);
    const narrow_reread = try splitHotSetSurvival(&vm);
    try std.testing.expect(narrow_reread > wide_reread);
}
