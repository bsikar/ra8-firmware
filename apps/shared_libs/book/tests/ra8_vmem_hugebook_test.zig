//! Huge-book invariant gate, ported from
//! `apps/shared_libs/book/tests/src/test_ra8_vmem_hugebook.c`.

const std = @import("std");
const c = @import("c");

const h_frame_bytes: u32 = 4096;
const h_frames: u32 = 32;
const h_buckets: u32 = 128;
const h_hot: u32 = 8;
const h_hot_passes: u32 = 3;
const h_scan: u32 = 6000;
const h_stride: u32 = 331;
const h_obj_pages: u32 = 2000000;
const h_tail_bytes: u32 = 100;
const h_far_page: u32 = 1500000;
const h_sample_each: u32 = 512;
const h_min_oversub: u32 = 100;

const h_fold_shift: u6 = 29;
const h_knuth_mul: u64 = 2654435761;
const h_sel_shift: u6 = 24;

const CacheStore = struct {
    frames: [h_frames * h_frame_bytes]u8 = @splat(0),
    meta: [h_frames]c.ra8_vmem_frame_t = @splat(.{}),
    keys: [h_frames]c.ra8_vmem_key_t = @splat(.{}),
    buckets: [h_buckets]i32 = @splat(0),
};

var s_cache: CacheStore = .{};

fn tObjSize() u64 {
    return (@as(u64, h_obj_pages) * @as(u64, h_frame_bytes)) + @as(u64, h_tail_bytes);
}

fn tHugeByte(abs: u64) u8 {
    const folded = abs ^ (abs >> h_fold_shift);
    return @truncate((folded *% h_knuth_mul) >> h_sel_shift);
}

fn tRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    for (0..len) |j| {
        buf[j] = tHugeByte(offset + @as(u64, j));
    }
    return c.k_ra8_ok;
}

fn tRefFill(aligned_off: u64, out: *[h_frame_bytes]u8) void {
    const size = tObjSize();
    for (0..h_frame_bytes) |k| {
        const abs = aligned_off + @as(u64, k);
        out[k] = if (abs < size) tHugeByte(abs) else 0;
    }
}

fn tCountValid() u32 {
    var live: u32 = 0;
    for (s_cache.meta) |m| {
        if (m.valid != 0) {
            live += 1;
        }
    }
    return live;
}

fn tTouch(vm: *c.ra8_vmem_t, obj: u32, page: u32) !void {
    const off = @as(u64, page) * @as(u64, h_frame_bytes);
    var p: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_get(vm, obj, off, &p));
    var ref: [h_frame_bytes]u8 = @splat(0);
    tRefFill(off, &ref);
    const got: [*]const u8 = @ptrCast(p.?);
    try std.testing.expectEqualSlices(u8, &ref, got[0..h_frame_bytes]);
    try std.testing.expect(tCountValid() <= h_frames);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_put(vm, p));
}

fn tSetup(vs: *c.ra8_vsource_t, objs: *[1]c.ra8_vsource_obj_t, vm: *c.ra8_vmem_t) !u32 {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(vs, objs, 1));
    var obj: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(vs, tRead, null, 0, tObjSize(), &obj),
    );
    const cfg: c.ra8_vmem_cfg_t = .{
        .frame_mem = &s_cache.frames[0],
        .frame_bytes = h_frame_bytes,
        .frame_count = h_frames,
        .meta = &s_cache.meta[0],
        .keys = &s_cache.keys[0],
        .buckets = &s_cache.buckets[0],
        .bucket_count = h_buckets,
        .loader = c.ra8_vsource_loader,
        .loader_ctx = vs,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_init(vm, &cfg));
    return obj;
}

fn tCrosscheck(vm: *c.ra8_vmem_t, vs: *c.ra8_vsource_t, obj: u32, page: u32) !void {
    const off = @as(u64, page) * @as(u64, h_frame_bytes);
    var uncached: [h_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_loader(vs, obj, off, &uncached[0], h_frame_bytes),
    );
    var ref: [h_frame_bytes]u8 = @splat(0);
    tRefFill(off, &ref);
    try std.testing.expectEqualSlices(u8, &ref, &uncached);
    var p: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_get(vm, obj, off, &p));
    const got: [*]const u8 = @ptrCast(p.?);
    try std.testing.expectEqualSlices(u8, &uncached, got[0..h_frame_bytes]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_put(vm, p));
}

fn tWarmHot(vm: *c.ra8_vmem_t, obj: u32) !void {
    for (0..h_hot_passes) |_| {
        for (0..h_hot) |h| {
            try tTouch(vm, obj, @intCast(h));
        }
    }
}

fn tScanFlood(vm: *c.ra8_vmem_t, obj: u32) !void {
    for (0..h_scan) |i| {
        const page = h_hot + (@as(u32, @intCast(i)) * h_stride);
        try tTouch(vm, obj, page);
        if ((i % h_sample_each) == 0) {
            try std.testing.expect(tCountValid() <= h_frames);
        }
    }
}

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

test "vmem huge-book bounded residency + correctness" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var vs: c.ra8_vsource_t = .{};
    var objs: [1]c.ra8_vsource_obj_t = @splat(.{});
    var vm: c.ra8_vmem_t = .{};
    const obj = try tSetup(&vs, &objs, &vm);

    try std.testing.expect((@as(u64, h_far_page) * @as(u64, h_frame_bytes)) > @as(u64, std.math.maxInt(u32)));
    try tCrosscheck(&vm, &vs, obj, h_far_page);
    try tCrosscheck(&vm, &vs, obj, h_obj_pages);

    try tWarmHot(&vm, obj);
    try tScanFlood(&vm, obj);

    var miss_before: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, null, &miss_before, null));
    for (0..h_hot) |h| {
        try tTouch(&vm, obj, @intCast(h));
    }
    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vmem_stats(&vm, &hits, &miss, &evic));
    try std.testing.expectEqual(miss_before, miss);

    try std.testing.expectEqual(h_frames, tCountValid());
    try std.testing.expectEqual(miss - h_frames, evic);
    const distinct: u32 = 2 + h_hot + h_scan;
    try std.testing.expectEqual(distinct, miss);
    try std.testing.expect(distinct > (h_frames * h_min_oversub));
}
