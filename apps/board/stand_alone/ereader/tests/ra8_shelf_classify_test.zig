// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/board/stand_alone/ereader/tests/src/test_ra8_shelf_classify.c`.

const std = @import("std");
const c = @import("ereader_test_abi.zig");
const sh = @import("sh_classify");

fn testLogSink(_: ?*anyopaque, _: u8) callconv(.c) void {}

const k_disk_block_size: u32 = 512;
const k_disk_blocks: u32 = 8192;

const MemDisk = struct {
    bytes: ?[*]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};
var s_disk_bytes: [@as(usize, k_disk_blocks) * @as(usize, k_disk_block_size)]u8 = @splat(0);

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf_opt: ?[*]u8) callconv(.c) c.ra8_err_t {
    const buf = buf_opt orelse return c.k_ra8_err_null_ptr;
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + @as(u64, count) > @as(u64, disk.block_count)) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(lba * @as(u64, k_disk_block_size));
    const n: usize = @as(usize, count) * @as(usize, k_disk_block_size);
    @memcpy(buf[0..n], disk.bytes.?[off..][0..n]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf_opt: ?[*]const u8) callconv(.c) c.ra8_err_t {
    const buf = buf_opt orelse return c.k_ra8_err_null_ptr;
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + @as(u64, count) > @as(u64, disk.block_count)) {
        return c.k_ra8_err_out_of_range;
    }
    const off: usize = @intCast(lba * @as(u64, k_disk_block_size));
    const n: usize = @as(usize, count) * @as(usize, k_disk_block_size);
    @memcpy(disk.bytes.?[off..][0..n], buf[0..n]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count_opt: ?*u64, block_size_opt: ?*u32) callconv(.c) c.ra8_err_t {
    const disk: *MemDisk = @ptrCast(@alignCast(ctx.?));
    const block_count = block_count_opt orelse return c.k_ra8_err_null_ptr;
    const block_size = block_size_opt orelse return c.k_ra8_err_null_ptr;
    block_count.* = disk.block_count;
    block_size.* = k_disk_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

fn freshVolume() !*c.ra8_fs_mount_t {
    s_disk_bytes = @splat(0);
    s_disk.block_count = k_disk_blocks;
    s_disk.bytes = &s_disk_bytes;

    var opts: c.ra8_fs_format_opts_t = .{};
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "SHELF";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));

    var mount: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &mount));
    return mount.?;
}

fn teardown(mount: *c.ra8_fs_mount_t) !void {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    s_disk.bytes = null;
}

const k_scan_max: usize = 16;
const k_scan_name: usize = 128;

const ShcScan = struct {
    name: [k_scan_max][k_scan_name]u8 = @splat(@splat(0)),
    fmt: [k_scan_max]sh.sh_book_fmt_t = @splat(0),
    count: u32 = 0,
};

fn shcScanCb(name_opt: ?[*:0]const u8, attr: u8, _: u64, ctx: ?*anyopaque) callconv(.c) void {
    const name = name_opt orelse return;
    const sc: *ShcScan = @ptrCast(@alignCast(ctx.?));
    const skip: u8 = @intCast(c.k_ra8_fs_attr_directory | c.k_ra8_fs_attr_volume_id);
    var fmt: sh.sh_book_fmt_t = sh.k_sh_fmt_rabook;
    const name_slice = std.mem.span(name);
    if ((attr & skip) != 0 or !sh.sh_book_classify(name, &fmt) or
        name_slice.len >= k_scan_name or sc.count >= k_scan_max)
    {
        return;
    }
    @memcpy(sc.name[sc.count][0..name_slice.len], name_slice);
    sc.name[sc.count][name_slice.len] = 0;
    sc.fmt[sc.count] = fmt;
    sc.count += 1;
}

