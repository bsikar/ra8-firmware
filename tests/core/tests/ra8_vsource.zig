//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the fw_mem object-source registry (Layer 1).

const std = @import("std");
const c = @import("core_if_api");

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
var objs: [t_objs]c.Ra8VsourceObj = undefined;

fn testRead(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: u32) callconv(.c) c.Ra8Err {
    _ = ctx;
    if (offset + @as(u64, len) > @as(u64, t_store_bytes)) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf.?[0..len], store[off .. off + len]);
    return c.k_ra8_ok;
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
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    fillBacking();
    var vs: c.Ra8Vsource = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &objs, t_objs));
    var oid: u32 = t_oid_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, 100, &oid),
    );
    try std.testing.expectEqual(@as(u32, 0), oid);

    // A 64-byte frame fully inside the object
    var frame: [t_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_loader(&vs, oid, 0, &frame, t_frame_bytes));
    try std.testing.expectEqualSlices(u8, store[0..t_frame_bytes], &frame);

    // A frame at offset 64: object has 100 bytes, so 36 valid + 28 zero-pad
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_loader(&vs, oid, 64, &frame, t_frame_bytes));
    try std.testing.expectEqualSlices(u8, store[64 .. 64 + 36], frame[0..36]);
    for (t_frame_hdr_len..t_frame_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), frame[i]);
    }

    // Offset at/after the object size -> out_of_range
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_vsource_loader(&vs, oid, 100, &frame, t_frame_bytes),
    );
}

// MC/DC:
// (no compound decisions under test -- an XIP object yields a direct pointer
// with bounds checks, and a paged object refuses the XIP path)
test "vsource XIP pointer" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    fillBacking();
    var vs: c.Ra8Vsource = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &objs, t_objs));
    var paged_id: u32 = 0;
    var xip_id: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, 100, &paged_id),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_add_xip(&vs, &xip, t_xip_bytes, &xip_id));

    var p: ?[*]const u8 = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_xip_ptr(&vs, xip_id, 32, 16, &p));
    try std.testing.expectEqual(@as(?[*]const u8, xip[32..].ptr), p);
    try std.testing.expectEqualSlices(u8, xip[32 .. 32 + 16], p.?[0..16]);

    // out-of-range length, and the paged object refuses XIP
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_vsource_xip_ptr(&vs, xip_id, 250, 16, &p),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_vsource_xip_ptr(&vs, paged_id, 0, 4, &p),
    );
}

// MC/DC:
// (no compound decisions under test -- a page cache wired to ra8_vsource_loader
// pages an object in from the backing and reads back the exact bytes)
test "vsource + vmem page-in integration" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    fillBacking();
    var frames: [t_frames * t_frame_bytes]u8 = @splat(0);
    var meta: [t_frames]c.FwVmemFrame = undefined;
    var keys: [t_frames]c.FwVmemKey = undefined;
    var buckets: [t_buckets]i32 = @splat(0);

    var vs: c.Ra8Vsource = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &objs, t_objs));
    var oid: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, t_store_bytes, &oid),
    );

    var cfg: c.FwVmemCfg = .{};
    cfg.frame_mem = &frames;
    cfg.frame_bytes = t_frame_bytes;
    cfg.frame_count = t_frames;
    cfg.meta = &meta;
    cfg.keys = &keys;
    cfg.buckets = &buckets;
    cfg.bucket_count = t_buckets;
    cfg.loader = c.ra8_vsource_loader;
    cfg.loader_ctx = &vs;

    var vm: c.FwVmem = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_init(&vm, &cfg));

    // Page in three different offsets and verify against the backing.
    const offs = [_]u32{ 0, 128, 1024 };
    for (offs) |off| {
        var page: ?*anyopaque = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_get(&vm, oid, off, &page));
        const page_bytes: [*]const u8 = @ptrCast(page.?);
        try std.testing.expectEqualSlices(u8, store[off .. off + t_frame_bytes], page_bytes[0..t_frame_bytes]);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_put(&vm, page));
    }
}

// MC/DC:
// (no compound decisions under test -- each guard is an independent
// single-condition check)
test "vsource validation" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var vs: c.Ra8Vsource = .{};
    var id: u32 = 0;
    var fr: [t_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_init(null, &objs, t_objs));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_init(&vs, null, t_objs));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_vsource_init(&vs, &objs, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &objs, 1));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_vsource_add_paged(&vs, null, null, 0, 8, &id),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, 0, &id),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_add_paged(&vs, testRead, null, 0, 8, &id));
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, 8, &id),
    );

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_loader(null, 0, 0, &fr, t_frame_bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_loader(&vs, 0, 0, null, t_frame_bytes));
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_vsource_loader(&vs, 9, 0, &fr, t_frame_bytes),
    );
}
