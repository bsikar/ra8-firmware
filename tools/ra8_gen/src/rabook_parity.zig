//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Byte-identity parity fixture generator for `rabook_compile` (`RA8FW-1579`).
//! Port of `scripts/gen/rabook_parity_gen.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const png_zip = @import("png_zip.zig");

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

pub fn generateDownscaleZig(alloc: std.mem.Allocator) ![]u8 {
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
    const src_rows = try png_zip.emitZigByteRows(alloc, src, 16);
    const golden_rows = try png_zip.emitZigByteRows(alloc, golden, 16);

    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! Downscale-kernel byte-identity fixture for `fw_rabook_gray4`.
        \\//! Generated by `ra8_gen rabook-parity --downscale` -- do not edit.
        \\
        \\/// Source width in pixels.
        \\pub const k_ds_src_w: u16 = {d};
        \\
        \\/// Source height in pixels.
        \\pub const k_ds_src_h: u16 = {d};
        \\
        \\/// Maximum output edge in pixels.
        \\pub const k_ds_max_edge: u16 = {d};
        \\
        \\/// Downscaled width in pixels.
        \\pub const k_ds_out_w: u16 = {d};
        \\
        \\/// Downscaled height in pixels.
        \\pub const k_ds_out_h: u16 = {d};
        \\
        \\/// Length of `s_ds_golden` in bytes.
        \\pub const k_ds_golden_len: u32 = {d};
        \\
        \\/// SHA-256 (hex) of `s_ds_golden` -- the host downscale digest.
        \\pub const s_ds_golden_sha256: [:0]const u8 = "{s}";
        \\
        \\/// Synthetic 8-bpp gray source (row-major, `k_ds_src_w * k_ds_src_h`).
        \\pub const s_ds_src = [{d}]u8{{
        \\{s}
        \\}};
        \\
        \\/// Golden 4-bpp packed downscale output (desktop `gray4_kernel`).
        \\pub const s_ds_golden = [{d}]u8{{
        \\{s}
        \\}};
        \\
    , .{ ds_src_w, ds_src_h, ds_max_edge, dims.w, dims.h, golden.len, sha_hex, src.len, src_rows, golden.len, golden_rows });
}

pub fn generateColorZig(alloc: std.mem.Allocator) ![]u8 {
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
    const png_rows = try png_zip.emitZigByteRows(alloc, png, 16);
    const golden_rows = try png_zip.emitZigByteRows(alloc, golden, 16);

    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! Colour-raster host-vs-device byte-identity fixture.
        \\//! Generated by `ra8_gen rabook-parity --color` -- do not edit.
        \\
        \\/// Source image width in pixels.
        \\pub const k_color_img_w: u16 = {d};
        \\
        \\/// Source image height in pixels.
        \\pub const k_color_img_h: u16 = {d};
        \\
        \\/// Length of `s_color_src_png` in bytes.
        \\pub const k_color_src_png_len: u32 = {d};
        \\
        \\/// Length of `s_color_golden` in bytes.
        \\pub const k_color_golden_len: u32 = {d};
        \\
        \\/// CRC-32/ISO-HDLC of `s_color_golden`.
        \\pub const k_color_golden_crc32: u32 = 0x{X:0>8};
        \\
        \\/// SHA-256 (hex) of `s_color_golden` -- the host digest.
        \\pub const s_color_golden_sha256: [:0]const u8 = "{s}";
        \\
        \\/// Synthetic RGB source, PNG-encoded (`stb_image` decodable).
        \\pub const s_color_src_png = [{d}]u8{{
        \\{s}
        \\}};
        \\
        \\/// Golden 4-bpp packed output (host `stb_luma8` + `gray4_kernel`).
        \\pub const s_color_golden = [{d}]u8{{
        \\{s}
        \\}};
        \\
    , .{ color_w, color_h, png.len, golden.len, crc, sha_hex, png.len, png_rows, golden.len, golden_rows });
}

