//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Committed .xz byte fixtures for the XZ decoder tests (`RA8FW-1579`).
//! Port of `scripts/gen/gen_unarch_xz_fixture.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

const out_dir_rel = "apps/shared_libs/fw_unarch/tests/fixtures";

fn lcgBytes(alloc: std.mem.Allocator, n: usize) ![]u8 {
    const out = try alloc.alloc(u8, n);
    var s: u32 = 0x12345678;
    for (0..n) |i| {
        s = 1103515245 *% s +% 12345;
        out[i] = @intCast((s >> 16) & 0xFF);
    }
    return out;
}

fn cbtTar(alloc: std.mem.Allocator) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    const entries = [_]struct { name: []const u8, data: []const u8 }{
        .{ .name = "page2.png", .data = "PAGE-TWO" },
        .{ .name = "page1.png", .data = "PAGE-ONE" },
    };
    for (entries) |e| {
        var hdr: [512]u8 = @splat(0);
        @memcpy(hdr[0..e.name.len], e.name);
        @memcpy(hdr[100..108], "0000644\x00");
        @memcpy(hdr[108..116], "0000000\x00");
        @memcpy(hdr[116..124], "0000000\x00");
        _ = try std.fmt.bufPrint(hdr[124..136], "{o:0>11}\x00", .{e.data.len});
        @memcpy(hdr[136..148], "00000000000\x00");
        @memset(hdr[148..156], ' ');
        hdr[156] = '0';
        @memcpy(hdr[257..263], "ustar\x00");
        @memcpy(hdr[263..265], "00");
        var sum: u32 = 0;
        for (hdr) |b| sum += b;
        _ = try std.fmt.bufPrint(hdr[148..156], "{o:0>6}\x00 ", .{sum});
        try out.appendSlice(alloc, &hdr);

        try out.appendSlice(alloc, e.data);
        const rem = (512 - (e.data.len % 512)) % 512;
        try out.appendNTimes(alloc, 0, rem);
    }
    try out.appendNTimes(alloc, 0, 1024);
    const block_pad = (10240 - (out.items.len % 10240)) % 10240;
    try out.appendNTimes(alloc, 0, block_pad);
    return out.toOwnedSlice(alloc);
}

fn compressXz(alloc: std.mem.Allocator, io: std.Io, payload: []const u8, check: []const u8, dict: []const u8) ![]u8 {
    var seed: [8]u8 = undefined;
    io.random(&seed);
    const tmp_in = try std.fmt.allocPrint(alloc, "/tmp/ra8_xz_in_{x}.bin", .{std.mem.readInt(u64, &seed, .little)});
    try fs_util.writeFile(io, tmp_in, payload);
    defer std.Io.Dir.cwd().deleteFile(io, tmp_in) catch {};

    const lzma_opt = try std.fmt.allocPrint(alloc, "--lzma2=preset=6,dict={s}", .{dict});
    const res = try fs_util.runCmd(alloc, io, &.{ "xz", "--format=xz", try std.fmt.allocPrint(alloc, "--check={s}", .{check}), lzma_opt, "-c", tmp_in }, null);
    if (res.term != .exited or res.term.exited != 0) return error.XzFailed;
    return res.stdout;
}

fn emitRows(alloc: std.mem.Allocator, data: []const u8, indent: []const u8, per_line: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < data.len) : (i += per_line) {
        const end = @min(i + per_line, data.len);
        try out.appendSlice(alloc, indent);
        for (data[i..end], 0..) |b, idx| {
            if (idx > 0) try out.append(alloc, ' ');
            try out.appendSlice(alloc, try std.fmt.allocPrint(alloc, "0x{X:0>2}U,", .{b}));
        }
        try out.append(alloc, '\n');
    }
    return std.mem.trimEnd(u8, try out.toOwnedSlice(alloc), "\n");
}

fn cArray(alloc: std.mem.Allocator, name: []const u8, data: []const u8) ![]u8 {
    const rows = try emitRows(alloc, data, "  ", 14);
    return std.fmt.allocPrint(alloc,
        \\/** @brief {s}: {d} fixture bytes (see file header). */
        \\static const uint8_t {s}[{d}U] = {{
        \\{s}
        \\}};
    , .{ name, data.len, name, data.len, rows });
}

