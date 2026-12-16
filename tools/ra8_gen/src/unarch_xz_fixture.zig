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
