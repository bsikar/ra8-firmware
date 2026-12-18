//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT directory error arms, MC/DC vectors, and structural scanner control.

const std = @import("std");
const c = @import("storage_test_compat");
const mut_util = @import("fs_fat_exfat_mutate_test_util.zig").forC(c);
const list_util = @import("fs_exfat_dir_listing_test_util.zig").forC(c);
const dir_util = @import("fs_exfat_dir_test_util.zig").forC(c);

const k_dcov_payload: u32 = 256;
const k_dcov_seed: u8 = 0x5A;
const k_dcov_set_entries: u32 = 3;
const k_dcov_over_cap: usize = 65;
const k_dcov_path_depth: usize = 32;
const k_dcov_one: u32 = 1;
const k_dcov_none: u32 = 0;
const k_dcov_two: u32 = 2;
const k_dcov_remnant: u8 = 0x05;
const k_dcov_wr_zero: i32 = 0;
const k_dcov_wr_after_9: i32 = 9;
const k_dcov_path_cap: usize = 160;
const k_dcov_rd_sweep: u32 = 8;
const k_dcov_wr_at_mark: i32 = 8;

fn mountFixture() !?*c.ra8_fs_mount_t {
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&mut_util.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);
    return h;
}

fn writeSmall(h: ?*c.ra8_fs_mount_t, path: [*c]const u8) !void {
    const buf: [k_dcov_payload]u8 = @splat(k_dcov_seed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, path, &buf, buf.len));
}

fn buildTwoClusterDir(h: *const c.ra8_fs_mount_t, tail_type: u8) !void {
    const cbytes: u32 = h.sectors_per_cluster * @as(u32, mut_util.k_mut_block_size);
    const len: u32 = cbytes * k_dcov_two;
    const buf = try std.testing.allocator.alloc(u8, len);
    defer std.testing.allocator.free(buf);
    @memset(buf, 0);
    var off: u32 = 0;
    while (off < cbytes) : (off += @intCast(mut_util.k_mut_entry_bytes)) {
        buf[off] = k_dcov_remnant;
    }
    off = cbytes;
    while (off < len) : (off += @intCast(mut_util.k_mut_entry_bytes)) {
        buf[off] = tail_type;
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(@constCast(h), "/BIG", buf.ptr, len));
    mut_util.internal_mark_first_file_as_directory(h);
}

