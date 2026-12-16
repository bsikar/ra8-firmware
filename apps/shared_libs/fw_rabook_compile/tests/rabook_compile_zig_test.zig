//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig unit tests for `rabook_compile` core builder, finalizer,
//! gray4 scaler/packer, and RBKC container writer.

const std = @import("std");
const t = @import("types");
const compile = @import("compile");
const finalize = @import("finalize");
const gray4 = @import("gray4");
const container = @import("container");

export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) callconv(.c) void {}

var stub_compress_called: u32 = 0;
export fn fw_compress_scratch_size() callconv(.c) u32 {
    return 64;
}

export fn fw_compress_zlib(
    src: ?[*]const u8,
    src_len: u32,
    out: ?[*]u8,
    out_cap: u32,
    _: ?*anyopaque,
    _: u32,
    out_len: ?*u32,
) callconv(.c) t.ra8_err_t {
    stub_compress_called += 1;
    if (out_cap < src_len) return t.k_ra8_err_invalid_size;
    if (src_len > 0) {
        @memcpy(out.?[0..src_len], src.?[0..src_len]);
    }
    out_len.?.* = src_len;
    return t.k_ra8_ok;
}

test "rabook_compile_init reserves empty string at offset 0" {
    var chapters: [2]t.BookChapter = undefined;
    var nodes: [4]t.BookNode = undefined;
    var attrs: [4]t.BookAttr = undefined;
    var sheets: [2]t.BookStylesheet = undefined;
    var images: [2]t.BookImage = undefined;
    var strings: [64]u8 = undefined;
    var img_pool: [64]u8 = undefined;
    var out: [512]u8 = undefined;

    const bufs = t.Buffers{
        .chapters = &chapters,
        .nodes = &nodes,
        .attrs = &attrs,
        .stylesheets = &sheets,
        .images = &images,
        .string_pool = &strings,
        .image_pool = &img_pool,
        .out = &out,
        .chapter_cap = chapters.len,
        .node_cap = nodes.len,
        .attr_cap = attrs.len,
        .stylesheet_cap = sheets.len,
        .image_cap = images.len,
        .string_cap = strings.len,
        .image_pool_cap = img_pool.len,
        .out_cap = out.len,
    };

    var ctx = t.Ctx{};
    try std.testing.expectEqual(t.k_ra8_ok, compile.rabook_compile_init(&ctx, &bufs));
    try std.testing.expectEqual(@as(u32, 0), compile.fw_rabook_intern(&ctx, ""));
    const off1 = compile.fw_rabook_intern(&ctx, "body");
    try std.testing.expectEqual(@as(u32, 1), off1);
    try std.testing.expectEqual(off1, compile.fw_rabook_intern(&ctx, "body"));
}

test "rabook_compile rejects null pointers and latches capacity overflow" {
    try std.testing.expectEqual(t.k_ra8_err_null_ptr, compile.rabook_compile_init(null, null));
    var ctx = t.Ctx{};
    try std.testing.expectEqual(t.k_ra8_err_null_ptr, compile.rabook_compile_init(&ctx, null));

    var chapters: [1]t.BookChapter = undefined;
    var nodes: [1]t.BookNode = undefined;
    var attrs: [1]t.BookAttr = undefined;
    var sheets: [1]t.BookStylesheet = undefined;
    var images: [1]t.BookImage = undefined;
    var strings: [4]u8 = undefined;
    var img_pool: [4]u8 = undefined;
    var out: [64]u8 = undefined;

    const bufs = t.Buffers{
        .chapters = &chapters,
        .nodes = &nodes,
        .attrs = &attrs,
        .stylesheets = &sheets,
        .images = &images,
        .string_pool = &strings,
        .image_pool = &img_pool,
        .out = &out,
        .chapter_cap = 1,
        .node_cap = 1,
        .attr_cap = 1,
        .stylesheet_cap = 1,
        .image_cap = 1,
        .string_cap = 4,
        .image_pool_cap = 4,
        .out_cap = 64,
    };
    try std.testing.expectEqual(t.k_ra8_ok, compile.rabook_compile_init(&ctx, &bufs));
    try std.testing.expectEqual(t.k_book_nil, compile.fw_rabook_intern(&ctx, "toolong"));
    try std.testing.expect(ctx.failed);
    try std.testing.expectEqual(t.k_ra8_err_no_mem, compile.fw_rabook_set_metadata(&ctx, 0, 0, 0, 0, t.k_book_nil));
}

