const std = @import("std");
const c = @import("storage_api");
const fat_dir = @import("fs_fat_dir_test_util.zig").forC(c);

const ts_off_name: usize = 0;
const ts_name_len: usize = 11;
const ts_off_crt_tenth: usize = 13;
const ts_off_crt_time: usize = 14;
const ts_off_crt_date: usize = 16;
const ts_off_acc_date: usize = 18;
const ts_off_clus_hi: usize = 20;
const ts_off_wrt_time: usize = 22;
const ts_off_wrt_date: usize = 24;
const ts_off_clus_lo: usize = 26;
const ts_entry_bytes: usize = 32;

const ts_epoch_date: u16 = 0x0021;
const ts_epoch_time: u16 = 0x0000;
const ts_epoch_year: u32 = 1980;
const ts_shift_year: u4 = 9;
const ts_shift_month: u4 = 5;
const ts_shift_hour: u4 = 11;
const ts_shift_minute: u4 = 5;
const ts_mask_year: u32 = 0x7F;
const ts_mask_month: u32 = 0x0F;
const ts_mask_day: u32 = 0x1F;
const ts_mask_hour: u32 = 0x1F;
const ts_mask_minute: u32 = 0x3F;
const ts_mask_sec2: u32 = 0x1F;
const ts_month_max: u32 = 12;
const ts_day_max: u32 = 31;
const ts_hour_max: u32 = 23;
const ts_min_max: u32 = 59;
const ts_sec2_max: u32 = 29;
const ts_tenth_max: u8 = 199;
const ts_year_max: u32 = 2107;

const ts_t1_year: u16 = 2026;
const ts_t1_month: u8 = 8;
const ts_t1_day: u8 = 4;
const ts_t1_hour: u8 = 13;
const ts_t1_min: u8 = 45;
const ts_t1_sec: u8 = 31;
const ts_t1_centi: u8 = 25;
const ts_t1_date: u16 = 0x5D04;
const ts_t1_time: u16 = 0x6DAF;
const ts_t1_tenth: u8 = 125;

const ts_t2_year: u16 = 2026;
const ts_t2_month: u8 = 9;
const ts_t2_day: u8 = 15;
const ts_t2_hour: u8 = 6;
const ts_t2_min: u8 = 7;
const ts_t2_sec: u8 = 8;
const ts_t2_date: u16 = 0x5D2F;
const ts_t2_time: u16 = 0x30E4;

const ts_t3_year: u16 = 2027;
const ts_t3_month: u8 = 1;
const ts_t3_day: u8 = 2;
const ts_t3_hour: u8 = 3;
const ts_t3_min: u8 = 4;
const ts_t3_sec: u8 = 5;
const ts_t3_date: u16 = 0x5E22;
const ts_t3_time: u16 = 0x1882;

const ts_payload: usize = 64;
const ts_dot_slots: usize = 2;
const ts_bad_year_lo: u16 = 1900;
const ts_bad_year_hi: u16 = 3000;
const ts_bad_month_hi: u8 = 13;
const ts_bad_field_hi: u8 = 99;
const ts_bad_centi_hi: u8 = 200;

var state_now: c.Ra8FsDatetime = .{};
var now_fails: bool = false;

fn fakeNow(ctx: ?*anyopaque, out: ?*c.Ra8FsDatetime) callconv(.c) c.Ra8Err {
    _ = ctx;
    if (now_fails) {
        return c.k_ra8_err_hw_error;
    }
    out.?.* = state_now;
    return c.k_ra8_ok;
}

fn setFakeClock(y: u16, mo: u8, d: u8, h: u8, mi: u8, s: u8) !void {
    state_now = .{};
    state_now.year = y;
    state_now.month = mo;
    state_now.day = d;
    state_now.hour = h;
    state_now.minute = mi;
    state_now.second = s;
    now_fails = false;
    const clk = c.Ra8FsClock{ .now = fakeNow, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(&clk));
}

fn useInstant1() !void {
    try setFakeClock(ts_t1_year, ts_t1_month, ts_t1_day, ts_t1_hour, ts_t1_min, ts_t1_sec);
}

fn useInstant2() !void {
    try setFakeClock(ts_t2_year, ts_t2_month, ts_t2_day, ts_t2_hour, ts_t2_min, ts_t2_sec);
}

fn useInstant3() !void {
    try setFakeClock(ts_t3_year, ts_t3_month, ts_t3_day, ts_t3_hour, ts_t3_min, ts_t3_sec);
}

fn clearFakeClock() void {
    now_fails = false;
    _ = c.ra8_fs_set_clock(null);
}

fn rootDirByte(h: *const c.Ra8FsMount) usize {
    return @intCast((h.partition_base_lba + h.first_root_lba) * @as(u64, fat_dir.geo_blk_sz));
}

fn clusterByte(h: *const c.Ra8FsMount, cluster: u32) usize {
    const lba: u64 = h.partition_base_lba + h.first_data_lba +
        (@as(u64, cluster - 2) * @as(u64, h.sectors_per_cluster));
    return @intCast(lba * @as(u64, fat_dir.geo_blk_sz));
}

