//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Media past 2 TiB: 64-bit LBAs end to end, GPT entries included.

const std = @import("std");
const c = @import("storage_test_compat");
const sp_util = @import("fs_sparse_backend_test_util.zig").forC(c);

const k_lm_disk_blocks: u64 = 0x180000000;
const k_lm_window_base: u64 = 0x100000000;
const k_lm_window_blocks: u64 = 131072;
const k_lm_volume_lba: u64 = 0x100000800;

const k_lm_bps: u32 = 512;
const k_lm_off_sig_lo: usize = 510;
const k_lm_off_sig_hi: usize = 511;
const k_lm_sig_lo: u8 = 0x55;
const k_lm_sig_hi: u8 = 0xAA;
const k_lm_off_part0_type: usize = 0x1C2;
const k_lm_type_gpt: u8 = 0xEE;
const k_lm_off_part0_lba: usize = 0x1C6;
const k_lm_gpt_hdr_lba: u64 = 1;
const k_lm_gpt_arr_lba: u64 = 2;
const k_lm_off_entry_lba: usize = 0x48;
const k_lm_off_entry_cnt: usize = 0x50;
const k_lm_off_entry_size: usize = 0x54;
const k_lm_entry_bytes: u8 = 128;
const k_lm_entry_count: u8 = 4;
const k_lm_ent_first_lba: usize = 0x20;
const k_lm_guid_len: usize = 16;
const k_lm_payload: usize = 12288;
const k_lm_seed: u8 = 0xB5;
const k_lm_byte_mask: u32 = 0xFF;

var s_sp: sp_util.sparse_disk_t = std.mem.zeroes(sp_util.sparse_disk_t);
var s_win: sp_util.sparse_window_t = std.mem.zeroes(sp_util.sparse_window_t);

const s_lm_basic_guid = [k_lm_guid_len]u8{
    0xA2, 0xA0, 0xD0, 0xEB, 0xE5, 0xB9, 0x33, 0x44,
    0x87, 0xC0, 0x68, 0xB6, 0xB7, 0x26, 0x99, 0xC7,
};

fn lmPut64(sec: []u8, off: usize, v: u64) void {
    for (0..8) |i| {
        sec[off + i] = @truncate(v >> @intCast(i * 8));
    }
}

fn lmWriteGpt() void {
    var sec: [sp_util.k_sp_sector_max]u8 = @splat(0);

    sec[k_lm_off_part0_type] = k_lm_type_gpt;
    sec[k_lm_off_part0_lba] = 1;
    sec[k_lm_off_sig_lo] = k_lm_sig_lo;
    sec[k_lm_off_sig_hi] = k_lm_sig_hi;
    sp_util.internal_sp_poke(&s_sp, 0, &sec);

    @memset(&sec, 0);
    @memcpy(sec[0..8], "EFI PART");
    lmPut64(&sec, k_lm_off_entry_lba, k_lm_gpt_arr_lba);
    sec[k_lm_off_entry_cnt] = k_lm_entry_count;
    sec[k_lm_off_entry_size] = k_lm_entry_bytes;
    sp_util.internal_sp_poke(&s_sp, k_lm_gpt_hdr_lba, &sec);

    @memset(&sec, 0);
    @memcpy(sec[0..k_lm_guid_len], &s_lm_basic_guid);
    lmPut64(&sec, k_lm_ent_first_lba, k_lm_volume_lba);
    sp_util.internal_sp_poke(&s_sp, k_lm_gpt_arr_lba, &sec);
}

fn lmPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*slot, i| {
        slot.* = seed ^ @as(u8, @truncate(i & k_lm_byte_mask));
    }
}

fn setupLargeMedia() !void {
    sp_util.internal_sp_init(&s_sp, k_lm_disk_blocks, k_lm_bps);
    s_win.disk = &s_sp;
    s_win.base = k_lm_window_base;
    s_win.count = k_lm_window_blocks;

    const wbe = sp_util.internal_spw_backend(&s_win);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "TBVOL";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&wbe, &opts));
    try std.testing.expect(s_sp.max_written >= k_lm_window_base);
    lmWriteGpt();
}

test "large media: exFAT volume at 2 TiB mounts through its GPT entry" {
    try setupLargeMedia();

    const be = sp_util.internal_sp_backend(&s_sp);
    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, m.?.type);
    try std.testing.expectEqual(k_lm_volume_lba, m.?.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount_partition(&be, 0, &m));
    try std.testing.expectEqual(k_lm_volume_lba, m.?.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));

    var none: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mount_partition(&be, 1, &none));
}

test "large media: files round-trip through absolute LBAs past 2^32" {
    try setupLargeMedia();

    const be = sp_util.internal_sp_backend(&s_sp);
    var m: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));

    var out: [k_lm_payload]u8 = @splat(0);
    var in: [k_lm_payload]u8 = @splat(0);
    lmPattern(&out, k_lm_seed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(m, "/logs"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(m, "/logs/run.bin", &out, out.len));

    var st: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "/logs/run.bin", &st));
    try std.testing.expectEqual(@as(u64, k_lm_payload), st.size_bytes);

    var f: ?*c.ra8_fs_file_t = null;
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "/logs/run.bin", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &in, in.len, &got));
    try std.testing.expectEqual(@as(u32, k_lm_payload), got);
    try std.testing.expectEqualSlices(u8, &out, &in);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));

    try std.testing.expect(s_sp.max_written > k_lm_volume_lba);
    try std.testing.expect(s_sp.max_read > k_lm_volume_lba);
    try std.testing.expect(s_sp.stored < sp_util.k_sp_slots);
}
