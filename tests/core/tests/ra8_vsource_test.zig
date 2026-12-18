//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the fw_mem object-source registry (Layer 1).
//! Ported from `tests/core/src/test_ra8_vsource.c`.

const std = @import("std");
const c = @import("core_if_test_compat");

const k_t_store_stride: u32 = 7;
const k_t_xip_mask: u8 = 0xA5;
const k_t_frame_hdr_len: usize = 36;
const k_t_oid_unset: u32 = 0xFFFFFFFF;

const k_t_store_bytes: u32 = 2048;
const k_t_objs: u32 = 4;
const k_t_frame_bytes: u32 = 64;
const k_t_frames: u32 = 8;
const k_t_buckets: u32 = 16;
const k_t_xip_bytes: u32 = 256;

var s_store: [k_t_store_bytes]u8 = @splat(0);
var s_xip: [k_t_xip_bytes]u8 = @splat(0);
var s_objs: [k_t_objs]c.ra8_vsource_obj_t = undefined;

fn testRead(ctx: ?*anyopaque, offset: u64, buf: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (offset + @as(u64, len) > @as(u64, k_t_store_bytes)) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(offset);
    @memcpy(buf[0..len], s_store[off .. off + len]);
    return c.k_ra8_ok;
}

fn fillBacking() void {
    for (0..k_t_store_bytes) |i| {
        s_store[i] = @truncate((i * k_t_store_stride) + 1);
    }
    for (0..k_t_xip_bytes) |i| {
        s_xip[i] = @as(u8, @truncate(i)) ^ k_t_xip_mask;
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
    var vs = std.mem.zeroes(c.ra8_vsource_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &s_objs, k_t_objs));
    var oid: u32 = k_t_oid_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, 100, &oid),
    );
    try std.testing.expectEqual(@as(u32, 0), oid);

    // A 64-byte frame fully inside the object
    var frame: [k_t_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_loader(&vs, oid, 0, &frame, k_t_frame_bytes));
    try std.testing.expectEqualSlices(u8, s_store[0..k_t_frame_bytes], &frame);

    // A frame at offset 64: object has 100 bytes, so 36 valid + 28 zero-pad
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_loader(&vs, oid, 64, &frame, k_t_frame_bytes));
    try std.testing.expectEqualSlices(u8, s_store[64 .. 64 + 36], frame[0..36]);
    for (k_t_frame_hdr_len..k_t_frame_bytes) |i| {
        try std.testing.expectEqual(@as(u8, 0), frame[i]);
    }

    // Offset at/after the object size -> out_of_range
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_vsource_loader(&vs, oid, 100, &frame, k_t_frame_bytes),
    );
}

// MC/DC:
// (no compound decisions under test -- an XIP object yields a direct pointer
// with bounds checks, and a paged object refuses the XIP path)
test "vsource XIP pointer" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    fillBacking();
    var vs = std.mem.zeroes(c.ra8_vsource_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &s_objs, k_t_objs));
    var paged_id: u32 = 0;
    var xip_id: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, 100, &paged_id),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_add_xip(&vs, &s_xip, k_t_xip_bytes, &xip_id));

    var p: [*c]const u8 = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_xip_ptr(&vs, xip_id, 32, 16, &p));
    try std.testing.expectEqual(@as([*c]const u8, &s_xip[32]), p);
    try std.testing.expectEqualSlices(u8, s_xip[32 .. 32 + 16], p[0..16]);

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
    var frames: [k_t_frames * k_t_frame_bytes]u8 = @splat(0);
    var meta: [k_t_frames]c.fw_vmem_frame_t = undefined;
    var keys: [k_t_frames]c.fw_vmem_key_t = undefined;
    var buckets: [k_t_buckets]i32 = @splat(0);

    var vs = std.mem.zeroes(c.ra8_vsource_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &s_objs, k_t_objs));
    var oid: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_vsource_add_paged(&vs, testRead, null, 0, k_t_store_bytes, &oid),
    );

    var cfg = std.mem.zeroes(c.fw_vmem_cfg_t);
    cfg.frame_mem = &frames;
    cfg.frame_bytes = k_t_frame_bytes;
    cfg.frame_count = k_t_frames;
    cfg.meta = &meta;
    cfg.keys = &keys;
    cfg.buckets = &buckets;
    cfg.bucket_count = k_t_buckets;
    cfg.loader = c.ra8_vsource_loader;
    cfg.loader_ctx = &vs;

    var vm = std.mem.zeroes(c.fw_vmem_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_init(&vm, &cfg));

    // Page in three different offsets and verify against the backing.
    const offs = [_]u32{ 0, 128, 1024 };
    for (offs) |off| {
        var page: ?*anyopaque = null;
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_get(&vm, oid, off, &page));
        const page_bytes: [*]const u8 = @ptrCast(page.?);
        try std.testing.expectEqualSlices(u8, s_store[off .. off + k_t_frame_bytes], page_bytes[0..k_t_frame_bytes]);
        try std.testing.expectEqual(c.k_ra8_ok, c.fw_vmem_put(&vm, page));
    }
}

// MC/DC:
// (no compound decisions under test -- each guard is an independent
// single-condition check)
test "vsource validation" {
    c.ra8_log_set_byte_sink(hostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var vs = std.mem.zeroes(c.ra8_vsource_t);
    var id: u32 = 0;
    var fr: [k_t_frame_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_init(null, &s_objs, k_t_objs));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_init(&vs, null, k_t_objs));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_vsource_init(&vs, &s_objs, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_vsource_init(&vs, &s_objs, 1));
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

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_loader(null, 0, 0, &fr, k_t_frame_bytes));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_vsource_loader(&vs, 0, 0, null, k_t_frame_bytes));
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.ra8_vsource_loader(&vs, 9, 0, &fr, k_t_frame_bytes),
    );
}
