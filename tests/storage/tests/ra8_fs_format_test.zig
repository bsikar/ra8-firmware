//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Format (mkfs) round-trip + MC/DC unit tests for ra8_fs_format().

const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_test_bpb_off_spc: usize = 13;
const k_test_blk_256m: u32 = 524288;
const k_test_blk_4g: u32 = 8388608;
const k_test_blk_12g: u32 = 25165824;
const k_test_blk_24g: u32 = 50331648;
const k_test_blk_128g: u32 = 268435456;
const k_test_blk_512g: u32 = 1073741824;
const k_test_spc_256m: u8 = 1;
const k_test_spc_4g: u8 = 8;
const k_test_spc_12g: u8 = 16;
const k_test_spc_24g: u8 = 32;
const k_test_spc_128g: u8 = 64;

const k_fmt_f16_label_off: usize = 43;
const k_fmt_label_width: usize = 11;
const k_fmt_ascii_space: u8 = 0x20;

fn verifyMountFileCycle(be: *const c.ra8_fs_backend_t, fs_type: c.ra8_fs_type_t) !void {
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(be, &h));
    try std.testing.expectEqual(fs_type, h.?.type);

    var wr: [fmt_fix.k_fmt_payload_bytes]u8 = @splat(0);
    var rd: [fmt_fix.k_fmt_payload_bytes]u8 = @splat(0);
    for (&wr, 0..) |*slot, i| {
        slot.* = @truncate((i * fmt_fix.k_fs_pattern_stride) + fmt_fix.k_fs_pattern_bias);
    }

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "HELLO.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &wr, wr.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "HELLO.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, rd.len, &got));
    try std.testing.expectEqual(@as(u32, fmt_fix.k_fmt_payload_bytes), got);
    try std.testing.expectEqualSlices(u8, &wr, &rd);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    var ctx: fmt_fix.list_ctx_t = std.mem.zeroes(fmt_fix.list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", fmt_fix.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 1), ctx.count);
    const len = std.mem.indexOfScalar(u8, &ctx.last, 0).?;
    try std.testing.expectEqualStrings("HELLO.BIN", ctx.last[0..len]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "HELLO.BIN"));
    ctx.count = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", fmt_fix.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

fn formatMountCycle(blocks: u32, fs_type: c.ra8_fs_type_t, label: ?[*:0]const u8) !void {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(blocks);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = fs_type;
    opts.label = label;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    try verifyMountFileCycle(&fmt_fix.s_backend, fs_type);
}

fn badCap(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    block_count.* = fmt_fix.k_fmt_blocks_fat16;
    block_size.* = fmt_fix.k_fs_block_size_unsupported;
    return c.k_ra8_ok;
}

test "fw_fs format: FAT12 format + mount + file cycle" {
    try formatMountCycle(fmt_fix.k_fmt_blocks_fat12, c.k_ra8_fs_type_fat12, "FAT12VOL");
}

test "fw_fs format: FAT16 format + mount + file cycle" {
    try formatMountCycle(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "FAT16VOL");
}

test "fw_fs format: FAT32 format + mount + file cycle" {
    try formatMountCycle(fmt_fix.k_fmt_blocks_fat32, c.k_ra8_fs_type_fat32, "FAT32VOL");
}

test "fw_fs format: fresh FAT16 root is empty" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = "SCRATCH";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    var ctx: fmt_fix.list_ctx_t = std.mem.zeroes(fmt_fix.list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", fmt_fix.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format MC/DC: (backend||opts) NULL pair" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_format(null, &opts));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_format(&fmt_fix.s_backend, null));
}

test "fw_fs format MC/DC: (write_block||get_capacity) NULL pair" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var no_wr = fmt_fix.s_backend;
    no_wr.write_block = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&no_wr, &opts));

    var no_cap = fmt_fix.s_backend;
    no_cap.get_capacity = null;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&no_cap, &opts));
}

test "fw_fs format MC/DC: type triple" {
    defer fmt_fix.internal_free_volume();
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);

    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    opts.type = c.k_ra8_fs_type_fat12;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat12);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    opts.type = c.k_ra8_fs_type_fat32;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat32);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    opts.type = c.k_ra8_fs_type_exfat;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
}

test "fw_fs format MC/DC: spc guard" {
    defer fmt_fix.internal_free_volume();
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);

    opts.sectors_per_cluster = 1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    opts.sectors_per_cluster = fmt_fix.k_fs_spc_max;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    opts.sectors_per_cluster = 3;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
}

