const std = @import("std");
const c = @import("storage_test_compat");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const k_ts_off_name: usize = 0;
const k_ts_name_len: usize = 11;
const k_ts_off_crt_tenth: usize = 13;
const k_ts_off_crt_time: usize = 14;
const k_ts_off_crt_date: usize = 16;
const k_ts_off_acc_date: usize = 18;
const k_ts_off_clus_hi: usize = 20;
const k_ts_off_wrt_time: usize = 22;
const k_ts_off_wrt_date: usize = 24;
const k_ts_off_clus_lo: usize = 26;
const k_ts_entry_bytes: usize = 32;

const k_ts_epoch_date: u16 = 0x0021;
const k_ts_epoch_time: u16 = 0x0000;
const k_ts_epoch_year: u32 = 1980;
const k_ts_shift_year: u4 = 9;
const k_ts_shift_month: u4 = 5;
const k_ts_shift_hour: u4 = 11;
const k_ts_shift_minute: u4 = 5;
const k_ts_mask_year: u32 = 0x7F;
const k_ts_mask_month: u32 = 0x0F;
const k_ts_mask_day: u32 = 0x1F;
const k_ts_mask_hour: u32 = 0x1F;
const k_ts_mask_minute: u32 = 0x3F;
const k_ts_mask_sec2: u32 = 0x1F;
const k_ts_month_max: u32 = 12;
const k_ts_day_max: u32 = 31;
const k_ts_hour_max: u32 = 23;
const k_ts_min_max: u32 = 59;
const k_ts_sec2_max: u32 = 29;
const k_ts_tenth_max: u8 = 199;
const k_ts_year_max: u32 = 2107;

const k_ts_t1_year: u16 = 2026;
const k_ts_t1_month: u8 = 8;
const k_ts_t1_day: u8 = 4;
const k_ts_t1_hour: u8 = 13;
const k_ts_t1_min: u8 = 45;
const k_ts_t1_sec: u8 = 31;
const k_ts_t1_centi: u8 = 25;
const k_ts_t1_date: u16 = 0x5D04;
const k_ts_t1_time: u16 = 0x6DAF;
const k_ts_t1_tenth: u8 = 125;

const k_ts_t2_year: u16 = 2026;
const k_ts_t2_month: u8 = 9;
const k_ts_t2_day: u8 = 15;
const k_ts_t2_hour: u8 = 6;
const k_ts_t2_min: u8 = 7;
const k_ts_t2_sec: u8 = 8;
const k_ts_t2_date: u16 = 0x5D2F;
const k_ts_t2_time: u16 = 0x30E4;

const k_ts_t3_year: u16 = 2027;
const k_ts_t3_month: u8 = 1;
const k_ts_t3_day: u8 = 2;
const k_ts_t3_hour: u8 = 3;
const k_ts_t3_min: u8 = 4;
const k_ts_t3_sec: u8 = 5;
const k_ts_t3_date: u16 = 0x5E22;
const k_ts_t3_time: u16 = 0x1882;

const k_ts_payload: usize = 64;
const k_ts_dot_slots: usize = 2;
const k_ts_bad_year_lo: u16 = 1900;
const k_ts_bad_year_hi: u16 = 3000;
const k_ts_bad_month_hi: u8 = 13;
const k_ts_bad_field_hi: u8 = 99;
const k_ts_bad_centi_hi: u8 = 200;

var s_now: c.ra8_fs_datetime_t = std.mem.zeroes(c.ra8_fs_datetime_t);
var s_now_fails: u8 = 0;

fn fakeNow(ctx: ?*anyopaque, out: [*c]c.ra8_fs_datetime_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (s_now_fails != 0) {
        return c.k_ra8_err_hw_error;
    }
    out.* = s_now;
    return c.k_ra8_ok;
}

fn setFakeClock(y: u16, mo: u8, d: u8, h: u8, mi: u8, s: u8) !void {
    s_now = std.mem.zeroes(c.ra8_fs_datetime_t);
    s_now.year = y;
    s_now.month = mo;
    s_now.day = d;
    s_now.hour = h;
    s_now.minute = mi;
    s_now.second = s;
    s_now_fails = 0;
    const clk = c.ra8_fs_clock_t{ .now = fakeNow, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(&clk));
}

