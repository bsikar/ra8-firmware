// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/fuzz/src/fuzz_ra8_fs_fat.c`.

const std = @import("std");
const c = @import("fuzz_bench_test_compat");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 65536;
const sector_bytes: u32 = 512;
const block_count: u64 = 1024;

var s_blob: []const u8 = &.{};

fn fuzzFatReadBlock(_: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    if (buf == null) return c.k_ra8_err_null_ptr;
    const denom: usize = if (s_blob.len > 0) s_blob.len else 1;
    var s: u32 = 0;
    while (s < count) : (s += 1) {
        var i: u32 = 0;
        while (i < sector_bytes) : (i += 1) {
            const off = (((@as(usize, @intCast(lba + s))) * sector_bytes) + i) % denom;
            buf[(s * sector_bytes) + i] = if (s_blob.len > 0) s_blob[off] else 0;
        }
    }
    return c.k_ra8_ok;
}

fn fuzzFatWriteBlock(_: ?*anyopaque, _: u64, _: u32, _: [*c]const u8) callconv(.c) c.ra8_err_t {
    return c.k_ra8_ok;
}

fn fuzzFatGetCapacity(_: ?*anyopaque, out_count: ?*u64, out_size: ?*u32) callconv(.c) c.ra8_err_t {
    if (out_count) |ptr| ptr.* = block_count;
    if (out_size) |ptr| ptr.* = sector_bytes;
    return c.k_ra8_ok;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    s_blob = data;
    var backend: c.ra8_fs_backend_t = .{
        .read_block = fuzzFatReadBlock,
        .write_block = fuzzFatWriteBlock,
        .get_capacity = fuzzFatGetCapacity,
        .ctx = null,
    };
    var mount: ?*c.ra8_fs_mount_t = null;
    if (c.ra8_fs_mount(&backend, &mount) == c.k_ra8_ok and mount != null) {
        _ = c.ra8_fs_unmount(mount);
    }
}

const seed_zeros: [512]u8 = @splat(0);
const seed_boot_sig = blk: {
    var b: [512]u8 = @splat(0);
    b[11] = 0x00;
    b[12] = 0x02; // 512 bytes/sector
    b[13] = 0x01; // sectors/cluster
    b[16] = 0x02; // FATs
    b[510] = 0x55;
    b[511] = 0xAA;
    break :blk b;
};
const corpus = [_][]const u8{ &seed_zeros, &seed_boot_sig };

var s_in_buf: [max_input]u8 = undefined;

test "fs_fat mount handles arbitrary BPB/FAT layouts safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: fs_fat mount parser" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