test "exfat dirs cov: the scanner catches a hand-orphaned entry set" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
    try writeSmall(h, "/D/F.BIN");

    var msg: [dir_util.k_chk_msg_cap]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, @intCast(k_dcov_one)), dir_util.internal_exfat_scan(h, &msg, msg.len));

    const file_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_file0_idx));
    mut_util.s_disk.bytes[file_off] &= ~@as(u8, @intCast(dir_util.k_chk_inuse_bit));

    try std.testing.expectEqual(@as(u8, @intCast(k_dcov_none)), dir_util.internal_exfat_scan(h, &msg, msg.len));
    const prefix = "a cluster is marked used";
    try std.testing.expectEqualStrings(prefix, msg[0..prefix.len]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: mkdir argument refusals" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const before = mut_util.internal_alloc_bitmap_used(h);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(h, "/"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(h, ""));

    var over: [k_dcov_over_cap + 2]u8 = @splat(0);
    over[0] = '/';
    @memset(over[1 .. 1 + k_dcov_over_cap], 'X');
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(h, @ptrCast(&over)));

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mkdir(h, "/NOPE/CHILD"));
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "mkdir_argument_refusals");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: a file is not a directory, and depth is bounded" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try writeSmall(h, "/PLAIN.BIN");
    var mctx = std.mem.zeroes(mut_util.mut_list_ctx_t);
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(h, "/PLAIN.BIN/CHILD"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rmdir(h, "/PLAIN.BIN/CHILD"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_listdir(h, "/PLAIN.BIN", mut_util.internal_count_cb, &mctx));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_stat(h, "/PLAIN.BIN/CHILD", &st));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_unlink(h, "/PLAIN.BIN/CHILD"));

    var deep: [k_dcov_path_cap]u8 = @splat(0);
    var at: usize = 0;
    for (0..k_dcov_path_depth) |_| {
        deep[at] = '/';
        at += 1;
        deep[at] = 'a';
        at += 1;
        deep[at] = 0;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, @ptrCast(&deep)));
    }
    deep[at] = '/';
    at += 1;
    deep[at] = 'b';
    at += 1;
    deep[at] = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(h, @ptrCast(&deep)));

    dir_util.internal_exfat_verify(h, "resolution_refusals");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: rmdir refusals" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rmdir(h, "/"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_rmdir(h, "/GONE"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/BROKEN"));
    const before = mut_util.internal_alloc_bitmap_used(h);
    const strm_off = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_strm0_idx));
    mut_util.internal_disk_set_u32le(strm_off + @as(u32, mut_util.k_mut_strm_off_clus), 0);

    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_fs_rmdir(h, "/BROKEN"));
    try std.testing.expectEqual(c.k_ra8_err_protocol_error, c.ra8_fs_mkdir(h, "/BROKEN/CHILD"));
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: rename refuses the volume root" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try writeSmall(h, "/A.BIN");
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rename(h, "/A.BIN", "/"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_rename(h, "/", "/B.BIN"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_unlink(h, "/"));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "/A.BIN", &st));

    dir_util.internal_exfat_verify(h, "rename_refusals");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: a failed mkdir leaks no cluster" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const before = mut_util.internal_alloc_bitmap_used(h);
    var st = std.mem.zeroes(c.ra8_fs_stat_t);

    mut_util.s_mut_wr_fail_in = k_dcov_wr_zero;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mkdir(h, "/EARLY"));
    mut_util.s_mut_wr_fail_in = mut_util.k_mut_fault_never;
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/EARLY", &st));
    dir_util.internal_exfat_verify(h, "mkdir_rollback_early");

    mut_util.s_mut_wr_fail_in = k_dcov_wr_after_9;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mkdir(h, "/LATE"));
    mut_util.s_mut_wr_fail_in = mut_util.k_mut_fault_never;
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/LATE", &st));

    dir_util.internal_exfat_verify(h, "mkdir_rollback_late");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: a read failure during mkdir propagates" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const before = mut_util.internal_alloc_bitmap_used(h);

    mut_util.s_mut_rd_fail_in = k_dcov_wr_zero;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mkdir(h, "/X"));
    mut_util.s_mut_rd_fail_in = mut_util.k_mut_fault_never;

    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));
    dir_util.internal_exfat_verify(h, "mkdir_read_failure");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: a directory grows past one cluster via mkdir" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/FULL"));
    const fits = dir_util.internal_entries_per_cluster(h) / k_dcov_set_entries;
    const total = fits + k_dcov_two;
    for (0..total) |i| {
        var path_buf: [k_dcov_path_cap]u8 = undefined;
        const path = try std.fmt.bufPrint(&path_buf, "/FULL/D{d}\x00", .{i});
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, @ptrCast(path.ptr)));
    }

    var counted = std.mem.zeroes(mut_util.mut_list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/FULL", mut_util.internal_count_cb, &counted));
    try std.testing.expectEqual(total, counted.count);

    dir_util.internal_exfat_verify(h, "mkdir_grows_a_directory");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: a contiguous run walks into its second cluster" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);

    try buildTwoClusterDir(h.?, @intCast(dir_util.k_chk_type_eod));
    try std.testing.expectEqual(baseline + k_dcov_two, mut_util.internal_alloc_bitmap_used(h));

    var counted = std.mem.zeroes(mut_util.mut_list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/BIG", mut_util.internal_count_cb, &counted));
    try std.testing.expectEqual(k_dcov_none, counted.count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/BIG"));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "contiguous_run_second_cluster");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: a run that ends without a marker is empty" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const baseline = mut_util.internal_alloc_bitmap_used(h);

    try buildTwoClusterDir(h.?, k_dcov_remnant);

    var counted = std.mem.zeroes(mut_util.mut_list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/BIG", mut_util.internal_count_cb, &counted));
    try std.testing.expectEqual(k_dcov_none, counted.count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rmdir(h, "/BIG"));
    try std.testing.expectEqual(baseline, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "rmdir_run_to_its_end");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: trailing and doubled slashes resolve" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
    try writeSmall(h, "/D/F.BIN");

    var plain = std.mem.zeroes(list_util.name_ctx_t);
    var slash = std.mem.zeroes(list_util.name_ctx_t);
    try std.testing.expectEqual(k_dcov_one, list_util.internal_list_names(h, "/D", &plain));
    try std.testing.expectEqual(k_dcov_one, list_util.internal_list_names(h, "/D/", &slash));
    try std.testing.expectEqualStrings(std.mem.sliceTo(&plain.names[0], 0), std.mem.sliceTo(&slash.names[0], 0));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(h, "/D/"));

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "//D//F.BIN", &st));
    try std.testing.expect(!st.is_directory);

    dir_util.internal_exfat_verify(h, "trailing_slash_names_the_directory");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: resolution edges" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_open(h, "/", c.k_ra8_fs_mode_read, &f));
    var mctx = std.mem.zeroes(mut_util.mut_list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_listdir(h, "/NOPE/SUB", mut_util.internal_count_cb, &mctx));

    var over: [k_dcov_path_cap]u8 = @splat(0);
    over[0] = '/';
    @memset(over[1 .. 1 + k_dcov_over_cap], 'X');
    over[1 + k_dcov_over_cap] = '/';
    over[2 + k_dcov_over_cap] = 'C';
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(h, @ptrCast(&over)));

    dir_util.internal_exfat_verify(h, "lookup_and_resolve_edges");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: a read fault during rmdir costs nothing" {
    for (0..k_dcov_rd_sweep) |n| {
        defer mut_util.internal_free_volume();
        mut_util.internal_build_exfat_volume();
        const h = try mountFixture();
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
        const before = mut_util.internal_alloc_bitmap_used(h);

        mut_util.s_mut_rd_fail_in = @intCast(n);
        try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_rmdir(h, "/D"));
        mut_util.s_mut_rd_fail_in = mut_util.k_mut_fault_never;

        var st = std.mem.zeroes(c.ra8_fs_stat_t);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "/D", &st));
        try std.testing.expect(st.is_directory);
        try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));
        dir_util.internal_exfat_check(h, "rmdir_read_fault_sweep");

        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    }
}

