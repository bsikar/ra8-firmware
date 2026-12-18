const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const k_xts_off_secnt: usize = 1;
const k_xts_off_csum: usize = 2;
const k_xts_off_ctime: usize = 8;
const k_xts_off_mtime: usize = 12;
const k_xts_off_atime: usize = 16;
const k_xts_off_c10ms: usize = 20;
const k_xts_off_m10ms: usize = 21;
const k_xts_off_cutc: usize = 22;
const k_xts_off_mutc: usize = 23;
const k_xts_off_autc: usize = 24;
const k_xts_entry: usize = 32;
const k_xts_type_file: u8 = 0x85;

const k_xts_epoch: u32 = 0x00210000;
const k_xts_shift_date: u5 = 16;
const k_xts_shift_month: u5 = 5;
const k_xts_mask_month: u32 = 0x0F;
const k_xts_mask_day: u32 = 0x1F;
const k_xts_utc_unknown: u8 = 0x00;
const k_xts_csum_hi_bit: u16 = 0x8000;

const k_xts_t1_year: u16 = 2026;
const k_xts_t1_month: u8 = 8;
const k_xts_t1_day: u8 = 4;
const k_xts_t1_hour: u8 = 13;
const k_xts_t1_min: u8 = 45;
const k_xts_t1_sec: u8 = 31;
const k_xts_t1_centi: u8 = 25;
const k_xts_t1_stamp: u32 = 0x5D046DAF;
const k_xts_t1_10ms: u8 = 125;

const k_xts_t2_year: u16 = 2027;
const k_xts_t2_month: u8 = 1;
const k_xts_t2_day: u8 = 2;
const k_xts_t2_hour: u8 = 3;
const k_xts_t2_min: u8 = 4;
const k_xts_t2_sec: u8 = 6;
const k_xts_t2_stamp: u32 = 0x5E221883;

const k_xts_utc_est: i16 = -300;
const k_xts_utc_est_by: u8 = 0xEC;
const k_xts_utc_odd: i16 = 7;
const k_xts_utc_far: i16 = 900;
const k_xts_payload: usize = 64;

var s_now: c.ra8_fs_datetime_t = std.mem.zeroes(c.ra8_fs_datetime_t);

fn fakeNow(ctx: ?*anyopaque, out: [*c]c.ra8_fs_datetime_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    out.* = s_now;
    return c.k_ra8_ok;
}

fn setClock(y: u16, mo: u8, d: u8, h: u8, mi: u8, s: u8, offmin: i16) !void {
    s_now = std.mem.zeroes(c.ra8_fs_datetime_t);
    s_now.year = y;
    s_now.month = mo;
    s_now.day = d;
    s_now.hour = h;
    s_now.minute = mi;
    s_now.second = s;
    s_now.utc_offset_min = offmin;
    const clk = c.ra8_fs_clock_t{ .now = fakeNow, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(&clk));
}

fn rootClusterByte(h: *const c.ra8_fs_mount_t) usize {
    const lba: u64 = h.partition_base_lba + h.first_data_lba +
        (@as(u64, h.root_cluster - 2) * @as(u64, h.sectors_per_cluster));
    return @intCast(lba * @as(u64, fat_dir.k_geo_blk_sz));
}

fn findFileEntry(h: *const c.ra8_fs_mount_t) !usize {
    const base = rootClusterByte(h);
    const bytes: usize = @as(usize, h.sectors_per_cluster) * fat_dir.k_geo_blk_sz;
    const disk: [*]const u8 = fat_dir.s_disk.bytes;
    var i: usize = 0;
    while (i < bytes) : (i += k_xts_entry) {
        if (disk[base + i] == k_xts_type_file) {
            return base + i;
        }
    }
    return error.ExfatFileEntryNotFound;
}

fn readStamp(entry_byte: usize, field_off: usize) u32 {
    const at = entry_byte + field_off;
    const disk: [*]const u8 = fat_dir.s_disk.bytes;
    return @as(u32, disk[at]) |
        (@as(u32, disk[at + 1]) << 8) |
        (@as(u32, disk[at + 2]) << 16) |
        (@as(u32, disk[at + 3]) << 24);
}

