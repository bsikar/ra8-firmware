// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_fs` (RA8FW-1716):
//! exercises FAT12/FAT16/FAT32/exFAT + GPT mount, file open/read, stat
//! timestamp decoding, and malformed directory entry traversal over a
//! fuzz-backed in-memory block device.

const std = @import("std");
const fs = @import("fw_fs");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 32768;
const sector_bytes: u32 = 512;
const block_count: u64 = 1024;

var s_in_buf: [max_input]u8 = undefined;
var s_blob: []const u8 = &.{};

fn readBlock(_: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) callconv(.c) u16 {
    if (lba >= block_count or @as(u64, count) > block_count - lba) return 1;
    const denom: usize = if (s_blob.len > 0) s_blob.len else 1;
    var s: u32 = 0;
    while (s < count) : (s += 1) {
        const blk_idx: usize = @intCast(lba + @as(u64, s));
        var i: u32 = 0;
        while (i < sector_bytes) : (i += 1) {
            const off = (blk_idx * sector_bytes + i) % denom;
            buf[(s * sector_bytes) + i] = if (s_blob.len > 0) s_blob[off] else 0;
        }
    }
    return 0;
}

fn writeBlock(_: ?*anyopaque, _: u64, _: u32, _: [*]const u8) callconv(.c) u16 {
    return 0;
}

fn getCapacity(_: ?*anyopaque, out_count: *u64, out_size: *u32) callconv(.c) u16 {
    out_count.* = block_count;
    out_size.* = sector_bytes;
    return 0;
}

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    s_blob = data;
    var backend = fs.Backend{
        .read_block = readBlock,
        .write_block = writeBlock,
        .get_capacity = getCapacity,
        .ctx = null,
    };

    var mount: ?*fs.Mount = null;
    if (fs.abi.ra8_fs_mount(&backend, &mount) == 0 and mount != null) {
        var file: ?*fs.File = null;
        if (fs.abi.ra8_fs_open(mount, "/INDEX.TXT", fs.mode_read, &file) == 0 and file != null) {
            var tmp: [256]u8 = undefined;
            var got: u32 = 0;
            _ = fs.abi.ra8_fs_read(file, &tmp, tmp.len, &got);
            _ = fs.abi.ra8_fs_close(file);
        }
        _ = fs.abi.ra8_fs_unmount(mount);
    }
}

// --- tests ---

test "fw_fs corpus seeds replay safely across FAT/exFAT/GPT mount and file open" {
    for (fuzz_corpus.fw_fs) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x4657_4653_0000_1716);
    const rng = prng.random();
    var mut: [1024]u8 = undefined;
    for (fuzz_corpus.fw_fs) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: fw_fs fat/exfat/gpt mount and file read" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_fs);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