fn shcFind(sc: *const ShcScan, want: []const u8) i32 {
    for (0..sc.count) |i| {
        const entry = std.mem.sliceTo(&sc.name[i], 0);
        if (std.mem.eql(u8, entry, want)) {
            return @intCast(i);
        }
    }
    return -1;
}

fn putFile(mount: *c.ra8_fs_mount_t, name: [*:0]const u8, body: []const u8) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_write_file(mount, name, body.ptr, @intCast(body.len)),
    );
}

test "shelf: classify long + legacy + comic extensions" {
    c.ra8_log_set_byte_sink(testLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    var fmt: sh.sh_book_fmt_t = sh.k_sh_fmt_epub;

    // Long forms the tools now write.
    try std.testing.expect(sh.sh_book_classify("Meditations.rabook", &fmt) and fmt == sh.k_sh_fmt_rabook);
    try std.testing.expect(sh.sh_book_classify("Pride and Prejudice.epub", &fmt) and fmt == sh.k_sh_fmt_epub);

    // Legacy 8.3 truncations still resolve (case-insensitive vs upper-cased 8.3).
    try std.testing.expect(sh.sh_book_classify("BOOK01.RBK", &fmt) and fmt == sh.k_sh_fmt_rabook);
    try std.testing.expect(sh.sh_book_classify("BOOK01.EPB", &fmt) and fmt == sh.k_sh_fmt_epub);

    // Comics -- never truncated (already 3-char), both cases.
    try std.testing.expect(sh.sh_book_classify("Akira.cbz", &fmt) and fmt == sh.k_sh_fmt_cbz);
    try std.testing.expect(sh.sh_book_classify("SERIES.CBR", &fmt) and fmt == sh.k_sh_fmt_cbr);
    try std.testing.expect(sh.sh_book_classify("tape.cbt", &fmt) and fmt == sh.k_sh_fmt_cbt);

    // Non-books and edge cases are rejected.
    try std.testing.expect(!sh.sh_book_classify("README.txt", &fmt));
    try std.testing.expect(!sh.sh_book_classify(".rabook", &fmt)); // extension only, no stem
    try std.testing.expect(!sh.sh_book_classify("rabook", &fmt)); // no dot
}

test "shelf: long book names discovered + openable through a mount" {
    c.ra8_log_set_byte_sink(testLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    const mount = try freshVolume();

    try putFile(mount, "Meditations.rabook", "RABOOK1-body-a");
    try putFile(mount, "Pride and Prejudice.epub", "epub-body-b");
    try putFile(mount, "BOOK01.RBK", "legacy-body-c"); // pre-long-name card content
    try putFile(mount, "notes.txt", "not-a-book"); // must be skipped

    var sc: ShcScan = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", shcScanCb, &sc));

    // Exactly the three books were classified; the .txt was skipped.
    try std.testing.expectEqual(@as(u32, 3), sc.count);
    try std.testing.expect(shcFind(&sc, "notes.txt") < 0);

    const i_rab = shcFind(&sc, "Meditations.rabook");
    const i_epb = shcFind(&sc, "Pride and Prejudice.epub");
    const i_leg = shcFind(&sc, "BOOK01.RBK");
    try std.testing.expect(i_rab >= 0);
    try std.testing.expect(i_epb >= 0);
    try std.testing.expect(i_leg >= 0);
    try std.testing.expectEqual(sh.k_sh_fmt_rabook, sc.fmt[@intCast(i_rab)]);
    try std.testing.expectEqual(sh.k_sh_fmt_epub, sc.fmt[@intCast(i_epb)]);
    try std.testing.expectEqual(sh.k_sh_fmt_rabook, sc.fmt[@intCast(i_leg)]);

    // Every discovered name opens -- the discovery name is the on-card name.
    for (0..sc.count) |i| {
        var file: ?*c.ra8_fs_file_t = null;
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_fs_open(mount, @ptrCast(&sc.name[i]), c.k_ra8_fs_mode_read, &file),
        );
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(file));
    }

    try teardown(mount);
}