pub fn generateHeader(alloc: std.mem.Allocator, io: std.Io) ![]u8 {
    const small_unit = "hello xz stream, bounded and fail-closed\n";
    var small_buf: [small_unit.len * 8]u8 = undefined;
    for (0..8) |si| @memcpy(small_buf[si * small_unit.len .. (si + 1) * small_unit.len], small_unit);
    const small = &small_buf;
    const fx_crc64_4k = try compressXz(alloc, io, try lcgBytes(alloc, 4096), "crc64", "65536");
    const fx_crc32 = try compressXz(alloc, io, small, "crc32", "65536");
    const fx_sha256 = try compressXz(alloc, io, small, "sha256", "65536");
    const fx_bigdict = try compressXz(alloc, io, small, "crc64", "8388608");
    const zeroes = try alloc.alloc(u8, 1 << 20);
    @memset(zeroes, 0);
    const fx_bomb = try compressXz(alloc, io, zeroes, "crc64", "65536");
    const fx_cbt = try compressXz(alloc, io, try cbtTar(alloc), "crc64", "65536");

    const s1 = try cArray(alloc, "k_fx_xz_crc64_4k", fx_crc64_4k);
    const s2 = try cArray(alloc, "k_fx_xz_crc32", fx_crc32);
    const s4 = try cArray(alloc, "k_fx_xz_cbt", fx_cbt);

    const spec = try std.fmt.allocPrint(alloc,
        \\/** @brief Single-use hostile fixtures grouped under one shared fixture object. */
        \\typedef struct {{
        \\  uint8_t sha256[{d}U]; /**< Unsupported SHA-256 integrity stream. */
        \\  uint8_t bigdict[{d}U]; /**< Stream declaring an oversized dictionary. */
        \\  uint8_t bomb_1m[{d}U]; /**< Highly compressible one-megabyte stream. */
        \\}} xz_special_fixtures_t;
        \\
        \\/** @brief Hostile streams shared across the rejection and policy tests. */
        \\static const xz_special_fixtures_t k_fx_xz_special = {{
        \\  .sha256 =
        \\    {{
        \\{s}
        \\    }},
        \\
        \\  .bigdict =
        \\    {{
        \\{s}
        \\    }},
        \\
        \\  .bomb_1m =
        \\    {{
        \\{s}
        \\    }},
        \\}};
    , .{
        fx_sha256.len,
        fx_bigdict.len,
        fx_bomb.len,
        try emitRows(alloc, fx_sha256, "      ", 13),
        try emitRows(alloc, fx_bigdict, "      ", 13),
        try emitRows(alloc, fx_bomb, "      ", 13),
    });

    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file unarch_xz_fixture.h
        \\ * @brief Committed .xz byte fixtures for the XZ decoder tests.
        \\ *
        \\ * @details
        \\ * GENERATED FILE -- regenerate with:
        \\ *     python3 scripts/gen/gen_unarch_xz_fixture.py
        \\ * See that script for the fixture inventory and rationale. The LCG payload
        \\ * of `k_fx_xz_crc64_4k` is re-derivable in C: byte i is
        \\ * `(state >> 16) & 0xFF` after `state = 1103515245 * state + 12345`
        \\ * (uint32 wrap-around) from seed 0x12345678.
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ */
        \\#pragma once
        \\
        \\#include <stdint.h>
        \\
        \\{s}
        \\
        \\{s}
        \\
        \\{s}
        \\
        \\{s}
        \\
    , .{ s1, s2, spec, s4 });
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    if (args.len > 0) {
        try err_out.print("usage: ra8_gen unarch-xz-fixture\n", .{});
        return 2;
    }
    const root = try fs_util.findRepoRoot(a, io);
    const small_unit = "hello xz stream, bounded and fail-closed\n";
    var small_buf: [small_unit.len * 8]u8 = undefined;
    for (0..8) |si| @memcpy(small_buf[si * small_unit.len .. (si + 1) * small_unit.len], small_unit);
    const small = &small_buf;
    const zeroes = try a.alloc(u8, 1 << 20);
    @memset(zeroes, 0);
    const items = [_]struct { name: []const u8, data: []const u8 }{
        .{ .name = "crc64_4k.xz", .data = try compressXz(a, io, try lcgBytes(a, 4096), "crc64", "65536") },
        .{ .name = "crc32.xz", .data = try compressXz(a, io, small, "crc32", "65536") },
        .{ .name = "sha256.xz", .data = try compressXz(a, io, small, "sha256", "65536") },
        .{ .name = "bigdict.xz", .data = try compressXz(a, io, small, "crc64", "8388608") },
        .{ .name = "bomb_1m.xz", .data = try compressXz(a, io, zeroes, "crc64", "65536") },
        .{ .name = "cbt.tar.xz", .data = try compressXz(a, io, try cbtTar(a), "crc64", "65536") },
    };
    const out_dir = try fs_util.joinRel(a, root, out_dir_rel);
    for (items) |it| {
        const dst = try fs_util.joinRel(a, out_dir, it.name);
        try fs_util.writeFile(io, dst, it.data);
        try out.print("unarch-xz-fixture: wrote {s} ({d} bytes)\n", .{ dst, it.data.len });
    }
    return 0;
}