fn expectLegalStamp(stamp: u32) !void {
    const date = stamp >> k_xts_shift_date;
    const month = (date >> k_xts_shift_month) & k_xts_mask_month;
    const day = date & k_xts_mask_day;
    try std.testing.expect(month != 0);
    try std.testing.expect(day != 0);
}

fn recomputeSetChecksum(entry_byte: usize) u16 {
    const disk: [*]const u8 = fat_dir.s_disk.bytes;
    const entries: usize = 1 + @as(usize, disk[entry_byte + k_xts_off_secnt]);
    const bytes = entries * k_xts_entry;
    var cs: u16 = 0;
    for (0..bytes) |i| {
        if (i == k_xts_off_csum or i == k_xts_off_csum + 1) continue;
        const hi: u16 = if ((cs & 1) != 0) k_xts_csum_hi_bit else 0;
        cs = hi +% (cs >> 1) +% @as(u16, disk[entry_byte + i]);
    }
    return cs;
}

fn makeExfatFile(name: [*:0]const u8) !*c.ra8_fs_mount_t {
    fat_dir.internal_build_exfat_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    const payload: [k_xts_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, name, &payload, payload.len));
    return mount;
}

test "exfat timestamps: no clock -> legal epoch, offset not valid" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(null));
    const mount = try makeExfatFile("EPOCH.BIN");
    defer fat_dir.internal_free_vol();
    defer _ = c.ra8_fs_unmount(mount);

    const e = try findFileEntry(mount);
    try std.testing.expectEqual(k_xts_epoch, readStamp(e, k_xts_off_ctime));
    try std.testing.expectEqual(k_xts_epoch, readStamp(e, k_xts_off_mtime));
    try std.testing.expectEqual(k_xts_epoch, readStamp(e, k_xts_off_atime));
    try std.testing.expectEqual(k_xts_utc_unknown, fat_dir.s_disk.bytes[e + k_xts_off_cutc]);
    try std.testing.expectEqual(k_xts_utc_unknown, fat_dir.s_disk.bytes[e + k_xts_off_mutc]);
    try std.testing.expectEqual(k_xts_utc_unknown, fat_dir.s_disk.bytes[e + k_xts_off_autc]);
    try expectLegalStamp(readStamp(e, k_xts_off_ctime));
}

