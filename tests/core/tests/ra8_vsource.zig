//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the fw_mem object-source registry (Layer 1).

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

fn vsourceInit(handle: ?*fw_mem.vsource.Registry, slots: ?[*]fw_mem.vsource.Obj, cap: u32) fw_core.err.Err {
    const self = handle orelse return fw_core.err.null_ptr;
    const arr = slots orelse return fw_core.err.null_ptr;
    if (cap == 0) return fw_core.err.invalid_size;
    return fw_mem.vsource.init(self, arr[0..cap]).code();
}

fn vsourceAddPaged(
    handle: ?*fw_mem.vsource.Registry,
    read_fn: ?fw_mem.vsource.ReadFn,
    ctx: ?*anyopaque,
    base: u64,
    size: u64,
    out_id: ?*u32,
) fw_core.err.Err {
    const self = handle orelse return fw_core.err.null_ptr;
    const backing = read_fn orelse return fw_core.err.null_ptr;
    const dst = out_id orelse return fw_core.err.null_ptr;
    return fw_mem.vsource.addPaged(self, backing, ctx, base, size, dst).code();
}

fn vsourceAddXip(handle: ?*fw_mem.vsource.Registry, xip_base: ?[*]const u8, size: u64, out_id: ?*u32) fw_core.err.Err {
    const self = handle orelse return fw_core.err.null_ptr;
    const mapped = xip_base orelse return fw_core.err.null_ptr;
    const dst = out_id orelse return fw_core.err.null_ptr;
    return fw_mem.vsource.addXip(self, mapped, size, dst).code();
}

fn vsourceLoader(ctx: ?*anyopaque, object_id: u32, offset: u64, frame: ?[*]u8, frame_bytes: u32) callconv(.c) fw_core.err.Err {
    const self: *const fw_mem.vsource.Registry = @ptrCast(@alignCast(ctx orelse return fw_core.err.null_ptr));
    const dst = frame orelse return fw_core.err.null_ptr;
    return fw_mem.vsource.load(self, object_id, offset, dst[0..frame_bytes]).code();
}

fn vsourceXipPtr(
    handle: ?*const fw_mem.vsource.Registry,
    object_id: u32,
    offset: u64,
    len: u32,
    out_ptr: ?*?[*]const u8,
) fw_core.err.Err {
    const self = handle orelse return fw_core.err.null_ptr;
    const dst = out_ptr orelse return fw_core.err.null_ptr;
    return switch (fw_mem.vsource.xipPtr(self, object_id, offset, len)) {
        .ptr => |ptr| {
            dst.* = ptr;
            return fw_core.err.ok;
        },
        .failed => |err| err.code(),
    };
}

const t_store_stride: u32 = 7;
const t_xip_mask: u8 = 0xA5;
const t_frame_hdr_len: usize = 36;
const t_oid_unset: u32 = 0xFFFFFFFF;

const t_store_bytes: u32 = 2048;
const t_objs: u32 = 4;
const t_frame_bytes: u32 = 64;
const t_frames: u32 = 8;
const t_buckets: u32 = 16;
const t_xip_bytes: u32 = 256;

var store: [t_store_bytes]u8 = @splat(0);
var xip: [t_xip_bytes]u8 = @splat(0);
var objs: [t_objs]fw_mem.vsource.Obj = @splat(.{});

fn testRead(ctx: ?*anyopaque, offset: u64, buf: [*]u8, len: u32) callconv(.c) fw_core.err.Err {
    _ = ctx;
    if (offset + @as(u64, len) > @as(u64, t_store_bytes)) {
        return fw_core.err.out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], store[off .. off + len]);
    return fw_core.err.ok;
}

fn fillBacking() void {
    for (0..t_store_bytes) |i| {
        store[i] = @truncate((i * t_store_stride) + 1);
    }
    for (0..t_xip_bytes) |i| {
        xip[i] = @as(u8, @truncate(i)) ^ t_xip_mask;
    }
}

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

// MC/DC:
// (no compound decisions under test -- the loader fills a frame from a paged
// object and zero-pads the tail that lies past the object end)
test "vsource loader (paged) + zero-pad tail" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    fillBacking();
    var vs: fw_mem.vsource.Registry = .{};
    try std.testing.expectEqual(fw_core.err.ok, vsourceInit(&vs, &objs, t_objs));
    var oid: u32 = t_oid_unset;
    try std.testing.expectEqual(
        fw_core.err.ok,
        vsourceAddPaged(&vs, testRead, null, 0, 100, &oid),
    );
    try std.testing.expectEqual(@as(u32, 0), oid);

    // A 64-byte frame fully inside the object
    var frame: [t_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.ok, vsourceLoader(&vs, oid, 0, &frame, t_frame_bytes));
    try std.testing.expectEqualSlices(u8, store[0..t_frame_bytes], &frame);

    // A frame at offset 64: object has 100 bytes, so 36 valid + 28 zero-pad
    try std.testing.expectEqual(fw_core.err.ok, vsourceLoader(&vs, oid, 64, &frame, t_frame_bytes));
    try std.testing.expectEqualSlices(u8, store[64 .. 64 + 36], frame[0..36]);
    for (t_frame_hdr_len..t_frame_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), frame[i]);
    }

    // Offset at/after the object size -> out_of_range
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        vsourceLoader(&vs, oid, 100, &frame, t_frame_bytes),
    );
}