fn readEntryWord(entry_byte: usize, field_off: usize) u16 {
    const at = entry_byte + field_off;
    const disk: [*]const u8 = fat_dir.disk.bytes.ptr;
    return @as(u16, disk[at]) | (@as(u16, disk[at + 1]) << 8);
}

fn findEntry(h: *const c.Ra8FsMount, name83: []const u8) !usize {
    const base = rootDirByte(h);
    const disk: [*]const u8 = fat_dir.disk.bytes.ptr;
    var i: usize = 0;
    while (i < fat_dir.geo_blk_sz) : (i += ts_entry_bytes) {
        if (std.mem.eql(u8, disk[base + i + ts_off_name .. base + i + ts_off_name + ts_name_len], name83)) {
            return base + i;
        }
    }
    return error.EntryNotFound;
}

fn expectLegalDate(packed_val: u16) !void {
    const month: u32 = (@as(u32, packed_val) >> ts_shift_month) & ts_mask_month;
    const day: u32 = @as(u32, packed_val) & ts_mask_day;
    try std.testing.expect(month != 0);
    try std.testing.expect(day != 0);
    try std.testing.expect(month <= ts_month_max);
}

fn makeFile(h: *c.Ra8FsMount, path: [*:0]const u8) !void {
    const payload: [ts_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, path, &payload, payload.len));
}

test "fs timestamps: set_clock guards" {
    defer clearFakeClock();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(null));
    const broken = c.Ra8FsClock{ .now = null, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_clock(&broken));
    const good = c.Ra8FsClock{ .now = fakeNow, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_clock(&good));
}

test "fs timestamps: no clock -> legal 1980-01-01" {
    clearFakeClock();
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try makeFile(mount, "EPOCH.BIN");

    const ent = try findEntry(mount, "EPOCH   BIN");
    try std.testing.expectEqual(ts_epoch_date, readEntryWord(ent, ts_off_crt_date));
    try std.testing.expectEqual(ts_epoch_date, readEntryWord(ent, ts_off_wrt_date));
    try std.testing.expectEqual(ts_epoch_date, readEntryWord(ent, ts_off_acc_date));
    try std.testing.expectEqual(ts_epoch_time, readEntryWord(ent, ts_off_crt_time));
    try std.testing.expectEqual(ts_epoch_time, readEntryWord(ent, ts_off_wrt_time));
    try std.testing.expectEqual(@as(u8, 0), fat_dir.disk.bytes[ent + ts_off_crt_tenth]);
    try expectLegalDate(readEntryWord(ent, ts_off_crt_date));
    try expectLegalDate(readEntryWord(ent, ts_off_wrt_date));
}

test "fs timestamps: failing clock -> epoch, write still succeeds" {
    defer clearFakeClock();
    try useInstant1();
    now_fails = true;
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try makeFile(mount, "BROKE.BIN");

    const ent = try findEntry(mount, "BROKE   BIN");
    try std.testing.expectEqual(ts_epoch_date, readEntryWord(ent, ts_off_crt_date));
    try expectLegalDate(readEntryWord(ent, ts_off_crt_date));
}

test "fs timestamps: installed clock stamps create" {
    defer clearFakeClock();
    try useInstant1();
    state_now.centisecond = ts_t1_centi;
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try makeFile(mount, "STAMP.BIN");

    const ent = try findEntry(mount, "STAMP   BIN");
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_crt_date));
    try std.testing.expectEqual(ts_t1_time, readEntryWord(ent, ts_off_crt_time));
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_acc_date));
    try std.testing.expectEqual(ts_t1_tenth, fat_dir.disk.bytes[ent + ts_off_crt_tenth]);
    try expectLegalDate(readEntryWord(ent, ts_off_crt_date));
}

test "fs timestamps: out-of-range clock readings clamp" {
    defer clearFakeClock();
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try setFakeClock(ts_bad_year_lo, 0, 0, 0, 0, 0);
    try makeFile(mount, "LOW.BIN");
    const low = try findEntry(mount, "LOW     BIN");
    try std.testing.expectEqual(ts_epoch_date, readEntryWord(low, ts_off_crt_date));
    try expectLegalDate(readEntryWord(low, ts_off_crt_date));

    try setFakeClock(ts_bad_year_hi, ts_bad_month_hi, ts_bad_field_hi, ts_bad_field_hi, ts_bad_field_hi, ts_bad_field_hi);
    state_now.centisecond = ts_bad_centi_hi;
    try makeFile(mount, "HIGH.BIN");
    const high = try findEntry(mount, "HIGH    BIN");
    const date = readEntryWord(high, ts_off_crt_date);
    const time = readEntryWord(high, ts_off_crt_time);
    const year: u32 = (@as(u32, date) >> ts_shift_year) & ts_mask_year;
    const month: u32 = (@as(u32, date) >> ts_shift_month) & ts_mask_month;
    const day: u32 = @as(u32, date) & ts_mask_day;
    const hour: u32 = (@as(u32, time) >> ts_shift_hour) & ts_mask_hour;
    const min: u32 = (@as(u32, time) >> ts_shift_minute) & ts_mask_minute;
    const sec2: u32 = @as(u32, time) & ts_mask_sec2;

    try std.testing.expectEqual(ts_year_max, ts_epoch_year + year);
    try std.testing.expectEqual(ts_month_max, month);
    try std.testing.expectEqual(ts_day_max, day);
    try std.testing.expectEqual(ts_hour_max, hour);
    try std.testing.expectEqual(ts_min_max, min);
    try std.testing.expectEqual(ts_sec2_max, sec2);
    try std.testing.expectEqual(ts_tenth_max, fat_dir.disk.bytes[high + ts_off_crt_tenth]);
    try expectLegalDate(date);
}