test "exfat timestamps: clock stamps create + 10ms + UtcOffset" {
    defer _ = c.ra8_fs_set_clock(null);
    try setClock(k_xts_t1_year, k_xts_t1_month, k_xts_t1_day, k_xts_t1_hour, k_xts_t1_min, k_xts_t1_sec, k_xts_utc_est);
    s_now.centisecond = k_xts_t1_centi;
    const mount = try makeExfatFile("STAMP.BIN");
    defer fat_dir.internal_free_vol();
    defer _ = c.ra8_fs_unmount(mount);

    const e = try findFileEntry(mount);
    try std.testing.expectEqual(k_xts_t1_stamp, readStamp(e, k_xts_off_ctime));
    try std.testing.expectEqual(k_xts_t1_stamp, readStamp(e, k_xts_off_mtime));
    try std.testing.expectEqual(k_xts_t1_stamp, readStamp(e, k_xts_off_atime));
    try std.testing.expectEqual(k_xts_t1_10ms, fat_dir.s_disk.bytes[e + k_xts_off_c10ms]);
    try std.testing.expectEqual(k_xts_t1_10ms, fat_dir.s_disk.bytes[e + k_xts_off_m10ms]);
    try std.testing.expectEqual(k_xts_utc_est_by, fat_dir.s_disk.bytes[e + k_xts_off_cutc]);
    try std.testing.expectEqual(k_xts_utc_est_by, fat_dir.s_disk.bytes[e + k_xts_off_mutc]);
    try std.testing.expectEqual(k_xts_utc_est_by, fat_dir.s_disk.bytes[e + k_xts_off_autc]);
    try expectLegalStamp(readStamp(e, k_xts_off_ctime));

    const on_disk: u16 = @as(u16, fat_dir.s_disk.bytes[e + k_xts_off_csum]) |
        (@as(u16, fat_dir.s_disk.bytes[e + k_xts_off_csum + 1]) << 8);
    try std.testing.expectEqual(on_disk, recomputeSetChecksum(e));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "STAMP.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "exfat timestamps: inexpressible UTC offset -> not valid" {
    defer _ = c.ra8_fs_set_clock(null);
    defer fat_dir.internal_free_vol();

    try setClock(k_xts_t1_year, k_xts_t1_month, k_xts_t1_day, k_xts_t1_hour, k_xts_t1_min, k_xts_t1_sec, k_xts_utc_far);
    var mount = try makeExfatFile("FAR.BIN");
    var e = try findFileEntry(mount);
    try std.testing.expectEqual(k_xts_utc_unknown, fat_dir.s_disk.bytes[e + k_xts_off_cutc]);
    try expectLegalStamp(readStamp(e, k_xts_off_ctime));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    fat_dir.internal_free_vol();

    try setClock(k_xts_t1_year, k_xts_t1_month, k_xts_t1_day, k_xts_t1_hour, k_xts_t1_min, k_xts_t1_sec, k_xts_utc_odd);
    mount = try makeExfatFile("ODD.BIN");
    e = try findFileEntry(mount);
    try std.testing.expectEqual(k_xts_utc_unknown, fat_dir.s_disk.bytes[e + k_xts_off_cutc]);
    try std.testing.expectEqual(k_xts_utc_unknown, fat_dir.s_disk.bytes[e + k_xts_off_mutc]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    fat_dir.internal_free_vol();

    try setClock(k_xts_t1_year, k_xts_t1_month, k_xts_t1_day, k_xts_t1_hour, k_xts_t1_min, k_xts_t1_sec, -k_xts_utc_far);
    mount = try makeExfatFile("NEG.BIN");
    e = try findFileEntry(mount);
    try std.testing.expectEqual(k_xts_utc_unknown, fat_dir.s_disk.bytes[e + k_xts_off_cutc]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    fat_dir.internal_free_vol();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(null));
}

test "exfat timestamps: rename moves atime only" {
    defer _ = c.ra8_fs_set_clock(null);
    try setClock(k_xts_t1_year, k_xts_t1_month, k_xts_t1_day, k_xts_t1_hour, k_xts_t1_min, k_xts_t1_sec, k_xts_utc_est);
    s_now.centisecond = k_xts_t1_centi;
    const mount = try makeExfatFile("OLD.BIN");
    defer fat_dir.internal_free_vol();
    defer _ = c.ra8_fs_unmount(mount);

    try setClock(k_xts_t2_year, k_xts_t2_month, k_xts_t2_day, k_xts_t2_hour, k_xts_t2_min, k_xts_t2_sec, k_xts_utc_est);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mount, "OLD.BIN", "NEW.BIN"));

    const e = try findFileEntry(mount);
    try std.testing.expectEqual(k_xts_t1_stamp, readStamp(e, k_xts_off_ctime));
    try std.testing.expectEqual(k_xts_t1_stamp, readStamp(e, k_xts_off_mtime));
    try std.testing.expectEqual(k_xts_t2_stamp, readStamp(e, k_xts_off_atime));
    try std.testing.expectEqual(k_xts_t1_10ms, fat_dir.s_disk.bytes[e + k_xts_off_c10ms]);

    const on_disk: u16 = @as(u16, fat_dir.s_disk.bytes[e + k_xts_off_csum]) |
        (@as(u16, fat_dir.s_disk.bytes[e + k_xts_off_csum + 1]) << 8);
    try std.testing.expectEqual(on_disk, recomputeSetChecksum(e));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "NEW.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}
