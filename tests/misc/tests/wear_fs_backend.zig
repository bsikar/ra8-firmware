// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `wear_fs_backend`.

const std = @import("std");
const c = @import("storage_special_helpers.zig");

const sector_bytes: u32 = 512;
const erased_byte: u8 = 0xFF;
const probe_sector: u64 = 7;
const pattern_seed: u8 = 0xA5;
const read_chunk: u32 = 64;
const max_root_names: usize = 8;
const name_cap: usize = 32;

var nor_partition: c.NorPartition = .{};
var seen_names: [max_root_names][name_cap]u8 = @splat(@splat(0));
var seen_count: u32 = 0;

fn expectedUsableSectors() u64 {
    return nor_partition.usableSectors();
}

fn resetWearLevel() !void {
    nor_partition = .{};
    c.nor_fake_ram.wipe();
    try nor_partition.format(&c.nor_fake_ram.init);
    try nor_partition.open(&c.nor_fake_ram.init);
}

fn roundtripListCb(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
    _ = attr;
    _ = size;
    _ = ctx;
    if (seen_count >= max_root_names) {
        return;
    }
    const src = std.mem.sliceTo(name.?, 0);
    const copy_len = @min(src.len, name_cap - 1);
    @memcpy(seen_names[seen_count][0..copy_len], src[0..copy_len]);
    seen_names[seen_count][copy_len] = 0;
    seen_count += 1;
}

fn roundtripSaw(want: []const u8) bool {
    for (0..seen_count) |i| {
        if (std.ascii.eqlIgnoreCase(std.mem.sliceTo(&seen_names[i], 0), want)) {
            return true;
        }
    }
    return false;
}

test "wear_fs_backend: bind precondition guards" {
    try resetWearLevel();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.null_ptr, c.wear_fs_backend_bind(null, &be));
    try std.testing.expectEqual(c.null_ptr, c.wear_fs_backend_bind(&nor_partition, null));
    var unopened: c.NorPartition = .{};
    try std.testing.expectEqual(c.not_initialized, c.wear_fs_backend_bind(&unopened, &be));
    try std.testing.expectEqual(c.ok, c.wear_fs_backend_bind(&nor_partition, &be));
    try std.testing.expect(be.read_block != null);
    try std.testing.expect(be.write_block != null);
    try std.testing.expect(be.get_capacity != null);
    try std.testing.expect(be.erase_blocks == null);
}

test "wear_fs_backend: capacity matches NorPartition.usableSectors" {
    try resetWearLevel();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.wear_fs_backend_bind(&nor_partition, &be));
    var block_count: u64 = 0;
    var block_size: u32 = 0;
    const raw_get_cap: *const fn (?*anyopaque, ?*u64, ?*u32) c.Ra8Err = @ptrCast(be.get_capacity.?);
    try std.testing.expectEqual(c.null_ptr, raw_get_cap(be.ctx, null, &block_size));
    try std.testing.expectEqual(c.null_ptr, raw_get_cap(be.ctx, &block_count, null));
    try std.testing.expectEqual(c.ok, be.get_capacity.?(be.ctx, &block_count, &block_size));
    try std.testing.expectEqual(expectedUsableSectors(), block_count);
    try std.testing.expect(block_count > 0);
    try std.testing.expectEqual(sector_bytes, block_size);
}

test "wear_fs_backend: unmapped sector reads as erased space" {
    try resetWearLevel();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.wear_fs_backend_bind(&nor_partition, &be));
    var buf: [sector_bytes]u8 = @splat(0);
    try std.testing.expectEqual(c.ok, be.read_block.?(be.ctx, probe_sector, 1, &buf));
    for (buf) |b| {
        try std.testing.expectEqual(erased_byte, b);
    }
}