fn useInstant1() !void {
    try setFakeClock(k_ts_t1_year, k_ts_t1_month, k_ts_t1_day, k_ts_t1_hour, k_ts_t1_min, k_ts_t1_sec);
}

fn useInstant2() !void {
    try setFakeClock(k_ts_t2_year, k_ts_t2_month, k_ts_t2_day, k_ts_t2_hour, k_ts_t2_min, k_ts_t2_sec);
}

fn useInstant3() !void {
    try setFakeClock(k_ts_t3_year, k_ts_t3_month, k_ts_t3_day, k_ts_t3_hour, k_ts_t3_min, k_ts_t3_sec);
}

fn clearFakeClock() void {
    s_now_fails = 0;
    _ = c.ra8_fs_set_clock(null);
}

fn rootDirByte(h: *const c.ra8_fs_mount_t) usize {
    return @intCast((h.partition_base_lba + h.first_root_lba) * @as(u64, fat_dir.k_geo_blk_sz));
}

fn clusterByte(h: *const c.ra8_fs_mount_t, cluster: u32) usize {
    const lba: u64 = h.partition_base_lba + h.first_data_lba +
        (@as(u64, cluster - 2) * @as(u64, h.sectors_per_cluster));
    return @intCast(lba * @as(u64, fat_dir.k_geo_blk_sz));
}

fn readEntryWord(entry_byte: usize, field_off: usize) u16 {
    const at = entry_byte + field_off;
    const disk: [*]const u8 = fat_dir.s_disk.bytes;
    return @as(u16, disk[at]) | (@as(u16, disk[at + 1]) << 8);
}

fn findEntry(h: *const c.ra8_fs_mount_t, name83: []const u8) !usize {
    const base = rootDirByte(h);
    const disk: [*]const u8 = fat_dir.s_disk.bytes;
    var i: usize = 0;
    while (i < fat_dir.k_geo_blk_sz) : (i += k_ts_entry_bytes) {
        if (std.mem.eql(u8, disk[base + i + k_ts_off_name .. base + i + k_ts_off_name + k_ts_name_len], name83)) {
            return base + i;
        }
    }
    return error.EntryNotFound;
}

fn expectLegalDate(packed_val: u16) !void {
    const month: u32 = (@as(u32, packed_val) >> k_ts_shift_month) & k_ts_mask_month;
    const day: u32 = @as(u32, packed_val) & k_ts_mask_day;
    try std.testing.expect(month != 0);
    try std.testing.expect(day != 0);
    try std.testing.expect(month <= k_ts_month_max);
}

fn makeFile(h: *c.ra8_fs_mount_t, path: [*:0]const u8) !void {
    const payload: [k_ts_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, path, &payload, payload.len));
}

test "fs timestamps: set_clock guards" {
    defer clearFakeClock();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(null));
    const broken = c.ra8_fs_clock_t{ .now = null, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_clock(&broken));
    const good = c.ra8_fs_clock_t{ .now = fakeNow, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(&good));
}

test "fs timestamps: no clock -> legal 1980-01-01" {
    clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try makeFile(mount, "EPOCH.BIN");

    const ent = try findEntry(mount, "EPOCH   BIN");
    try std.testing.expectEqual(k_ts_epoch_date, readEntryWord(ent, k_ts_off_crt_date));
    try std.testing.expectEqual(k_ts_epoch_date, readEntryWord(ent, k_ts_off_wrt_date));
    try std.testing.expectEqual(k_ts_epoch_date, readEntryWord(ent, k_ts_off_acc_date));
    try std.testing.expectEqual(k_ts_epoch_time, readEntryWord(ent, k_ts_off_crt_time));
    try std.testing.expectEqual(k_ts_epoch_time, readEntryWord(ent, k_ts_off_wrt_time));
    try std.testing.expectEqual(@as(u8, 0), fat_dir.s_disk.bytes[ent + k_ts_off_crt_tenth]);
    try expectLegalDate(readEntryWord(ent, k_ts_off_crt_date));
    try expectLegalDate(readEntryWord(ent, k_ts_off_wrt_date));
}

