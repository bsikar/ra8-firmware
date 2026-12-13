//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Byte-identity parity fixture generator for `rabook_compile` (`RA8FW-1579`).
//! Port of `scripts/gen/rabook_parity_gen.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const png_zip = @import("png_zip.zig");

const bytes_per_row: usize = 12;
const ds_src_w: usize = 37;
const ds_src_h: usize = 21;
const ds_max_edge: usize = 16;
const color_w: usize = 16;
const color_h: usize = 16;

pub fn gray4OutputDims(src_w: usize, src_h: usize, max_edge: usize) struct { w: usize, h: usize } {
    if (src_w == 0 or src_h == 0 or max_edge == 0) return .{ .w = 0, .h = 0 };
    const longer = @max(src_w, src_h);
    if (longer <= max_edge) return .{ .w = src_w, .h = src_h };
    const half = longer / 2;
    return .{
        .w = @max(1, ((src_w * max_edge) + half) / longer),
        .h = @max(1, ((src_h * max_edge) + half) / longer),
    };
}

fn bilinearSample(src: []const u8, src_w: usize, src_h: usize, sx_fp: u64, sy_fp: u64) u8 {
    const sx0: usize = @intCast(sx_fp >> 16);
    const sy0: usize = @intCast(sy_fp >> 16);
    const sx1 = if (sx0 + 1 < src_w) sx0 + 1 else src_w - 1;
    const sy1 = if (sy0 + 1 < src_h) sy0 + 1 else src_h - 1;
    const fx = sx_fp & 0xFFFF;
    const fy = sy_fp & 0xFFFF;
    const ifx = 65536 - fx;
    const ify = 65536 - fy;
    const p00: u64 = src[sy0 * src_w + sx0];
    const p10: u64 = src[sy0 * src_w + sx1];
    const p01: u64 = src[sy1 * src_w + sx0];
    const p11: u64 = src[sy1 * src_w + sx1];
    const val = (p00 * ifx * ify) + (p10 * fx * ify) + (p01 * ifx * fy) + (p11 * fx * fy);
    return @intCast((val >> 32) & 0xFF);
}

pub fn gray4Downscale(alloc: std.mem.Allocator, src: []const u8, src_w: usize, src_h: usize, dst_w: usize, dst_h: usize) ![]u8 {
    const out = try alloc.alloc(u8, dst_w * dst_h);
    const x_step: u64 = (@as(u64, src_w) << 16) / @as(u64, dst_w);
    const y_step: u64 = (@as(u64, src_h) << 16) / @as(u64, dst_h);
    for (0..dst_h) |dy| {
        const sy_fp = @as(u64, dy) * y_step;
        for (0..dst_w) |dx| {
            out[dy * dst_w + dx] = bilinearSample(src, src_w, src_h, @as(u64, dx) * x_step, sy_fp);
        }
    }
    return out;
}

pub fn gray4Encode(alloc: std.mem.Allocator, gray: []const u8) ![]u8 {
    const out = try alloc.alloc(u8, (gray.len + 1) / 2);
    @memset(out, 0);
    for (gray, 0..) |v, i| {
        const nib: u8 = @intCast(@min((@as(u16, v) + 8) / 17, 15));
        if ((i & 1) == 0) {
            out[i / 2] = nib << 4;
        } else {
            out[i / 2] |= nib;
        }
    }
    return out;
}

pub fn stbComputeY(r: u8, g: u8, b: u8) u8 {
    const sum: u32 = @as(u32, r) * 77 + @as(u32, g) * 150 + @as(u32, b) * 29;
    return @intCast(sum >> 8);
}

fn sha256Hex(data: []const u8) [64]u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(data, &digest, .{});
    return std.fmt.bytesToHex(digest, .lower);
}

