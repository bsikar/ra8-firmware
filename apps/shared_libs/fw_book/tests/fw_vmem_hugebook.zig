//! Huge-book invariant gate, ported from
//! `apps/shared_libs/fw_book/tests/src/test_ra8_vmem_hugebook.c`.

const std = @import("std");
const fw_core = @import("fw_core");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_invalid_arg = fw_core.err.k_ra8_err_invalid_arg;
const k_ra8_err_invalid_state = fw_core.err.k_ra8_err_invalid_state;
const k_ra8_err_invalid_size = fw_core.err.k_ra8_err_invalid_size;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;
const k_ra8_err_range_check_failed = fw_core.err.k_ra8_err_range_check_failed;
const k_ra8_err_null_ptr = fw_core.err.k_ra8_err_null_ptr;
const k_ra8_err_hw_timeout = fw_core.err.k_ra8_err_hw_timeout;
const k_ra8_err_validation_failed = fw_core.err.k_ra8_err_validation_failed;
const fw_mem = @import("fw_mem");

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
    meta: [h_frames]fw_mem.keycache.Cell = @splat(.{}),
    keys: [h_frames]fw_mem.vmem.Key = @splat(.{}),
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

fn tRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) ra8_err_t {
    _ = ctx;
    for (0..len) |j| {
        buf[j] = tHugeByte(offset + @as(u64, j));
    }
    return k_ra8_ok;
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

fn tTouch(vm: *fw_mem.vmem.State, obj: u32, page: u32) !void {
    const off = @as(u64, page) * @as(u64, h_frame_bytes);
    var p: ?*anyopaque = null;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.get(vm, obj, off, &p).code());
    var ref: [h_frame_bytes]u8 = @splat(0);
    tRefFill(off, &ref);
    const got: [*]const u8 = @ptrCast(p.?);
    try std.testing.expectEqualSlices(u8, &ref, got[0..h_frame_bytes]);
    try std.testing.expect(tCountValid() <= h_frames);
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.put(vm, @ptrCast(p.?)).code());
}

fn tSetup(vs: *fw_mem.vsource.Registry, objs: *[1]fw_mem.vsource.Obj, vm: *fw_mem.vmem.State) !u32 {
    try std.testing.expectEqual(k_ra8_ok, fw_mem.vsource.init(vs, objs).code());
    var obj: u32 = 0;
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_mem.vsource.addPaged(vs, tRead, null, 0, tObjSize(), &obj).code(),
    );
    const cfg: fw_mem.vmem.Cfg = .{
        .frame_mem = @ptrCast(&s_cache.frames),
        .frame_bytes = h_frame_bytes,
        .frame_count = h_frames,
        .meta = &s_cache.meta,
        .keys = &s_cache.keys,
        .buckets = &s_cache.buckets,
        .bucket_count = h_buckets,
        .loader = fw_mem.vsourceLoader,
        .loader_ctx = vs,
    };
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.init(vm, &cfg).code());
    return obj;
}

fn tCrosscheck(vm: *fw_mem.vmem.State, vs: *fw_mem.vsource.Registry, obj: u32, page: u32) !void {
    const off = @as(u64, page) * @as(u64, h_frame_bytes);
    var uncached: [h_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        k_ra8_ok,
        fw_mem.vsourceLoader(vs, obj, off, &uncached, h_frame_bytes),
    );
    var ref: [h_frame_bytes]u8 = @splat(0);
    tRefFill(off, &ref);
    try std.testing.expectEqualSlices(u8, &ref, &uncached);
    var p: ?*anyopaque = null;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.get(vm, obj, off, &p).code());
    const got: [*]const u8 = @ptrCast(p.?);
    try std.testing.expectEqualSlices(u8, &uncached, got[0..h_frame_bytes]);
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.put(vm, @ptrCast(p.?)).code());
}

fn tWarmHot(vm: *fw_mem.vmem.State, obj: u32) !void {
    for (0..h_hot_passes) |_| {
        for (0..h_hot) |h| {
            try tTouch(vm, obj, @intCast(h));
        }
    }
}

fn tScanFlood(vm: *fw_mem.vmem.State, obj: u32) !void {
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
    fw_core.log.setByteSink(@ptrCast(&hostLogSink), null);
    defer fw_core.log.setByteSink(null, null);

    var vs: fw_mem.vsource.Registry = .{};
    var objs: [1]fw_mem.vsource.Obj = @splat(.{});
    var vm: fw_mem.vmem.State = .{};
    const obj = try tSetup(&vs, &objs, &vm);

    try std.testing.expect((@as(u64, h_far_page) * @as(u64, h_frame_bytes)) > @as(u64, std.math.maxInt(u32)));
    try tCrosscheck(&vm, &vs, obj, h_far_page);
    try tCrosscheck(&vm, &vs, obj, h_obj_pages);

    try tWarmHot(&vm, obj);
    try tScanFlood(&vm, obj);

    var miss_before: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, null, &miss_before, null).code());
    for (0..h_hot) |h| {
        try tTouch(&vm, obj, @intCast(h));
    }
    var hits: u32 = 0;
    var miss: u32 = 0;
    var evic: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_mem.Pages.stats(&vm, &hits, &miss, &evic).code());
    try std.testing.expectEqual(miss_before, miss);

    try std.testing.expectEqual(h_frames, tCountValid());
    try std.testing.expectEqual(miss - h_frames, evic);
    const distinct: u32 = 2 + h_hot + h_scan;
    try std.testing.expectEqual(distinct, miss);
    try std.testing.expect(distinct > (h_frames * h_min_oversub));
}
