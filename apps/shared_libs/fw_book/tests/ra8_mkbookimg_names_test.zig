// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/shared_libs/fw_book/tests/src/test_ra8_mkbookimg_names.c`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_fs = @import("fw_fs");

const ra8_err_t = fw_core.err.ra8_err_t;
const k_ra8_ok = fw_core.err.k_ra8_ok;
const k_ra8_err_out_of_range = fw_core.err.k_ra8_err_out_of_range;

const k_mkbookimg_name_cap: usize = 256;

const FsFormatOpts = extern struct {
    type: u8 = 0,
    label: ?[*:0]const u8 = null,
    sectors_per_cluster: u8 = 0,
};

extern fn ra8_fs_format(backend: ?*const fw_fs.Backend, opts: ?*const FsFormatOpts) callconv(.c) ra8_err_t;

fn mkbookimgDestName(path_opt: ?[*:0]const u8, out_opt: ?[*]u8, cap: usize) bool {
    const path = path_opt orelse return false;
    const out = out_opt orelse return false;
    if (cap == 0) return false;
    const slice = std.mem.span(path);
    const start = if (std.mem.lastIndexOfScalar(u8, slice, '/')) |idx| idx + 1 else 0;
    const base = slice[start..];
    if (base.len == 0 or base.len >= cap) return false;
    @memcpy(out[0..base.len], base);
    out[base.len] = 0;
    return true;
}

fn testLogSink(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = ctx;
    _ = byte;
}

const k_disk_block_size: u32 = 512;
const k_disk_blocks: u32 = 131072;
const k_readback_cap: usize = 64;

const MemDisk = struct {
    bytes: ?[*]u8,
    block_count: u32,
};

var s_disk: MemDisk = .{ .bytes = null, .block_count = 0 };
var s_disk_bytes: [k_disk_blocks * k_disk_block_size]u8 = @splat(0);

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx));
    if (lba > disk.block_count or @as(u64, count) > (disk.block_count - lba)) {
        return k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..len], disk.bytes.?[off..][0..len]);
    return k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx));
    if (lba > disk.block_count or @as(u64, count) > (disk.block_count - lba)) {
        return k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(disk.bytes.?[off..][0..len], buf[0..len]);
    return k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx));
    block_count.* = disk.block_count;
    block_size.* = k_disk_block_size;
    return k_ra8_ok;
}

const s_backend: fw_fs.Backend = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

fn freshVolume() !*fw_fs.Mount {
    @memset(&s_disk_bytes, 0);
    s_disk.block_count = k_disk_blocks;
    s_disk.bytes = &s_disk_bytes;

    var opts = std.mem.zeroes(FsFormatOpts);
    opts.type = fw_fs.fs_type_fat32;
    opts.label = "RABOOKS";
    try std.testing.expectEqual(k_ra8_ok, ra8_fs_format(&s_backend, &opts));

    var mount: ?*fw_fs.Mount = null;
    try std.testing.expectEqual(k_ra8_ok, fw_fs.abi.ra8_fs_mount(&s_backend, &mount));
    return mount.?;
}

fn teardown(mount: *fw_fs.Mount) !void {
    try std.testing.expectEqual(k_ra8_ok, fw_fs.abi.ra8_fs_unmount(mount));
    s_disk.bytes = null;
}

fn assertNameRoundtrips(mount: *fw_fs.Mount, name: [*:0]const u8, body: []const u8) !void {
    const len: u32 = @intCast(body.len);
    try std.testing.expectEqual(k_ra8_ok, fw_fs.abi.ra8_fs_write_file(mount, name, body.ptr, len));

    var file: ?*fw_fs.File = null;
    try std.testing.expectEqual(k_ra8_ok, fw_fs.abi.ra8_fs_open(mount, name, fw_fs.mode_read, &file));
    var size: u64 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_fs.abi.ra8_fs_size(file, &size));
    try std.testing.expectEqual(@as(u64, len), size);

    var got_buf: [k_readback_cap]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(k_ra8_ok, fw_fs.abi.ra8_fs_read(file, &got_buf, got_buf.len, &got));
    try std.testing.expectEqual(len, got);
    try std.testing.expectEqualSlices(u8, body, got_buf[0..got]);
    try std.testing.expectEqual(k_ra8_ok, fw_fs.abi.ra8_fs_close(file));
}

test "mkbookimg: destination name = source basename" {
    fw_core.log.setByteSink(@ptrCast(&testLogSink), null);
    var name: [k_mkbookimg_name_cap]u8 = @splat(0);

    try std.testing.expect(mkbookimgDestName("Meditations.rabook", &name, name.len));
    try std.testing.expectEqualStrings("Meditations.rabook", std.mem.sliceTo(&name, 0));

    try std.testing.expect(mkbookimgDestName("content/library/Pride and Prejudice.epub", &name, name.len));
    try std.testing.expectEqualStrings("Pride and Prejudice.epub", std.mem.sliceTo(&name, 0));

    try std.testing.expect(mkbookimgDestName("plain.rabook", &name, name.len));
    try std.testing.expectEqualStrings("plain.rabook", std.mem.sliceTo(&name, 0));

    try std.testing.expect(!mkbookimgDestName("dir/", &name, name.len));
    try std.testing.expect(!mkbookimgDestName("", &name, name.len));
    try std.testing.expect(!mkbookimgDestName(null, &name, name.len));
    try std.testing.expect(!mkbookimgDestName("ok.rabook", null, name.len));
    try std.testing.expect(!mkbookimgDestName("ok.rabook", &name, 0));
    try std.testing.expect(!mkbookimgDestName("Meditations.rabook", &name, 4));
}

test "mkbookimg: long book names round-trip through a mount" {
    fw_core.log.setByteSink(@ptrCast(&testLogSink), null);
    const mount = try freshVolume();

    var name_a: [k_mkbookimg_name_cap]u8 = @splat(0);
    var name_b: [k_mkbookimg_name_cap]u8 = @splat(0);
    try std.testing.expect(mkbookimgDestName("out/Pride and Prejudice.epub", &name_a, name_a.len));
    try std.testing.expect(mkbookimgDestName("Meditations.rabook", &name_b, name_b.len));
    try assertNameRoundtrips(mount, @ptrCast(&name_a), "epub-body-a");
    try assertNameRoundtrips(mount, @ptrCast(&name_b), "RABOOK1-body-b");
    try assertNameRoundtrips(mount, "BOOK01.RBK", "legacy-8.3-body");

    try teardown(mount);
}
