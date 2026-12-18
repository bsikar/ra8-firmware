//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exFAT formatter tests: format, partition table, up-case, mount.

const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_mbr_pe_type_off: usize = 450;
const k_mbr_pe_lba_off: usize = 454;
const k_mbr_sig_lo_off: usize = 510;
const k_mbr_sig_hi_off: usize = 511;
const k_mbr_type_exfat: u8 = 0x07;
const k_mbr_sig_lo_val: u8 = 0x55;
const k_mbr_sig_hi_val: u8 = 0xAA;
const k_vbr_partoff_off: usize = 64;
const k_vbr_vollen_off: usize = 72;
const k_vbr_fsname_off: usize = 3;
const k_exfat_small_blk: u32 = 131072;
const k_exfat_toosmall_blk: u32 = 66048;

fn diskRd32(byte_off: usize) u32 {
    const p = fmt_fix.s_disk.bytes + byte_off;
    return @as(u32, p[0]) |
        (@as(u32, p[1]) << 8) |
        (@as(u32, p[2]) << 16) |
        (@as(u32, p[3]) << 24);
}

fn upcaseFailWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    if (count >= 1 and buf[0] == 0x00 and buf[1] == 0x00 and buf[2] == 0x01 and buf[3] == 0x00) {
        return c.k_ra8_err_hw_error;
    }
    return fmt_fix.internal_mem_write(ctx, lba, count, buf);
}

const s_backend_upcase_fail: c.ra8_fs_backend_t = .{
    .read_block = fmt_fix.internal_mem_read,
    .write_block = upcaseFailWrite,
    .get_capacity = fmt_fix.internal_mem_capacity,
    .ctx = &fmt_fix.s_disk,
};

test "fw_fs format: exFAT format + mount + empty root" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_exfat);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "RAEXFAT";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);

    var ctx: fmt_fix.list_ctx_t = std.mem.zeroes(fmt_fix.list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", fmt_fix.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format: exFAT SectorsPerClusterShift tiers" {
    const blocks = [_]u32{ fmt_fix.k_exfat_blk_64m, fmt_fix.k_exfat_blk_1g, fmt_fix.k_exfat_blk_64g, fmt_fix.k_exfat_blk_512g };
    const want = [_]u8{ fmt_fix.k_exfat_spc_64m, fmt_fix.k_exfat_spc_1g, fmt_fix.k_exfat_spc_64g, fmt_fix.k_exfat_spc_512g };
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "TIER";
    for (blocks, want) |blk, w| {
        fmt_fix.s_sink_blocks = blk;
        @memset(&fmt_fix.s_sink_vbr, 0);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_sink_backend, &opts));
        try std.testing.expectEqual(w, fmt_fix.s_sink_vbr[fmt_fix.k_exfat_de_spc_off]);
    }
}

test "fw_fs format: exFAT MBR partition table + VBR at LBA 2048" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(k_exfat_small_blk);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "PARTVOL";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    try std.testing.expectEqual(k_mbr_type_exfat, fmt_fix.s_disk.bytes[k_mbr_pe_type_off]);
    try std.testing.expectEqual(@as(u32, fmt_fix.k_exfat_test_part_lba), diskRd32(k_mbr_pe_lba_off));
    try std.testing.expectEqual(k_mbr_sig_lo_val, fmt_fix.s_disk.bytes[k_mbr_sig_lo_off]);
    try std.testing.expectEqual(k_mbr_sig_hi_val, fmt_fix.s_disk.bytes[k_mbr_sig_hi_off]);

    const vbr: usize = @as(usize, fmt_fix.k_exfat_test_part_lba) * @as(usize, fmt_fix.k_fmt_block_size);
    try std.testing.expectEqualSlices(u8, "EXFAT   ", fmt_fix.s_disk.bytes[vbr + k_vbr_fsname_off .. vbr + k_vbr_fsname_off + 8]);
    try std.testing.expectEqual(@as(u32, fmt_fix.k_exfat_test_part_lba), diskRd32(vbr + k_vbr_partoff_off));
    try std.testing.expectEqual(k_exfat_small_blk - fmt_fix.k_exfat_test_part_lba, diskRd32(vbr + k_vbr_vollen_off));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);
    try std.testing.expectEqual(@as(u64, fmt_fix.k_exfat_test_part_lba), h.?.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format: exFAT rejects a card below part+min sectors" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(k_exfat_toosmall_blk);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "TINY";
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
}

test "fw_fs format: exFAT partitioned create/read/unlink round-trip" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(k_exfat_small_blk);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "RTRIP";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, h.?.type);

    var wr: [fmt_fix.k_fmt_payload_bytes]u8 = @splat(0);
    var rd: [fmt_fix.k_fmt_payload_bytes]u8 = @splat(0);
    for (&wr, 0..) |*slot, i| {
        slot.* = @truncate((i * fmt_fix.k_fs_pattern_stride) + fmt_fix.k_fs_pattern_bias);
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "BOOK.BIN", &wr, wr.len));

    var f: ?*c.ra8_fs_file_t = null;
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, "BOOK.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &rd, rd.len, &got));
    try std.testing.expectEqual(@as(u32, fmt_fix.k_fmt_payload_bytes), got);
    try std.testing.expectEqualSlices(u8, &wr, &rd);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "BOOK.BIN"));
    var ctx: fmt_fix.list_ctx_t = std.mem.zeroes(fmt_fix.list_ctx_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h, "/", fmt_fix.internal_count_cb, &ctx));
    try std.testing.expectEqual(@as(u32, 0), ctx.count);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs format: exFAT up-case write failure aborts format" {
    defer fmt_fix.internal_free_volume();
    fmt_fix.internal_alloc_garbage_card(k_exfat_small_blk);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "UPFAIL";
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_format(&s_backend_upcase_fail, &opts));
}