test "fw_fs format MC/DC: (!bps_valid || block_count==0) guard" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var wrong_bs = fmt_fix.s_backend;
    wrong_bs.get_capacity = badCap;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_format(&wrong_bs, &opts));
}

test "fw_fs format MC/DC: count-in-band / capacity guard" {
    defer fmt_fix.internal_free_volume();
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);

    opts.type = c.k_ra8_fs_type_fat16;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    opts.type = c.k_ra8_fs_type_fat16;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_tiny);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    opts.type = c.k_ra8_fs_type_fat32;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_tiny);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
}

test "fw_fs format MC/DC: choose-geometry sweep early-out" {
    defer fmt_fix.internal_free_volume();
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);

    opts.type = c.k_ra8_fs_type_fat32;
    opts.sectors_per_cluster = 0;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat32);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    opts.type = c.k_ra8_fs_type_fat16;
    opts.sectors_per_cluster = 1;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    opts.type = c.k_ra8_fs_type_fat12;
    opts.sectors_per_cluster = 1;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
}

test "fw_fs format MC/DC: label_field (!past_end && NUL)" {
    defer fmt_fix.internal_free_volume();
    const k_no_name = "NO NAME    ";

    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    opts.label = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    try std.testing.expectEqualSlices(
        u8,
        k_no_name,
        fmt_fix.s_disk.bytes[k_fmt_f16_label_off .. k_fmt_f16_label_off + k_fmt_label_width],
    );

    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    opts.label = "AB";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    try std.testing.expectEqual(@as(u8, 'A'), fmt_fix.s_disk.bytes[k_fmt_f16_label_off]);
    try std.testing.expectEqual(@as(u8, 'B'), fmt_fix.s_disk.bytes[k_fmt_f16_label_off + 1]);
    for (2..k_fmt_label_width) |i| {
        try std.testing.expectEqual(k_fmt_ascii_space, fmt_fix.s_disk.bytes[k_fmt_f16_label_off + i]);
    }
}

test "fw_fs format: FAT32 cluster-size table" {
    const blocks = [_]u32{ k_test_blk_256m, k_test_blk_4g, k_test_blk_12g, k_test_blk_24g, k_test_blk_128g };
    const want_spc = [_]u8{ k_test_spc_256m, k_test_spc_4g, k_test_spc_12g, k_test_spc_24g, k_test_spc_128g };
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.sectors_per_cluster = 0;
    opts.label = "BIGCARD";
    for (blocks, want_spc) |blk, spc| {
        fmt_fix.s_sink_blocks = blk;
        @memset(&fmt_fix.s_sink_boot, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_sink_backend, &opts));
        try std.testing.expectEqual(spc, fmt_fix.s_sink_boot[k_test_bpb_off_spc]);
    }
}

test "fw_fs format: FAT32 count over cap rejected" {
    fmt_fix.s_sink_blocks = k_test_blk_512g;
    @memset(&fmt_fix.s_sink_boot, 0);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.sectors_per_cluster = 1;
    opts.label = "TOOBIG";
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_fs_format(&fmt_fix.s_sink_backend, &opts));
}

test "fw_fs format: erase-or-zero clear_region" {
    defer fmt_fix.internal_free_volume();
    defer fmt_fix.s_erase_mode = fmt_fix.k_erase_mode_zero;
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = "ERASEVOL";

    fmt_fix.s_erase_calls = 0;
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat32);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    try std.testing.expectEqual(@as(u32, 0), fmt_fix.s_erase_calls);
    try verifyMountFileCycle(&fmt_fix.s_backend, c.k_ra8_fs_type_fat32);
    fmt_fix.internal_free_volume();

    for ([_]fmt_fix.erase_mode_t{ fmt_fix.k_erase_mode_zero, fmt_fix.k_erase_mode_unsupported, fmt_fix.k_erase_mode_error }) |mode| {
        fmt_fix.s_erase_mode = mode;
        fmt_fix.s_erase_calls = 0;
        fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat32);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend_erase, &opts));
        try std.testing.expectEqual(@as(u32, 1), fmt_fix.s_erase_calls);
        try verifyMountFileCycle(&fmt_fix.s_backend_erase, c.k_ra8_fs_type_fat32);
        fmt_fix.internal_free_volume();
    }
}