test "fs timestamps: failing clock -> epoch, write still succeeds" {
    defer clearFakeClock();
    try useInstant1();
    s_now_fails = 1;
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try makeFile(mount, "BROKE.BIN");

    const ent = try findEntry(mount, "BROKE   BIN");
    try std.testing.expectEqual(k_ts_epoch_date, readEntryWord(ent, k_ts_off_crt_date));
    try expectLegalDate(readEntryWord(ent, k_ts_off_crt_date));
}

test "fs timestamps: installed clock stamps create" {
    defer clearFakeClock();
    try useInstant1();
    s_now.centisecond = k_ts_t1_centi;
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try makeFile(mount, "STAMP.BIN");

    const ent = try findEntry(mount, "STAMP   BIN");
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_crt_date));
    try std.testing.expectEqual(k_ts_t1_time, readEntryWord(ent, k_ts_off_crt_time));
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_acc_date));
    try std.testing.expectEqual(k_ts_t1_tenth, fat_dir.s_disk.bytes[ent + k_ts_off_crt_tenth]);
    try expectLegalDate(readEntryWord(ent, k_ts_off_crt_date));
}

test "fs timestamps: out-of-range clock readings clamp" {
    defer clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try setFakeClock(k_ts_bad_year_lo, 0, 0, 0, 0, 0);
    try makeFile(mount, "LOW.BIN");
    const low = try findEntry(mount, "LOW     BIN");
    try std.testing.expectEqual(k_ts_epoch_date, readEntryWord(low, k_ts_off_crt_date));
    try expectLegalDate(readEntryWord(low, k_ts_off_crt_date));

    try setFakeClock(k_ts_bad_year_hi, k_ts_bad_month_hi, k_ts_bad_field_hi, k_ts_bad_field_hi, k_ts_bad_field_hi, k_ts_bad_field_hi);
    s_now.centisecond = k_ts_bad_centi_hi;
    try makeFile(mount, "HIGH.BIN");
    const high = try findEntry(mount, "HIGH    BIN");
    const date = readEntryWord(high, k_ts_off_crt_date);
    const time = readEntryWord(high, k_ts_off_crt_time);
    const year: u32 = (@as(u32, date) >> k_ts_shift_year) & k_ts_mask_year;
    const month: u32 = (@as(u32, date) >> k_ts_shift_month) & k_ts_mask_month;
    const day: u32 = @as(u32, date) & k_ts_mask_day;
    const hour: u32 = (@as(u32, time) >> k_ts_shift_hour) & k_ts_mask_hour;
    const min: u32 = (@as(u32, time) >> k_ts_shift_minute) & k_ts_mask_minute;
    const sec2: u32 = @as(u32, time) & k_ts_mask_sec2;

    try std.testing.expectEqual(k_ts_year_max, k_ts_epoch_year + year);
    try std.testing.expectEqual(k_ts_month_max, month);
    try std.testing.expectEqual(k_ts_day_max, day);
    try std.testing.expectEqual(k_ts_hour_max, hour);
    try std.testing.expectEqual(k_ts_min_max, min);
    try std.testing.expectEqual(k_ts_sec2_max, sec2);
    try std.testing.expectEqual(k_ts_tenth_max, fat_dir.s_disk.bytes[high + k_ts_off_crt_tenth]);
    try expectLegalDate(date);
}