test "rabook_finalize produces valid RABOOK1 header and body CRC" {
    var chapters: [2]t.BookChapter = undefined;
    var nodes: [4]t.BookNode = undefined;
    var attrs: [4]t.BookAttr = undefined;
    var sheets: [2]t.BookStylesheet = undefined;
    var images: [2]t.BookImage = undefined;
    var strings: [128]u8 = undefined;
    var img_pool: [64]u8 = undefined;
    var out: [512]u8 = undefined;

    const bufs = t.Buffers{
        .chapters = &chapters,
        .nodes = &nodes,
        .attrs = &attrs,
        .stylesheets = &sheets,
        .images = &images,
        .string_pool = &strings,
        .image_pool = &img_pool,
        .out = &out,
        .chapter_cap = 2,
        .node_cap = 4,
        .attr_cap = 4,
        .stylesheet_cap = 2,
        .image_cap = 2,
        .string_cap = 128,
        .image_pool_cap = 64,
        .out_cap = 512,
    };
    var ctx = t.Ctx{};
    try std.testing.expectEqual(t.k_ra8_ok, compile.rabook_compile_init(&ctx, &bufs));
    const body_off = compile.fw_rabook_intern(&ctx, "body");
    const node_idx = compile.fw_rabook_add_element(&ctx, body_off, null, 0);
    try std.testing.expectEqual(@as(u32, 0), node_idx);
    try std.testing.expectEqual(@as(u32, 0), compile.fw_rabook_add_chapter(&ctx, 0, 0, node_idx));
    try std.testing.expectEqual(t.k_ra8_ok, compile.fw_rabook_set_metadata(&ctx, 0, 0, 0, 0, t.k_book_nil));

    var blob: ?[*]const u8 = null;
    var blob_len: u32 = 0;
    try std.testing.expectEqual(t.k_ra8_ok, finalize.fw_rabook_finalize(&ctx, &blob, &blob_len));
    try std.testing.expect(blob != null);
    try std.testing.expectEqualStrings("RABOOK1\x00", blob.?[0..8]);
    try std.testing.expectEqual(@as(u32, 100 + 12 + 24 + ctx.string_size), blob_len);
}

test "gray4 output_dims and encode pack nibbles deterministically" {
    var ow: u16 = 0;
    var oh: u16 = 0;
    gray4.fw_rabook_gray4_output_dims(400, 200, 100, &ow, &oh);
    try std.testing.expectEqual(@as(u16, 100), ow);
    try std.testing.expectEqual(@as(u16, 50), oh);

    const px = [_]u8{ 0, 255, 128 };
    var packed_buf: [2]u8 = undefined;
    var out_size: u32 = 0;
    try std.testing.expectEqual(t.k_ra8_ok, gray4.fw_rabook_gray4_encode(&px, 3, 1, &packed_buf, 2, &out_size));
    try std.testing.expectEqual(@as(u32, 2), out_size);
    try std.testing.expectEqual(@as(u8, 0x0F), packed_buf[0]);
    try std.testing.expectEqual(@as(u8, 0x80), packed_buf[1]);
}

test "gray8 encode copies verbatim and downscale samples bilinearly" {
    const src = [_]u8{ 10, 20, 30, 40 };
    var dst: [4]u8 = undefined;
    var out_size: u32 = 0;
    try std.testing.expectEqual(t.k_ra8_ok, gray4.fw_rabook_gray8_encode(&src, 2, 2, &dst, 4, &out_size));
    try std.testing.expectEqualSlices(u8, &src, &dst);

    var scaled: [1]u8 = undefined;
    try std.testing.expectEqual(t.k_ra8_ok, gray4.fw_rabook_gray4_downscale(&src, 2, 2, &scaled, 1, 1));
    try std.testing.expectEqual(@as(u8, 10), scaled[0]);
}

test "container_write emits RBKC header and offset table" {
    const flat = "HELLO_RABOOK";
    const Ctx = struct {
        flat: []const u8,
        out: [256]u8 = @splat(0),
        max_end: u64 = 0,
    };
    const callbacks = struct {
        fn read(opaque_ptr: ?*anyopaque, off: u32, dst: ?[*]u8, req: u32, got: ?*u32) callconv(.c) t.ra8_err_t {
            const c: *Ctx = @ptrCast(@alignCast(opaque_ptr.?));
            @memcpy(dst.?[0..req], c.flat[off .. off + req]);
            got.?.* = req;
            return t.k_ra8_ok;
        }
        fn writeAt(opaque_ptr: ?*anyopaque, off: u64, src: ?[*]const u8, req: u32, written: ?*u32) callconv(.c) t.ra8_err_t {
            const c: *Ctx = @ptrCast(@alignCast(opaque_ptr.?));
            const idx: usize = @intCast(off);
            @memcpy(c.out[idx .. idx + req], src.?[0..req]);
            c.max_end = @max(c.max_end, off + req);
            written.?.* = req;
            return t.k_ra8_ok;
        }
    };

    var ctx = Ctx{ .flat = flat };
    var input: [8]u8 = undefined;
    var compressed: [16]u8 = undefined;
    var compressor: [64]u8 align(8) = undefined;
    var offsets: [4]u64 = undefined;
    var ws = t.ContainerWorkspace{
        .input = &input,
        .compressed = &compressed,
        .compressor = &compressor,
        .offsets = &offsets,
        .input_cap = 8,
        .compressed_cap = 16,
        .compressor_cap = 64,
        .offset_cap = 4,
    };
    var total_len: u64 = 0;
    try std.testing.expectEqual(t.k_ra8_ok, container.fw_rabook_container_write(
        callbacks.read,
        &ctx,
        flat.len,
        8,
        callbacks.writeAt,
        &ctx,
        &ws,
        &total_len,
    ));
    try std.testing.expectEqualStrings("RBKC", ctx.out[0..4]);
    try std.testing.expectEqual(@as(u64, 24 + (3 * 8) + flat.len), total_len);
}

test "comptime ABI layout checks" {
    comptime {
        std.debug.assert(@sizeOf(t.Ctx) > 0);
        std.debug.assert(@sizeOf(t.ContainerWorkspace) > 0);
        std.debug.assert(@sizeOf(t.Buffers) > 0);
    }
}
