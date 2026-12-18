//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_fs_truncate on FAT12/16/32: shrink, grow-with-zero-fill, to-zero.

const std = @import("std");
const c = @import("storage_test_compat");

const k_ftr_block_size: u32 = 512;
const k_ftr_blocks_fat32: u32 = 73728;
const k_ftr_blocks_fat16: u32 = 8192;
const k_ftr_bytes_per_sector: u32 = 512;
const k_ftr_poison: u8 = 0xC7;
const k_ftr_prefix: u32 = 300;
const k_ftr_seed: u32 = 0x5A;
const k_ftr_stride: u32 = 7;
const k_ftr_dump_cap: usize = 512;
const k_ftr_fat_entry_bytes: u32 = 4;
const k_ftr_tiny_old: u32 = 100;
const k_ftr_tiny_new: u32 = 400;
const k_ftr_tail_odd: u32 = 7;

const FtrDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var s_disk: FtrDisk = .{};

fn ftrRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *const FtrDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_ftr_block_size);
    const len: usize = @intCast(count * k_ftr_block_size);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn ftrWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *FtrDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_ftr_block_size);
    const len: usize = @intCast(count * k_ftr_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn ftrCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *const FtrDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_ftr_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = ftrRead,
    .write_block = ftrWrite,
    .get_capacity = ftrCapacity,
    .ctx = &s_disk,
};

fn byteAt(pos: u32) u8 {
    return @truncate((pos * k_ftr_stride) + k_ftr_seed);
}

fn freeVolume() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn buildFatVolume(blocks: u32, fs_type: c.ra8_fs_type_t) !void {
    freeVolume();
    const total: usize = @as(usize, blocks) * @as(usize, k_ftr_block_size);
    const buf = try std.testing.allocator.alloc(u8, total);
    @memset(buf, k_ftr_poison);
    s_disk.bytes = buf;
    s_disk.block_count = blocks;
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = fs_type;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
}

fn dumpImage(tag: []const u8) !void {
    const dir_ptr = std.c.getenv("RA8_FAT_DUMP_DIR") orelse return;
    const disk = s_disk.bytes orelse return;
    var path_buf: [k_ftr_dump_cap]u8 = @splat(0);
    const s = try std.fmt.bufPrint(&path_buf, "{s}/{s}.img", .{ std.mem.span(dir_ptr), tag });
    path_buf[s.len] = 0;
    const fp = std.c.fopen(path_buf[0..s.len :0].ptr, "wb") orelse return error.DumpOpenFailed;
    defer _ = std.c.fclose(fp);
    const written = std.c.fwrite(disk.ptr, 1, disk.len, fp);
    try std.testing.expectEqual(disk.len, written);
}

fn cbytesOf(h: *const c.ra8_fs_mount_t) u32 {
    return h.sectors_per_cluster * k_ftr_bytes_per_sector;
}

fn freeClusters(h: *c.ra8_fs_mount_t) !u32 {
    var sp: c.ra8_fs_space_t = std.mem.zeroes(c.ra8_fs_space_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_free_space(h, &sp));
    return sp.free_clusters;
}