fn emitArray(alloc: std.mem.Allocator, name: []const u8, data: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(alloc, try std.fmt.allocPrint(alloc, "static const uint8_t {s}[] = {{\n", .{name}));
    var i: usize = 0;
    while (i < data.len) : (i += bytes_per_row) {
        const end = @min(i + bytes_per_row, data.len);
        try out.appendSlice(alloc, "  ");
        for (data[i..end], 0..) |b, idx| {
            if (idx > 0) try out.append(alloc, ' ');
            try out.appendSlice(alloc, try std.fmt.allocPrint(alloc, "0x{X:0>2},", .{b}));
        }
        try out.append(alloc, '\n');
    }
    try out.appendSlice(alloc, "};\n");
    return out.toOwnedSlice(alloc);
}

pub fn buildDeterministicEpub(alloc: std.mem.Allocator, io: std.Io, src_dir: []const u8) ![]u8 {
    var dir = try std.Io.Dir.cwd().openDir(io, src_dir, .{ .iterate = true });
    defer dir.close(io);
    var rels: std.ArrayList([]const u8) = .empty;
    var walker = try dir.walk(alloc);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind == .file) {
            const p = try alloc.dupe(u8, entry.path);
            for (p) |*c| if (c.* == '\\') {
                c.* = '/';
            };
            try rels.append(alloc, p);
        }
    }
    std.mem.sort([]const u8, rels.items, {}, fs_util.strLess);

    var members: std.ArrayList(png_zip.ZipMember) = .empty;
    try members.append(alloc, .{ .name = "mimetype", .data = "application/epub+zip" });
    for (rels.items) |rel| {
        const full = try fs_util.joinRel(alloc, src_dir, rel);
        try members.append(alloc, .{
            .name = rel,
            .data = try fs_util.readFileAlloc(alloc, io, full, 16 * 1024 * 1024),
        });
    }
    return png_zip.buildZip(alloc, members.items, false, 0, 0x0021); // DOS 1980-01-01
}

pub fn stripRbkc(alloc: std.mem.Allocator, container: []const u8) ![]u8 {
    if (container.len < 24 or !std.mem.eql(u8, container[0..4], "RBKC")) return error.BadRbkc;
    const chunk_bytes = std.mem.readInt(u32, container[4..8], .little);
    const want = std.mem.readInt(u64, container[8..16], .little);
    const count = std.mem.readInt(u32, container[16..20], .little);
    const reserved = std.mem.readInt(u32, container[20..24], .little);
    if (reserved != 0 or chunk_bytes == 0 or count != (want + chunk_bytes - 1) / chunk_bytes) return error.BadRbkc;

    const payload = 24 + 8 * (@as(usize, count) + 1);
    if (container.len < payload) return error.BadRbkc;

    var out: std.ArrayList(u8) = .empty;
    for (0..count) |i| {
        const o0 = std.mem.readInt(u64, container[24 + i * 8 ..][0..8], .little);
        const o1 = std.mem.readInt(u64, container[24 + (i + 1) * 8 ..][0..8], .little);
        const chunk = try png_zip.decompressFlate(alloc, container[payload + @as(usize, @intCast(o0)) .. payload + @as(usize, @intCast(o1))], .zlib);
        try out.appendSlice(alloc, chunk);
    }
    if (out.items.len != want) return error.BadRbkc;
    return out.toOwnedSlice(alloc);
}

fn compileDesktop(alloc: std.mem.Allocator, io: std.Io, root: []const u8, epub_bytes: []const u8, no_images: bool) ![]u8 {
    var seed: [8]u8 = undefined;
    io.random(&seed);
    const id = std.mem.readInt(u64, &seed, .little);
    const tmpdir = try std.fmt.allocPrint(alloc, "/tmp/ra8_rb_parity_{x}", .{id});
    try std.Io.Dir.cwd().createDirPath(io, tmpdir);
    defer std.Io.Dir.cwd().deleteTree(io, tmpdir) catch {};

    const src = try fs_util.joinRel(alloc, tmpdir, "fixture.epub");
    const out_p = try fs_util.joinRel(alloc, tmpdir, "golden.rabook");
    try fs_util.writeFile(io, src, epub_bytes);

    const tool = try fs_util.joinRel(alloc, root, "tools/epub_compile/src/epub_compile.py");
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(alloc, &.{ "python3", tool, src, out_p });
    if (no_images) try argv.append(alloc, "--no-images");

    const res = try fs_util.runCmd(alloc, io, argv.items, null);
    if (res.term != .exited or res.term.exited != 0) return error.DesktopCompileFailed;
    const container = try fs_util.readFileAlloc(alloc, io, out_p, 32 * 1024 * 1024);
    return stripRbkc(alloc, container);
}

