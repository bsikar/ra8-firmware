// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fuzz tests for `fuzz_ra8_fs_fat`.

const std = @import("std");
const fs = @import("fw_fs");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 65536;
const sector_bytes: u32 = 512;
const block_count: u64 = 1024;

const FuzzFatDisk = struct {
    blob: []const u8,

    pub fn readBlocks(self: *@This(), lba: u64, count: u32, dst: []u8) fs.Error!void {
        const denom: usize = if (self.blob.len > 0) self.blob.len else 1;
        var s: u32 = 0;
        while (s < count) : (s += 1) {
            var i: u32 = 0;
            while (i < sector_bytes) : (i += 1) {
                const off = (((@as(usize, @intCast(lba + s))) * sector_bytes) + i) % denom;
                dst[(s * sector_bytes) + i] = if (self.blob.len > 0) self.blob[off] else 0;
            }
        }
    }

    pub fn writeBlocks(_: *@This(), _: u64, _: u32, _: []const u8) fs.Error!void {}

    pub fn getGeometry(_: *@This()) fs.Error!fs.BlockDevice.Geometry {
        return .{ .block_count = block_count, .block_size = sector_bytes };
    }
};

fn fuzzOne(data: []const u8) void {
    fuzz_common.installLogSink();
    if (data.len == 0 or data.len > max_input) return;

    var disk: FuzzFatDisk = .{ .blob = data };
    const bd = fs.BlockDevice.init(&disk);
    const backend = bd.asBackend();
    var mount: ?*fs.Mount = null;
    if (fs.mount(&backend, &mount) == 0 and mount != null) {
        _ = fs.unmount(mount.?);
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

var in_buf: [max_input]u8 = undefined;

test "fs_fat mount handles arbitrary BPB/FAT layouts safely" {
    for (corpus) |item| fuzzOne(item);
}

test "fuzz: fs_fat mount parser" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&corpus);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