fn writeFile(h: *c.ra8_fs_mount_t, name: [*c]const u8, len: u32) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_write, &f));
    var buf: [k_ftr_block_size]u8 = @splat(0);
    var done: u32 = 0;
    while (done < len) {
        const n = @min(len - done, k_ftr_block_size);
        for (0..n) |i| {
            buf[i] = byteAt(done + @as(u32, @intCast(i)));
        }
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &buf, n));
        done += n;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn expectPatternThenZero(h: *c.ra8_fs_mount_t, name: [*c]const u8, total: u32, pat_end: u32) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_read, &f));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, total), size);
    var buf: [k_ftr_block_size]u8 = @splat(0);
    var pos: u32 = 0;
    while (pos < total) {
        const want = @min(total - pos, k_ftr_block_size);
        var got: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &buf, want, &got));
        try std.testing.expectEqual(want, got);
        for (0..got) |i| {
            const file_pos = pos + @as(u32, @intCast(i));
            const exp: u8 = if (file_pos < pat_end) byteAt(file_pos) else 0;
            try std.testing.expectEqual(exp, buf[i]);
        }
        pos += got;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn truncateNamed(h: *c.ra8_fs_mount_t, name: [*c]const u8, size: u32) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, size));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "fat truncate: shrink keeps the prefix, frees the tail" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h.?);
    const base = try freeClusters(h.?);
    const old_len = 3 * cb;
    const new_len = cb + (cb / 2);
    try writeFile(h.?, "SHRINK.BIN", old_len);
    try std.testing.expectEqual(base - 3, try freeClusters(h.?));

    try truncateNamed(h.?, "SHRINK.BIN", new_len);
    try std.testing.expectEqual(base - 2, try freeClusters(h.?));
    try expectPatternThenZero(h.?, "SHRINK.BIN", new_len, new_len);
    try dumpImage("fat_shrink_keeps_prefix");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try expectPatternThenZero(h.?, "SHRINK.BIN", new_len, new_len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: shrink to zero frees the whole chain" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h.?);
    const base = try freeClusters(h.?);
    try writeFile(h.?, "ZERO.BIN", 2 * cb);
    try std.testing.expectEqual(base - 2, try freeClusters(h.?));

    try truncateNamed(h.?, "ZERO.BIN", 0);
    try std.testing.expectEqual(base, try freeClusters(h.?));
    try expectPatternThenZero(h.?, "ZERO.BIN", 0, 0);
    try dumpImage("fat_shrink_to_zero");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try expectPatternThenZero(h.?, "ZERO.BIN", 0, 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: grow zero-fills the gap on disk" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h.?);
    const base = try freeClusters(h.?);
    const new_len = (2 * cb) + (cb / 2);
    try writeFile(h.?, "GROW.BIN", k_ftr_prefix);
    try std.testing.expectEqual(base - 1, try freeClusters(h.?));

    try truncateNamed(h.?, "GROW.BIN", new_len);
    try std.testing.expectEqual(base - 3, try freeClusters(h.?));
    try expectPatternThenZero(h.?, "GROW.BIN", new_len, k_ftr_prefix);
    try dumpImage("fat_grow_zero_fills");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try expectPatternThenZero(h.?, "GROW.BIN", new_len, k_ftr_prefix);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: grow inside one sector zero-fills only the gap" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try writeFile(h.?, "TINY.BIN", k_ftr_tiny_old);
    try truncateNamed(h.?, "TINY.BIN", k_ftr_tiny_new);
    try expectPatternThenZero(h.?, "TINY.BIN", k_ftr_tiny_new, k_ftr_tiny_old);
    try dumpImage("fat_grow_within_sector");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: grow from an empty file zero-fills" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h.?);
    const new_len = cb + 1;

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "EMPTY.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, new_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try expectPatternThenZero(h.?, "EMPTY.BIN", new_len, 0);
    try dumpImage("fat_grow_from_empty");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: grow and shrink across a FAT-sector boundary" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h.?);
    const per_fat_sec = k_ftr_bytes_per_sector / k_ftr_fat_entry_bytes;
    const span_clusters = per_fat_sec + 4;
    const base = try freeClusters(h.?);
    const big = span_clusters * cb;

    try writeFile(h.?, "BND.BIN", k_ftr_prefix);
    try truncateNamed(h.?, "BND.BIN", big);
    try std.testing.expectEqual(base - span_clusters, try freeClusters(h.?));
    try expectPatternThenZero(h.?, "BND.BIN", big, k_ftr_prefix);
    try dumpImage("fat_boundary_grow");

    try truncateNamed(h.?, "BND.BIN", cb);
    try std.testing.expectEqual(base - 1, try freeClusters(h.?));
    try expectPatternThenZero(h.?, "BND.BIN", cb, k_ftr_prefix);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: offset stays on grow, clamps on shrink" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h.?);
    try writeFile(h.?, "OFF.BIN", 3 * cb);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "OFF.BIN", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_seek(f, cb + 10));
    var off: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, @as(u64, 5) * cb));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &off));
    try std.testing.expectEqual(@as(u64, cb + 10), off);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_truncate(f, cb / 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_tell(f, &off));
    try std.testing.expectEqual(@as(u64, cb / 2), off);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: refuses null, closed, and read-only handles" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat32, c.k_ra8_fs_type_fat32);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const cb = cbytesOf(h.?);
    try writeFile(h.?, "RO.BIN", cb);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_truncate(null, 0));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RO.BIN", c.k_ra8_fs_mode_append, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_truncate(f, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "RO.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_truncate(f, 0));
    var size: u64 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_size(f, &size));
    try std.testing.expectEqual(@as(u64, cb), size);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fat truncate: shrink and grow on a FAT16 volume" {
    defer freeVolume();
    try buildFatVolume(k_ftr_blocks_fat16, c.k_ra8_fs_type_fat16);
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, h.?.type);
    const cb = cbytesOf(h.?);
    try writeFile(h.?, "F16.BIN", 3 * cb);
    try truncateNamed(h.?, "F16.BIN", cb);
    try expectPatternThenZero(h.?, "F16.BIN", cb, cb);
    try truncateNamed(h.?, "F16.BIN", (2 * cb) + k_ftr_tail_odd);
    try expectPatternThenZero(h.?, "F16.BIN", (2 * cb) + k_ftr_tail_odd, cb);
    try dumpImage("fat16_shrink_grow");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