pub fn generateDownscaleHeader(alloc: std.mem.Allocator) ![]u8 {
    const src = try alloc.alloc(u8, ds_src_w * ds_src_h);
    for (0..ds_src_h) |y| {
        for (0..ds_src_w) |x| {
            src[y * ds_src_w + x] = @intCast(((x * 29) + (y * 53)) & 0xFF);
        }
    }
    const dims = gray4OutputDims(ds_src_w, ds_src_h, ds_max_edge);
    const scaled = try gray4Downscale(alloc, src, ds_src_w, ds_src_h, dims.w, dims.h);
    const golden = try gray4Encode(alloc, scaled);
    const sha_hex = sha256Hex(golden);

    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file rabook_downscale_parity_fixture.h
        \\ * @brief Downscale-kernel byte-identity fixture for ra8_rabook_gray4.
        \\ * @details Pins a synthetic grayscale source against the desktop integer
        \\ *          downscale kernel's packed output for firmware parity checks.
        \\ *
        \\ * @generated by scripts/gen/rabook_parity_gen.py --downscale
        \\ *            (just tools::rabook_golden); do not hand-edit. Bakes a
        \\ *            synthetic 8-bpp gray source (s_ds_src) plus the golden 4-bpp
        \\ *            blob (s_ds_golden) the desktop compiler emits for it via the
        \\ *            exact integer bilinear kernel (tools/epub_compile/src/gray4_kernel
        \\ *            .py, a mirror of ra8_rabook_gray4_downscale/_encode).
        \\ *            test_ra8_rabook_downscale_parity.c runs the firmware kernel over
        \\ *            s_ds_src and asserts byte-identity to s_ds_golden, so the opt-in
        \\ *            downscale path is one deterministic kernel host-vs-device.
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ * @since 0.1.0
        \\ */
        \\#pragma once
        \\
        \\#include <stdint.h>
        \\
        \\/** @brief Synthetic 8-bpp gray source (row-major, k_ds_src_w*k_ds_src_h). */
        \\{s}
        \\/** @brief Golden 4-bpp packed downscale output (desktop gray4_kernel). */
        \\{s}
        \\/** @brief SHA-256 (hex) of s_ds_golden -- the host downscale digest. */
        \\static const char s_ds_golden_sha256[] = "{s}";
        \\
        \\/** @brief Fixture dimensions and golden length (bytes). */
        \\enum : uint32_t {{
        \\  k_ds_src_w = {d}U, /**< Source width in pixels. */
        \\  k_ds_src_h = {d}U, /**< Source height in pixels. */
        \\  k_ds_max_edge = {d}U, /**< Maximum output edge in pixels. */
        \\  k_ds_out_w = {d}U, /**< Downscaled width in pixels. */
        \\  k_ds_out_h = {d}U, /**< Downscaled height in pixels. */
        \\  k_ds_golden_len = {d}U, /**< Length of s_ds_golden in bytes. */
        \\}};
        \\
    , .{ try emitArray(alloc, "s_ds_src", src), try emitArray(alloc, "s_ds_golden", golden), sha_hex, ds_src_w, ds_src_h, ds_max_edge, dims.w, dims.h, golden.len });
}