test "exfat dirs cov: a write fault during rmdir frees nothing" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(h, "/D"));
    const before = mut_util.internal_alloc_bitmap_used(h);

    mut_util.s_mut_wr_fail_in = k_dcov_wr_zero;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_rmdir(h, "/D"));
    mut_util.s_mut_wr_fail_in = mut_util.k_mut_fault_never;

    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(h, "/D", &st));
    try std.testing.expect(st.is_directory);
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));

    dir_util.internal_exfat_verify(h, "rmdir_write_fault");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "exfat dirs cov: mkdir allocation failures" {
    defer mut_util.internal_free_volume();
    mut_util.internal_build_exfat_volume();
    const h = try mountFixture();
    const before = mut_util.internal_alloc_bitmap_used(h);

    mut_util.s_mut_wr_fail_in = k_dcov_wr_at_mark;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mkdir(h, "/MARK"));
    mut_util.s_mut_wr_fail_in = mut_util.k_mut_fault_never;
    try std.testing.expectEqual(before, mut_util.internal_alloc_bitmap_used(h));
    var st = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(h, "/MARK", &st));
    dir_util.internal_exfat_verify(h, "mkdir_bitmap_mark_failure");

    const bmp_entry = mut_util.internal_root_byte(h, @intCast(mut_util.k_mut_root_bitmap_idx));
    mut_util.s_disk.bytes[bmp_entry] = @intCast(mut_util.k_mut_type_bogus);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mkdir(h, "/NOBMP"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