// MC/DC:
// (no compound decisions under test -- an XIP object yields a direct pointer
// with bounds checks, and a paged object refuses the XIP path)
test "vsource XIP pointer" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    fillBacking();
    var vs: fw_mem.vsource.Registry = .{};
    try std.testing.expectEqual(fw_core.err.ok, vsourceInit(&vs, &objs, t_objs));
    var paged_id: u32 = 0;
    var xip_id: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        vsourceAddPaged(&vs, testRead, null, 0, 100, &paged_id),
    );
    try std.testing.expectEqual(fw_core.err.ok, vsourceAddXip(&vs, &xip, t_xip_bytes, &xip_id));

    var p: ?[*]const u8 = null;
    try std.testing.expectEqual(fw_core.err.ok, vsourceXipPtr(&vs, xip_id, 32, 16, &p));
    try std.testing.expectEqual(@as(?[*]const u8, xip[32..].ptr), p);
    try std.testing.expectEqualSlices(u8, xip[32 .. 32 + 16], p.?[0..16]);

    // out-of-range length, and the paged object refuses XIP
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        vsourceXipPtr(&vs, xip_id, 250, 16, &p),
    );
    try std.testing.expectEqual(
        fw_core.err.not_supported,
        vsourceXipPtr(&vs, paged_id, 0, 4, &p),
    );
}

// MC/DC:
// (no compound decisions under test -- a page cache wired to ra8_vsource_loader
// pages an object in from the backing and reads back the exact bytes)
test "vsource + vmem page-in integration" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    fillBacking();
    var frames: [t_frames * t_frame_bytes]u8 = @splat(0);
    var meta: [t_frames]fw_mem.keycache.Cell = @splat(.{});
    var keys: [t_frames]fw_mem.vmem.Key = @splat(.{});
    var buckets: [t_buckets]i32 = @splat(0);

    var vs: fw_mem.vsource.Registry = .{};
    try std.testing.expectEqual(fw_core.err.ok, vsourceInit(&vs, &objs, t_objs));
    var oid: u32 = 0;
    try std.testing.expectEqual(
        fw_core.err.ok,
        vsourceAddPaged(&vs, testRead, null, 0, t_store_bytes, &oid),
    );

    var cfg: fw_mem.vmem.Cfg = .{};
    cfg.frame_mem = &frames;
    cfg.frame_bytes = t_frame_bytes;
    cfg.frame_count = t_frames;
    cfg.meta = &meta;
    cfg.keys = &keys;
    cfg.buckets = &buckets;
    cfg.bucket_count = t_buckets;
    cfg.loader = vsourceLoader;
    cfg.loader_ctx = &vs;

    var vm: fw_mem.vmem.State = .{};
    try std.testing.expectEqual(fw_core.err.ok, vmemInit(&vm, &cfg));

    // Page in three different offsets and verify against the backing.
    const offs = [_]u32{ 0, 128, 1024 };
    for (offs) |off| {
        var page: ?*anyopaque = null;
        try std.testing.expectEqual(fw_core.err.ok, vmemGet(&vm, oid, off, &page));
        const page_bytes: [*]const u8 = @ptrCast(page.?);
        try std.testing.expectEqualSlices(u8, store[off .. off + t_frame_bytes], page_bytes[0..t_frame_bytes]);
        try std.testing.expectEqual(fw_core.err.ok, vmemPut(&vm, page));
    }
}

// MC/DC:
// (no compound decisions under test -- each guard is an independent
// single-condition check)
test "vsource validation" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    var vs: fw_mem.vsource.Registry = .{};
    var id: u32 = 0;
    var fr: [t_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(fw_core.err.null_ptr, vsourceInit(null, &objs, t_objs));
    try std.testing.expectEqual(fw_core.err.null_ptr, vsourceInit(&vs, null, t_objs));
    try std.testing.expectEqual(fw_core.err.invalid_size, vsourceInit(&vs, &objs, 0));

    try std.testing.expectEqual(fw_core.err.ok, vsourceInit(&vs, &objs, 1));
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        vsourceAddPaged(&vs, null, null, 0, 8, &id),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_size,
        vsourceAddPaged(&vs, testRead, null, 0, 0, &id),
    );
    try std.testing.expectEqual(fw_core.err.ok, vsourceAddPaged(&vs, testRead, null, 0, 8, &id));
    try std.testing.expectEqual(
        fw_core.err.no_mem,
        vsourceAddPaged(&vs, testRead, null, 0, 8, &id),
    );

    try std.testing.expectEqual(fw_core.err.null_ptr, vsourceLoader(null, 0, 0, &fr, t_frame_bytes));
    try std.testing.expectEqual(fw_core.err.null_ptr, vsourceLoader(&vs, 0, 0, null, t_frame_bytes));
    try std.testing.expectEqual(
        fw_core.err.out_of_range,
        vsourceLoader(&vs, 9, 0, &fr, t_frame_bytes),
    );
}