pub fn generateColorHeader(alloc: std.mem.Allocator) ![]u8 {
    const rgb = try alloc.alloc(u8, color_w * color_h * 3);
    const gray = try alloc.alloc(u8, color_w * color_h);
    for (0..color_w * color_h) |i| {
        const r: u8 = @intCast((i * 1) & 0xFF);
        const g: u8 = @intCast((i * 5) & 0xFF);
        const b: u8 = @intCast((i * 11) & 0xFF);
        rgb[3 * i] = r;
        rgb[3 * i + 1] = g;
        rgb[3 * i + 2] = b;
        gray[i] = stbComputeY(r, g, b);
    }
    const png = try png_zip.encodeRgbPng(alloc, color_w, color_h, rgb);
    const golden = try gray4Encode(alloc, gray);
    const sha_hex = sha256Hex(golden);
    const crc = png_zip.crc32(golden);

    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file rabook_color_parity_fixture.h
        \\ * @brief Colour-raster host-vs-device byte-identity fixture.
        \\ * @details Pins a synthetic RGB PNG against the desktop luma and gray4
        \\ *          pipeline's packed output for firmware parity checks.
        \\ *
        \\ * @generated by scripts/gen/rabook_parity_gen.py --color
        \\ *            (just tools::rabook_golden); do not hand-edit. Bakes a
        \\ *            synthetic RGB PNG source (s_color_src_png) plus the golden
        \\ *            4-bpp blob (s_color_golden) the desktop compiler emits for it
        \\ *            through the shared luma + quantiser (stb_luma8 ->
        \\ *            gray4_kernel.gray4_encode). test_ra8_rabook_color_parity.c
        \\ *            decodes the SAME PNG with stb_image and encodes with the SAME
        \\ *            firmware kernel, asserting byte-identity -- so the no-downscale
        \\ *            default path is one luma and one quantiser host-vs-device,
        \\ *            decode included.
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ * @since 0.1.0
        \\ */
        \\#pragma once
        \\
        \\#include <stdint.h>
        \\
        \\/** @brief Synthetic RGB source, PNG-encoded (stb_image / Pillow decodable). */
        \\{s}
        \\/** @brief Golden 4-bpp packed output (host stb_luma8 + gray4_kernel). */
        \\{s}
        \\/** @brief SHA-256 (hex) of s_color_golden -- the host digest. */
        \\static const char s_color_golden_sha256[] = "{s}";
        \\
        \\/** @brief Source dimensions, PNG length, golden length, and golden CRC-32. */
        \\enum : uint32_t {{
        \\  k_color_img_w = {d}U, /**< Source image width in pixels. */
        \\  k_color_img_h = {d}U, /**< Source image height in pixels. */
        \\  k_color_src_png_len = {d}U, /**< Length of s_color_src_png in bytes. */
        \\  k_color_golden_len = {d}U, /**< Length of s_color_golden in bytes. */
        \\  k_color_golden_crc32 = 0x{X:0>8}U, /**< CRC-32/ISO-HDLC of s_color_golden. */
        \\}};
        \\
    , .{ try emitArray(alloc, "s_color_src_png", png), try emitArray(alloc, "s_color_golden", golden), sha_hex, color_w, color_h, png.len, golden.len, crc });
}

fn renderDefaultHeader(alloc: std.mem.Allocator, epub: []const u8, golden: []const u8, golden_noimg: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file rabook_parity_fixture.h
        \\ * @brief Byte-identity parity fixture for rabook_compile.
        \\ * @details Pins one synthetic EPUB against desktop-generated RABOOK1
        \\ *          bytes with and without images for firmware parity checks.
        \\ *
        \\ * @generated by scripts/gen/rabook_parity_gen.py (just tools::rabook_golden);
        \\ *            do not hand-edit. The generator owns this file's length:
        \\ *            it bakes the fixture .epub plus the golden RABOOK1 flat
        \\ *            blobs that tools/epub_compile/src/epub_compile.py emits for it,
        \\ *            one with images (the default) and one with --no-images (the
        \\ *            skip-images path: text/CSS-only, no image table or cover).
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ * @since 0.1.0
        \\ */
        \\#pragma once
        \\
        \\#include <stdint.h>
        \\
        \\/** @brief Fixture .epub bytes (text-only, well-formed XHTML). */
        \\{s}
        \\/** @brief Golden RABOOK1 flat blob (desktop epub_compile.py, RBKC-stripped). */
        \\{s}
        \\/** @brief Golden RABOOK1 flat blob for --no-images (skip-images path). */
        \\{s}
        \\/** @brief Sizes of the embedded fixture and golden blobs (bytes). */
        \\enum : uint32_t {{
        \\  k_parity_epub_len = {d}U, /**< Length of s_parity_epub in bytes. */
        \\  k_parity_golden_len = {d}U, /**< Length of s_parity_golden in bytes. */
        \\  k_parity_golden_noimg_len = {d}U, /**< Length of s_parity_golden_noimg in bytes. */
        \\}};
        \\
    , .{ try emitArray(alloc, "s_parity_epub", epub), try emitArray(alloc, "s_parity_golden", golden), try emitArray(alloc, "s_parity_golden_noimg", golden_noimg), epub.len, golden.len, golden_noimg.len });
}