test "fs timestamps: write moves mtime, not ctime" {
    defer clearFakeClock();
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "MTIME.BIN", c.k_ra8_fs_mode_write, &f));

    try useInstant2();
    const payload: [ts_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));

    const ent = try findEntry(mount, "MTIME   BIN");
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_crt_date));
    try std.testing.expectEqual(ts_t1_time, readEntryWord(ent, ts_off_crt_time));
    try std.testing.expectEqual(ts_t2_date, readEntryWord(ent, ts_off_wrt_date));
    try std.testing.expectEqual(ts_t2_time, readEntryWord(ent, ts_off_wrt_time));
    try std.testing.expectEqual(ts_t2_date, readEntryWord(ent, ts_off_acc_date));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

test "fs timestamps: close stamps the final mtime" {
    defer clearFakeClock();
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant2();
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "CLOSE.BIN", c.k_ra8_fs_mode_write, &f));
    const payload: [ts_payload]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, &payload, payload.len));

    try useInstant3();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    const ent = try findEntry(mount, "CLOSE   BIN");
    try std.testing.expectEqual(ts_t3_date, readEntryWord(ent, ts_off_wrt_date));
    try std.testing.expectEqual(ts_t3_time, readEntryWord(ent, ts_off_wrt_time));

    try useInstant1();
    var r: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "CLOSE.BIN", c.k_ra8_fs_mode_read, &r));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(r));
    try std.testing.expectEqual(ts_t3_date, readEntryWord(ent, ts_off_wrt_date));
    try std.testing.expectEqual(ts_t3_time, readEntryWord(ent, ts_off_wrt_time));
}

test "fs timestamps: close refuses to touch a stale handle" {
    defer clearFakeClock();
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try useInstant1();

    const payload: [ts_payload]u8 = @splat(0);
    var g: ?*c.Ra8FsFile = null;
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
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    try makeFile(mount, "TRUNC.BIN");
    const ent = try findEntry(mount, "TRUNC   BIN");
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_wrt_date));

    try useInstant2();
    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "TRUNC.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(ts_t2_date, readEntryWord(ent, ts_off_wrt_date));
    try std.testing.expectEqual(ts_t2_time, readEntryWord(ent, ts_off_wrt_time));
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_crt_date));
}

test "fs timestamps: rename moves atime only" {
    defer clearFakeClock();
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    try makeFile(mount, "OLD.BIN");

    try useInstant2();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mount, "OLD.BIN", "NEW.BIN"));

    const ent = try findEntry(mount, "NEW     BIN");
    try std.testing.expectEqual(ts_t2_date, readEntryWord(ent, ts_off_acc_date));
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_wrt_date));
    try std.testing.expectEqual(ts_t1_time, readEntryWord(ent, ts_off_wrt_time));
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_crt_date));
}

test "fs timestamps: mkdir stamps the dot entries" {
    defer clearFakeClock();
    fat_dir.buildFat16Vol();
    defer fat_dir.freeVol();
    var h: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fat_dir.state_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try useInstant1();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/LOGS"));

    const ent = try findEntry(mount, "LOGS       ");
    try std.testing.expectEqual(ts_t1_date, readEntryWord(ent, ts_off_crt_date));
    try expectLegalDate(readEntryWord(ent, ts_off_crt_date));

    const hi: u32 = readEntryWord(ent, ts_off_clus_hi);
    const lo: u32 = readEntryWord(ent, ts_off_clus_lo);
    const clus: u32 = (hi << 16) | lo;
    const dots = clusterByte(mount, clus);
    for (0..ts_dot_slots) |i| {
        const slot = dots + (i * ts_entry_bytes);
        try std.testing.expectEqual(@as(u8, '.'), fat_dir.disk.bytes[slot]);
        try std.testing.expectEqual(ts_t1_date, readEntryWord(slot, ts_off_crt_date));
        try std.testing.expectEqual(ts_t1_date, readEntryWord(slot, ts_off_wrt_date));
        try expectLegalDate(readEntryWord(slot, ts_off_wrt_date));
    }
}