test "wear_fs_backend: sector write/read roundtrip" {
    try resetWearLevel();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.wear_fs_backend_bind(&nor_partition, &be));
    var wr: [sector_bytes]u8 = undefined;
    var rd: [sector_bytes]u8 = @splat(0);
    for (&wr, 0..) |*dst, i| {
        dst.* = @truncate((i + pattern_seed) & erased_byte);
    }
    try std.testing.expectEqual(c.ok, be.write_block.?(be.ctx, probe_sector, 1, &wr));
    try std.testing.expectEqual(c.ok, be.read_block.?(be.ctx, probe_sector, 1, &rd));
    try std.testing.expectEqualSlices(u8, &wr, &rd);
}

test "wear_fs_backend: range guards + injected write fault" {
    try resetWearLevel();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.wear_fs_backend_bind(&nor_partition, &be));
    var buf: [sector_bytes]u8 = @splat(0);
    const raw_read: *const fn (?*anyopaque, u64, u32, ?[*]u8) c.Ra8Err = @ptrCast(be.read_block.?);
    const raw_write: *const fn (?*anyopaque, u64, u32, ?[*]const u8) c.Ra8Err = @ptrCast(be.write_block.?);
    try std.testing.expectEqual(c.null_ptr, raw_read(null, 0, 1, &buf));
    try std.testing.expectEqual(c.null_ptr, raw_read(be.ctx, 0, 1, null));
    try std.testing.expectEqual(c.null_ptr, raw_write(null, 0, 1, &buf));
    try std.testing.expectEqual(c.null_ptr, raw_write(be.ctx, 0, 1, null));
    try std.testing.expectEqual(
        c.out_of_range,
        be.read_block.?(be.ctx, expectedUsableSectors(), 1, &buf),
    );
    try std.testing.expectEqual(
        c.out_of_range,
        be.write_block.?(be.ctx, expectedUsableSectors(), 1, &buf),
    );
    c.nor_fake_ram.failWrites(256);
    defer c.nor_fake_ram.failWrites(0);
    try std.testing.expect(be.write_block.?(be.ctx, probe_sector, 1, &buf) != c.ok);
}

test "wear_fs_backend: full fw_fs FAT roundtrip over ra8_wear_level" {
    try resetWearLevel();
    var be: c.Ra8FsBackend = .{};
    try std.testing.expectEqual(c.ok, c.wear_fs_backend_bind(&nor_partition, &be));

    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.ra8_fs_type_fat12;
    opts.label = "WLFSBE";
    try std.testing.expectEqual(c.ok, c.ra8_fs_format(&be, &opts));

    var mnt: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_mount(&be, &mnt));

    const payload = "fw_fs FAT on ra8_wear_level (host twin of the HIL demos)";
    const len: u32 = payload.len;
    try std.testing.expectEqual(c.ok, c.ra8_fs_write_file(mnt, "/readme.txt", payload.ptr, len));
    try std.testing.expectEqual(c.ok, c.ra8_fs_write_file(mnt, "/scratch.txt", payload.ptr, len));

    seen_count = 0;
    try std.testing.expectEqual(c.ok, c.ra8_fs_listdir(mnt, "/", roundtripListCb, null));
    try std.testing.expect(roundtripSaw("readme.txt"));
    try std.testing.expect(roundtripSaw("scratch.txt"));

    var file: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.ok, c.ra8_fs_open(mnt, "/readme.txt", c.ra8_fs_mode_read, &file));
    var rd: [sector_bytes]u8 = @splat(0);
    var off: u32 = 0;
    while (true) {
        var got: u32 = 0;
        try std.testing.expectEqual(c.ok, c.ra8_fs_read(file, @ptrCast(&rd[off]), read_chunk, &got));
        off += got;
        if (got == 0) break;
    }
    try std.testing.expectEqual(c.ok, c.ra8_fs_close(file));
    try std.testing.expectEqual(len, off);
    try std.testing.expectEqualSlices(u8, payload, rd[0..len]);

    try std.testing.expectEqual(c.ok, c.ra8_fs_unlink(mnt, "/scratch.txt"));
    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.not_found, c.ra8_fs_stat(mnt, "/scratch.txt", &st));

    try std.testing.expectEqual(c.ok, c.ra8_fs_unmount(mnt));
}