fn renderRealbookHeader(alloc: std.mem.Allocator, epub: []const u8, golden_noimg: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file rabook_realbook_fixture.h
        \\ * @brief Real-book byte-identity fixture for rabook_compile.
        \\ * @details Pins representative Walden XHTML and its desktop-generated
        \\ *          text-only RABOOK1 bytes for firmware parity checks.
        \\ *
        \\ * @generated by scripts/gen/rabook_parity_gen.py (just tools::rabook_golden);
        \\ *            do not hand-edit. Built from real Standard Ebooks Walden
        \\ *            chapters (tests/fixtures/rabook_realbook/) -- including the
        \\ *            ones carrying the significant `</abbr> <abbr>` inter-element
        \\ *            whitespace -- this bakes the fixture .epub plus the golden
        \\ *            RABOOK1 flat blob that tools/epub_compile/src/epub_compile.py
        \\ *            emits with --no-images (text/CSS-only). The on-device
        \\ *            skip-images compile must equal it byte-for-byte, proving the
        \\ *            chapter DOM (and its preserved inline whitespace) round-trips
        \\ *            against the desktop reference on real content.
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ * @since 0.1.0
        \\ */
        \\#pragma once
        \\
        \\#include <stdint.h>
        \\
        \\/** @brief Real-book fixture .epub bytes (verbatim Walden chapters). */
        \\{s}
        \\/** @brief Golden RABOOK1 flat blob for --no-images (skip-images path). */
        \\{s}
        \\/** @brief Sizes of the embedded fixture and golden blob (bytes). */
        \\enum : uint32_t {{
        \\  k_realbook_epub_len = {d}U, /**< Length of s_realbook_epub in bytes. */
        \\  k_realbook_golden_noimg_len = {d}U, /**< Length of s_realbook_golden_noimg in bytes. */
        \\}};
        \\
    , .{ try emitArray(alloc, "s_realbook_epub", epub), try emitArray(alloc, "s_realbook_golden_noimg", golden_noimg), epub.len, golden_noimg.len });
}