test "fs timestamps: write moves mtime, not ctime" {
    defer clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "MTIME.BIN", c.k_ra8_fs_mode_write, &f));

    try useInstant2();
    const payload: [k_ts_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));

    const ent = try findEntry(mount, "MTIME   BIN");
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_crt_date));
    try std.testing.expectEqual(k_ts_t1_time, readEntryWord(ent, k_ts_off_crt_time));
    try std.testing.expectEqual(k_ts_t2_date, readEntryWord(ent, k_ts_off_wrt_date));
    try std.testing.expectEqual(k_ts_t2_time, readEntryWord(ent, k_ts_off_wrt_time));
    try std.testing.expectEqual(k_ts_t2_date, readEntryWord(ent, k_ts_off_acc_date));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "fs timestamps: close stamps the final mtime" {
    defer clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant2();
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "CLOSE.BIN", c.k_ra8_fs_mode_write, &f));
    const payload: [k_ts_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));

    try useInstant3();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    const ent = try findEntry(mount, "CLOSE   BIN");
    try std.testing.expectEqual(k_ts_t3_date, readEntryWord(ent, k_ts_off_wrt_date));
    try std.testing.expectEqual(k_ts_t3_time, readEntryWord(ent, k_ts_off_wrt_time));

    try useInstant1();
    var r: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "CLOSE.BIN", c.k_ra8_fs_mode_read, &r));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(r));
    try std.testing.expectEqual(k_ts_t3_date, readEntryWord(ent, k_ts_off_wrt_date));
    try std.testing.expectEqual(k_ts_t3_time, readEntryWord(ent, k_ts_off_wrt_time));
}

test "fs timestamps: close refuses to touch a stale handle" {
    defer clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try useInstant1();

    const payload: [k_ts_payload]u8 = @splat(0);
    var g: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "GUARD.BIN", c.k_ra8_fs_mode_write, &g));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(g, &payload, payload.len));
    g.?.in_use = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(g));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "GUARD.BIN", c.k_ra8_fs_mode_append, &g));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(g, &payload, payload.len));
    g.?.mount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(g));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "GUARD.BIN", c.k_ra8_fs_mode_append, &g));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(g, &payload, payload.len));
    mount.in_use = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(g));
    mount.in_use = 1;
}

test "fs timestamps: truncate moves mtime" {
    defer clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    try makeFile(mount, "TRUNC.BIN");
    const ent = try findEntry(mount, "TRUNC   BIN");
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_wrt_date));

    try useInstant2();
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "TRUNC.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(k_ts_t2_date, readEntryWord(ent, k_ts_off_wrt_date));
    try std.testing.expectEqual(k_ts_t2_time, readEntryWord(ent, k_ts_off_wrt_time));
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_crt_date));
}

test "fs timestamps: rename moves atime only" {
    defer clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    try makeFile(mount, "OLD.BIN");

    try useInstant2();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mount, "OLD.BIN", "NEW.BIN"));

    const ent = try findEntry(mount, "NEW     BIN");
    try std.testing.expectEqual(k_ts_t2_date, readEntryWord(ent, k_ts_off_acc_date));
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_wrt_date));
    try std.testing.expectEqual(k_ts_t1_time, readEntryWord(ent, k_ts_off_wrt_time));
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_crt_date));
}

test "fs timestamps: mkdir stamps the dot entries" {
    defer clearFakeClock();
    fat_dir.internal_build_fat16_vol();
    defer fat_dir.internal_free_vol();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));

    const ent = try findEntry(mount, "LOGS       ");
    try std.testing.expectEqual(k_ts_t1_date, readEntryWord(ent, k_ts_off_crt_date));
    try expectLegalDate(readEntryWord(ent, k_ts_off_crt_date));

    const hi: u32 = readEntryWord(ent, k_ts_off_clus_hi);
    const lo: u32 = readEntryWord(ent, k_ts_off_clus_lo);
    const clus: u32 = (hi << 16) | lo;
    const dots = clusterByte(mount, clus);
    for (0..k_ts_dot_slots) |i| {
        const slot = dots + (i * k_ts_entry_bytes);
        try std.testing.expectEqual(@as(u8, '.'), fat_dir.s_disk.bytes[slot]);
        try std.testing.expectEqual(k_ts_t1_date, readEntryWord(slot, k_ts_off_crt_date));
        try std.testing.expectEqual(k_ts_t1_date, readEntryWord(slot, k_ts_off_wrt_date));
        try expectLegalDate(readEntryWord(slot, k_ts_off_wrt_date));
    }
}