fn renderExampleZig(alloc: std.mem.Allocator, epub: []const u8, golden: []const u8) ![]u8 {
    const epub_rows = try png_zip.emitZigByteRows(alloc, epub, 16);
    const golden_rows = try png_zip.emitZigByteRows(alloc, golden, 16);
    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! Parity EPUB + golden RABOOK1 output for `compile_on_m33`.
        \\//! Generated by `ra8_gen rabook-parity` -- do not edit.
        \\
        \\/// Fixture .epub bytes compiled on the M33 (text/CSS/SVG).
        \\pub const s_m33_parity_epub: [{d}]u8 align(4) = .{{
        \\{s}
        \\}};
        \\
        \\/// Golden RABOOK1 blob the M33 output must equal byte-for-byte.
        \\pub const s_m33_parity_golden: [{d}]u8 align(4) = .{{
        \\{s}
        \\}};
        \\
    , .{ epub.len, epub_rows, golden.len, golden_rows });
}

fn runDefaultParity(a: std.mem.Allocator, io: std.Io, root: []const u8, args: []const []const u8, out: *std.Io.Writer) !u8 {
    const epub = try buildDeterministicEpub(a, io, args[0]);
    const golden = try compileDesktop(a, io, root, epub, false);
    const golden_noimg = try compileDesktop(a, io, root, epub, true);
    try fs_util.writeFile(io, try fs_util.joinRel(a, args[1], "parity.epub"), epub);
    try fs_util.writeFile(io, try fs_util.joinRel(a, args[1], "parity_golden.rabook"), golden);
    try fs_util.writeFile(io, try fs_util.joinRel(a, args[1], "parity_golden_noimg.rabook"), golden_noimg);
    try out.print("rabook-parity: wrote {s} ({d} B epub -> {d} B golden)\n", .{ args[1], epub.len, golden.len });
    if (args.len == 3) {
        try fs_util.writeFile(io, args[2], try renderExampleZig(a, epub, golden));
        try out.print("rabook-parity: wrote {s}\n", .{args[2]});
    }
    return 0;
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try fs_util.findRepoRoot(a, io);

    if (args.len >= 1 and std.mem.eql(u8, args[0], "--downscale")) {
        if (args.len != 2) {
            try err_out.print("usage: ra8_gen rabook-parity --downscale OUT_ZIG\n", .{});
            return 2;
        }
        try fs_util.writeFile(io, args[1], try generateDownscaleZig(a));
        try out.print("rabook-parity: wrote {s}\n", .{args[1]});
        return 0;
    }
    if (args.len >= 1 and std.mem.eql(u8, args[0], "--color")) {
        if (args.len != 2) {
            try err_out.print("usage: ra8_gen rabook-parity --color OUT_ZIG\n", .{});
            return 2;
        }
        try fs_util.writeFile(io, args[1], try generateColorZig(a));
        try out.print("rabook-parity: wrote {s}\n", .{args[1]});
        return 0;
    }
    if (args.len >= 1 and std.mem.eql(u8, args[0], "--realbook")) {
        if (args.len != 3) {
            try err_out.print("usage: ra8_gen rabook-parity --realbook SRC_DIR OUT_DIR\n", .{});
            return 2;
        }
        const epub = try buildDeterministicEpub(a, io, args[1]);
        const golden_noimg = try compileDesktop(a, io, root, epub, true);
        try fs_util.writeFile(io, try fs_util.joinRel(a, args[2], "realbook.epub"), epub);
        try fs_util.writeFile(io, try fs_util.joinRel(a, args[2], "realbook_golden_noimg.rabook"), golden_noimg);
        try out.print("rabook-parity: wrote {s} ({d} B epub -> {d} B --no-images)\n", .{ args[2], epub.len, golden_noimg.len });
        return 0;
    }
    if (args.len != 2 and args.len != 3) {
        try err_out.print("usage: ra8_gen rabook-parity SRC_DIR OUT_DIR [EXAMPLE_ZIG]\n", .{});
        return 2;
    }
    return runDefaultParity(a, io, root, args, out);
}