fn renderExampleHeader(alloc: std.mem.Allocator, epub: []const u8, golden: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file parity_fixture.h
        \\ * @brief Baked parity .epub + golden blob for the M33 compile.
        \\ * @details Pins the shared synthetic EPUB and desktop RABOOK1 bytes so
        \\ *          the secondary-core compiler can prove byte identity.
        \\ *
        \\ * @generated by scripts/gen/rabook_parity_gen.py (just tools::rabook_golden);
        \\ *            do not hand-edit. The compile_on_m33 CPU1 image compiles
        \\ *            s_m33_parity_epub on the Cortex-M33 and the M85 compares the
        \\ *            emitted blob to s_m33_parity_golden (byte-identity on the
        \\ *            secondary core). Same fixture + golden as the M85 parity gate.
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ * @since 0.1.0
        \\ */
        \\#pragma once
        \\
        \\#include <stdint.h>
        \\
        \\/** @brief Fixture .epub bytes compiled on the M33 (text/CSS/SVG). */
        \\{s}
        \\/** @brief Golden RABOOK1 blob the M33 output must equal byte-for-byte. */
        \\{s}
        \\/** @brief Sizes of the embedded fixture and golden blobs (bytes). */
        \\enum : uint32_t {{
        \\  k_m33_parity_epub_len = {d}U, /**< Length of s_m33_parity_epub in bytes. */
        \\  k_m33_parity_golden_len = {d}U, /**< Length of s_m33_parity_golden in bytes. */
        \\}};
        \\
    , .{ try emitArray(alloc, "s_m33_parity_epub", epub), try emitArray(alloc, "s_m33_parity_golden", golden), epub.len, golden.len });
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try fs_util.findRepoRoot(a, io);

    if (args.len >= 1 and std.mem.eql(u8, args[0], "--downscale")) {
        if (args.len != 2) {
            try err_out.print("usage: ra8_gen rabook-parity --downscale OUT_HEADER\n", .{});
            return 2;
        }
        const hdr = try generateDownscaleHeader(a);
        try fs_util.writeFile(io, args[1], hdr);
        try out.print("rabook-parity: wrote {s}\n", .{args[1]});
        return 0;
    }
    if (args.len >= 1 and std.mem.eql(u8, args[0], "--color")) {
        if (args.len != 2) {
            try err_out.print("usage: ra8_gen rabook-parity --color OUT_HEADER\n", .{});
            return 2;
        }
        const hdr = try generateColorHeader(a);
        try fs_util.writeFile(io, args[1], hdr);
        try out.print("rabook-parity: wrote {s}\n", .{args[1]});
        return 0;
    }
    if (args.len >= 1 and std.mem.eql(u8, args[0], "--realbook")) {
        if (args.len != 3) {
            try err_out.print("usage: ra8_gen rabook-parity --realbook SRC_DIR OUT_HEADER\n", .{});
            return 2;
        }
        const epub = try buildDeterministicEpub(a, io, args[1]);
        const golden_noimg = try compileDesktop(a, io, root, epub, true);
        if (std.mem.endsWith(u8, args[2], ".h")) {
            try fs_util.writeFile(io, args[2], try renderRealbookHeader(a, epub, golden_noimg));
        } else {
            try fs_util.writeFile(io, try fs_util.joinRel(a, args[2], "realbook.epub"), epub);
            try fs_util.writeFile(io, try fs_util.joinRel(a, args[2], "realbook_golden_noimg.rabook"), golden_noimg);
        }
        try out.print("rabook-parity: wrote {s} ({d} B epub -> {d} B --no-images)\n", .{ args[2], epub.len, golden_noimg.len });
        return 0;
    }
    if (args.len != 2 and args.len != 3) {
        try err_out.print("usage: ra8_gen rabook-parity SRC_DIR OUT_DIR_OR_HEADER [EXAMPLE_HEADER]\n", .{});
        return 2;
    }
    const epub = try buildDeterministicEpub(a, io, args[0]);
    const golden = try compileDesktop(a, io, root, epub, false);
    const golden_noimg = try compileDesktop(a, io, root, epub, true);
    if (std.mem.endsWith(u8, args[1], ".h")) {
        try fs_util.writeFile(io, args[1], try renderDefaultHeader(a, epub, golden, golden_noimg));
    } else {
        try fs_util.writeFile(io, try fs_util.joinRel(a, args[1], "parity.epub"), epub);
        try fs_util.writeFile(io, try fs_util.joinRel(a, args[1], "parity_golden.rabook"), golden);
        try fs_util.writeFile(io, try fs_util.joinRel(a, args[1], "parity_golden_noimg.rabook"), golden_noimg);
    }
    try out.print("rabook-parity: wrote {s} ({d} B epub -> {d} B golden)\n", .{ args[1], epub.len, golden.len });
    if (args.len == 3) {
        try fs_util.writeFile(io, args[2], try renderExampleHeader(a, epub, golden));
        try out.print("rabook-parity: wrote {s}\n", .{args[2]});
    }
    return 0;
}
