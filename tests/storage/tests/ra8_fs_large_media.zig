//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Media past 2 TiB: 64-bit LBAs end to end, GPT entries included.

const std = @import("std");
const c = @import("storage_api");
const sp_util = @import("fs_sparse_backend_test_util.zig").forC(c);

const lm_disk_blocks: u64 = 0x180000000;
const lm_window_base: u64 = 0x100000000;
const lm_window_blocks: u64 = 131072;
const lm_volume_lba: u64 = 0x100000800;

const lm_bps: u32 = 512;
const lm_off_sig_lo: usize = 510;
const lm_off_sig_hi: usize = 511;
const lm_sig_lo: u8 = 0x55;
const lm_sig_hi: u8 = 0xAA;
const lm_off_part0_type: usize = 0x1C2;
const lm_type_gpt: u8 = 0xEE;
const lm_off_part0_lba: usize = 0x1C6;
const lm_gpt_hdr_lba: u64 = 1;
const lm_gpt_arr_lba: u64 = 2;
const lm_off_entry_lba: usize = 0x48;
const lm_off_entry_cnt: usize = 0x50;
const lm_off_entry_size: usize = 0x54;
const lm_entry_bytes: u8 = 128;
const lm_entry_count: u8 = 4;
const lm_ent_first_lba: usize = 0x20;
const lm_guid_len: usize = 16;
const lm_payload: usize = 12288;
const lm_seed: u8 = 0xB5;
const lm_byte_mask: u32 = 0xFF;

var sp: sp_util.SparseDisk = .{};
var win: sp_util.SparseWindow = .{};

const lm_basic_guid = [lm_guid_len]u8{
    0xA2, 0xA0, 0xD0, 0xEB, 0xE5, 0xB9, 0x33, 0x44,
    0x87, 0xC0, 0x68, 0xB6, 0xB7, 0x26, 0x99, 0xC7,
};

fn lmPut64(sec: []u8, off: usize, v: u64) void {
    for (0..8) |i| {
        sec[off + i] = @truncate(v >> @intCast(i * 8));
    }
}

fn lmWriteGpt() void {
    var sec: [sp_util.sp_sector_max]u8 = @splat(0);

    sec[lm_off_part0_type] = lm_type_gpt;
    sec[lm_off_part0_lba] = 1;
    sec[lm_off_sig_lo] = lm_sig_lo;
    sec[lm_off_sig_hi] = lm_sig_hi;
    sp_util.spPoke(&sp, 0, &sec);

    @memset(&sec, 0);
    @memcpy(sec[0..8], "EFI PART");
    lmPut64(&sec, lm_off_entry_lba, lm_gpt_arr_lba);
    sec[lm_off_entry_cnt] = lm_entry_count;
    sec[lm_off_entry_size] = lm_entry_bytes;
    sp_util.spPoke(&sp, lm_gpt_hdr_lba, &sec);

    @memset(&sec, 0);
    @memcpy(sec[0..lm_guid_len], &lm_basic_guid);
    lmPut64(&sec, lm_ent_first_lba, lm_volume_lba);
    sp_util.spPoke(&sp, lm_gpt_arr_lba, &sec);
}

fn lmPattern(buf: []u8, seed: u8) void {
    for (buf, 0..) |*slot, i| {
        slot.* = seed ^ @as(u8, @truncate(i & lm_byte_mask));
    }
}

fn setupLargeMedia() !void {
    sp_util.spInit(&sp, lm_disk_blocks, lm_bps);
    win.disk = &sp;
    win.base = lm_window_base;
    win.count = lm_window_blocks;

    const wbe = sp_util.spwBackend(&win);
    var opts: c.Ra8FsFormatOpts = .{};
    opts.type = c.k_ra8_fs_type_exfat;
    opts.label = "TBVOL";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&wbe, &opts));
    try std.testing.expect(sp.max_written >= lm_window_base);
    lmWriteGpt();
}

test "large media: exFAT volume at 2 TiB mounts through its GPT entry" {
    try setupLargeMedia();

    const be = sp_util.spBackend(&sp);
    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, m.?.type);
    try std.testing.expectEqual(lm_volume_lba, m.?.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount_partition(&be, 0, &m));
    try std.testing.expectEqual(lm_volume_lba, m.?.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));

    var none: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mount_partition(&be, 1, &none));
}

test "large media: files round-trip through absolute LBAs past 2^32" {
    try setupLargeMedia();

    const be = sp_util.spBackend(&sp);
    var m: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &m));

    var out: [lm_payload]u8 = @splat(0);
    var in: [lm_payload]u8 = @splat(0);
    lmPattern(&out, lm_seed);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(m, "/logs"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(m, "/logs/run.bin", &out, out.len));

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(m, "/logs/run.bin", &st));
    try std.testing.expectEqual(@as(u64, lm_payload), st.size_bytes);

    var f: ?*c.Ra8FsFile = null;
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(m, "/logs/run.bin", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &in, in.len, &got));
    try std.testing.expectEqual(@as(u32, lm_payload), got);
    try std.testing.expectEqualSlices(u8, &out, &in);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(m));

    try std.testing.expect(sp.max_written > lm_volume_lba);
    try std.testing.expect(sp.max_read > lm_volume_lba);
    try std.testing.expect(sp.stored < sp_util.sp_slots);
}
