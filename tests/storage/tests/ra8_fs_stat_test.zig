const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_stat_payload_bytes: usize = 300;
const k_stat_seed: u32 = 0x21;
const k_stat_stride: u32 = 13;
const k_stat_name_bytes: usize = 11;
const k_stat_attr_off: usize = 11;
const k_stat_entry_bytes: usize = 32;
const k_stat_open_handles: usize = 4;

const k_stat_off_crt_tenth: usize = 13;
const k_stat_off_crt_time: usize = 14;
const k_stat_off_crt_date: usize = 16;
const k_stat_off_acc_date: usize = 18;
const k_stat_off_wrt_time: usize = 22;
const k_stat_off_wrt_date: usize = 24;
const k_stat_off_ex_ctime: usize = 8;
const k_stat_off_ex_mtime: usize = 12;
const k_stat_off_ex_m10ms: usize = 21;
const k_stat_off_ex_cutc: usize = 22;
const k_stat_off_ex_mutc: usize = 23;
const k_stat_off_ex_autc: usize = 24;
const k_stat_off_ex_name: usize = 2;

const k_stat_exfat_type_file: u8 = 0x85;
const k_stat_exfat_type_stream: u8 = 0xC0;
const k_stat_exfat_type_name: u8 = 0xC1;
const k_stat_exfat_set_entries: usize = 3;
const k_stat_exfat_stream_idx: usize = 1;
const k_stat_exfat_name_idx: usize = 2;

const k_stat_date_month_zero: u16 = 0x0005;
const k_stat_date_month_13: u16 = 0x01A1;
const k_stat_date_day_zero: u16 = 0x0020;
const k_stat_time_hour_24: u16 = 0xC000;
const k_stat_time_minute_60: u16 = 0x0780;
const k_stat_time_second_60: u16 = 0x001E;
const k_stat_date_legal: u16 = 0x58CF;
const k_stat_time_legal: u16 = 0x73D6;
const k_stat_time_legal_crt: u16 = 0x000A;

const k_stat_tenth_illegal: u8 = 200;
const k_stat_tenth_max: u8 = 199;

const k_stat_exfat_stamp_month_zero: u32 = 0x00050000;
const k_stat_exfat_stamp_legal: u32 = 0x58CF73D6;

const k_stat_utc_zero_valid: u8 = 0x80;
const k_stat_utc_minus_8h: u8 = 0xE0;
const k_stat_utc_below_span: u8 = 0xC0;
const k_stat_utc_above_span: u8 = 0xBF;
const k_stat_utc_span_lo: u8 = 0xD0;
const k_stat_utc_span_hi: u8 = 0xB8;

const k_stat_exp_year: u16 = 2024;
const k_stat_exp_month: u8 = 6;
const k_stat_exp_day: u8 = 15;
const k_stat_exp_hour: u8 = 14;
const k_stat_exp_minute: u8 = 30;
const k_stat_exp_second: u8 = 44;
const k_stat_exp_csec: u8 = 99;
const k_stat_exp_crt_second: u8 = 21;
const k_stat_exp_mod_second: u8 = 45;

const k_stat_exp_utc_minus_480: i16 = -480;
const k_stat_exp_utc_min: i16 = -720;
const k_stat_exp_utc_max: i16 = 840;

fn fill(buf: []u8) void {
    for (buf, 0..) |*b, i| {
        const v: u32 = @as(u32, @intCast(i)) *% k_stat_stride +% k_stat_seed;
        b.* = @truncate(v);
    }
}

fn expectEpochCivil(stamp: *const c.ra8_fs_timestamp_t) !void {
    try std.testing.expect(stamp.valid);
    try std.testing.expectEqual(@as(u16, 1980), stamp.value.year);
    try std.testing.expectEqual(@as(u8, 1), stamp.value.month);
    try std.testing.expectEqual(@as(u8, 1), stamp.value.day);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.hour);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.minute);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.second);
}

fn expectEpoch(stamp: *const c.ra8_fs_timestamp_t) !void {
    try expectEpochCivil(stamp);
    try std.testing.expect(!stamp.utc_offset_valid);
}

fn expectInvalid(stamp: *const c.ra8_fs_timestamp_t) !void {
    try std.testing.expect(!stamp.valid);
    try std.testing.expect(!stamp.utc_offset_valid);
    try std.testing.expectEqual(@as(u16, 0), stamp.value.year);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.month);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.day);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.hour);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.minute);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.second);
    try std.testing.expectEqual(@as(u8, 0), stamp.value.centisecond);
    try std.testing.expectEqual(@as(i16, 0), stamp.value.utc_offset_min);
}

fn findEntry83(name83: []const u8) ?[*]u8 {
    const disk: [*]u8 = fmt_fix.s_disk.bytes;
    for (0..fmt_fix.s_disk.block_count) |lba| {
        const sec = disk + (lba * fmt_fix.k_fmt_block_size);
        var off: usize = 0;
        while (off < fmt_fix.k_fmt_block_size) : (off += k_stat_entry_bytes) {
            if (std.mem.eql(u8, sec[off .. off + k_stat_name_bytes], name83)) {
                return sec + off;
            }
        }
    }
    return null;
}

fn patchEntryAttr(name83: []const u8, bits: u8) bool {
    const entry = findEntry83(name83) orelse return false;
    entry[k_stat_attr_off] |= bits;
    return true;
}

fn wr16(p: [*]u8, value: u16) void {
    p[0] = @truncate(value);
    p[1] = @truncate(value >> 8);
}

fn wr32(p: [*]u8, value: u32) void {
    p[0] = @truncate(value);
    p[1] = @truncate(value >> 8);
    p[2] = @truncate(value >> 16);
    p[3] = @truncate(value >> 24);
}

fn patchU16(name83: []const u8, off: usize, value: u16) !void {
    const entry = findEntry83(name83) orelse return error.EntryNotFound;
    wr16(entry + off, value);
}

fn patchU8(name83: []const u8, off: usize, value: u8) !void {
    const entry = findEntry83(name83) orelse return error.EntryNotFound;
    entry[off] = value;
}

fn findExfatFile(first_char: u8) ?[*]u8 {
    const disk: [*]u8 = fmt_fix.s_disk.bytes;
    const total: usize = @as(usize, fmt_fix.s_disk.block_count) * fmt_fix.k_fmt_block_size;
    const slot = k_stat_entry_bytes;
    const set = slot * k_stat_exfat_set_entries;
    var off: usize = 0;
    while (off + set <= total) : (off += slot) {
        const file = disk + off;
        if (file[0] != k_stat_exfat_type_file) continue;
        if (file[slot * k_stat_exfat_stream_idx] != k_stat_exfat_type_stream) continue;
        const name = file + (slot * k_stat_exfat_name_idx);
        if (name[0] != k_stat_exfat_type_name) continue;
        if (name[k_stat_off_ex_name] != first_char) continue;
        return file;
    }
    return null;
}

fn patchExfatU32(first_char: u8, off: usize, value: u32) !void {
    const entry = findExfatFile(first_char) orelse return error.EntryNotFound;
    wr32(entry + off, value);
}

fn patchExfatU8(first_char: u8, off: usize, value: u8) !void {
    const entry = findExfatFile(first_char) orelse return error.EntryNotFound;
    entry[off] = value;
}

test "stat on FAT: file vs directory vs missing" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_fat16, .label = "STAT" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var payload: [k_stat_payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/DATA.BIN", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));

    var file: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/DATA.BIN", &file));
    try std.testing.expect(!file.is_directory);
    try std.testing.expectEqual(@as(u64, k_stat_payload_bytes), file.size_bytes);
    try std.testing.expectEqual(@as(u8, c.k_ra8_fs_attr_archive), file.attr & c.k_ra8_fs_attr_archive);
    try std.testing.expectEqual(@as(u8, 0), file.attr & c.k_ra8_fs_attr_directory);
    try expectEpoch(&file.created);
    try expectEpoch(&file.modified);
    try expectEpoch(&file.accessed);

    var dir: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BOOKS", &dir));
    try std.testing.expect(dir.is_directory);
    try std.testing.expectEqual(@as(u64, 0), dir.size_bytes);
    try std.testing.expectEqual(@as(u8, c.k_ra8_fs_attr_directory), dir.attr & c.k_ra8_fs_attr_directory);
    try std.testing.expect(dir.first_cluster >= 2);

    var gone: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(mount, "/NOPE.BIN", &gone));
}

test "stat on FAT: the attribute byte is the entry's, not a constant" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_fat16, .label = "ATTR" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));

    var payload: [k_stat_payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "/RO.BIN", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));
    h = null;

    const extra: u8 = c.k_ra8_fs_attr_read_only | c.k_ra8_fs_attr_hidden | c.k_ra8_fs_attr_system;
    try std.testing.expect(patchEntryAttr("RO      BIN", extra));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    var st: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/RO.BIN", &st));
    try std.testing.expectEqual(extra, st.attr & extra);
    try std.testing.expect(!st.is_directory);
    try std.testing.expectEqual(@as(u64, k_stat_payload_bytes), st.size_bytes);
}

test "stat on FAT: the root, and a path two components deep" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_fat16, .label = "ROOT" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var root: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/", &root));
    try std.testing.expect(root.is_directory);
    try std.testing.expectEqual(@as(u64, 0), root.size_bytes);
    try std.testing.expect(!root.created.valid);
    try std.testing.expect(!root.modified.valid);
    try std.testing.expect(!root.accessed.valid);

    var empty_path: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "", &empty_path));
    try std.testing.expect(empty_path.is_directory);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));
    var payload: [k_stat_payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/BOOKS/A.BIN", &payload, payload.len));

    var nested: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BOOKS/A.BIN", &nested));
    try std.testing.expect(!nested.is_directory);
    try std.testing.expectEqual(@as(u64, k_stat_payload_bytes), nested.size_bytes);

    var missing_parent: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(mount, "/GONE/A.BIN", &missing_parent));
}

test "stat with every file handle already open" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_fat16, .label = "SLOTS" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var payload: [k_stat_payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/DATA.BIN", &payload, payload.len));

    var held: [k_stat_open_handles]?*c.ra8_fs_file_t = @splat(null);
    const names = [k_stat_open_handles][*:0]const u8{ "/H0.BIN", "/H1.BIN", "/H2.BIN", "/H3.BIN" };
    for (names, 0..) |nm, i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, nm, c.k_ra8_fs_mode_write, &held[i]));
    }
    defer for (held) |hf| {
        if (hf) |f| _ = c.ra8_fs_close(f);
    };

    var overflow: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_open(mount, "/DATA.BIN", c.k_ra8_fs_mode_read, &overflow));

    var st: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/DATA.BIN", &st));
    try std.testing.expectEqual(@as(u64, k_stat_payload_bytes), st.size_bytes);
}

test "stat argument and mount-state guards" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_fat16, .label = "GUARD" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;

    var st: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_stat(null, "/", &st));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_stat(mount, null, &st));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_stat(mount, "/", null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(mount));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_stat(mount, "/", &st));
}

test "stat on exFAT: file, missing, root" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_exfat);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_exfat, .label = "EXSTAT" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, mount.type);

    var payload: [k_stat_payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "STORY.TXT", &payload, payload.len));

    var file: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/STORY.TXT", &file));
    try std.testing.expect(!file.is_directory);
    try std.testing.expectEqual(@as(u64, k_stat_payload_bytes), file.size_bytes);
    try std.testing.expectEqual(@as(u8, c.k_ra8_fs_attr_archive), file.attr & c.k_ra8_fs_attr_archive);
    try std.testing.expect(file.first_cluster >= 2);
    try expectEpoch(&file.created);
    try expectEpoch(&file.modified);
    try expectEpoch(&file.accessed);

    var no_slash: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "STORY.TXT", &no_slash));
    try std.testing.expectEqual(file.size_bytes, no_slash.size_bytes);

    var gone: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(mount, "/NOPE.TXT", &gone));

    var root: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/", &root));
    try std.testing.expect(root.is_directory);
    try std.testing.expectEqual(@as(u64, 0), root.size_bytes);
    try std.testing.expectEqual(mount.root_cluster, root.first_cluster);
    try std.testing.expect(!root.created.valid);
    try std.testing.expect(!root.modified.valid);
    try std.testing.expect(!root.accessed.valid);
}

test "stat on FAT: out-of-range packed date/time fields are rejected" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat16);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_fat16, .label = "TIME" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));

    var payload: [k_stat_payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "/BADA.BIN", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "/BADB.BIN", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "/BADC.BIN", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "/BADD.BIN", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "/GOOD.BIN", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));
    h = null;

    try patchU16("BADA    BIN", k_stat_off_crt_date, k_stat_date_month_zero);
    try patchU16("BADA    BIN", k_stat_off_wrt_date, k_stat_date_month_13);
    try patchU16("BADA    BIN", k_stat_off_acc_date, k_stat_date_day_zero);
    try patchU16("BADB    BIN", k_stat_off_crt_time, k_stat_time_hour_24);
    try patchU16("BADB    BIN", k_stat_off_wrt_time, k_stat_time_minute_60);
    try patchU16("BADC    BIN", k_stat_off_crt_time, k_stat_time_second_60);
    try patchU8("BADD    BIN", k_stat_off_crt_tenth, k_stat_tenth_illegal);
    try patchU16("GOOD    BIN", k_stat_off_crt_date, k_stat_date_legal);
    try patchU16("GOOD    BIN", k_stat_off_crt_time, k_stat_time_legal_crt);
    try patchU8("GOOD    BIN", k_stat_off_crt_tenth, k_stat_tenth_max);
    try patchU16("GOOD    BIN", k_stat_off_wrt_date, k_stat_date_legal);
    try patchU16("GOOD    BIN", k_stat_off_wrt_time, k_stat_time_legal);
    try patchU16("GOOD    BIN", k_stat_off_acc_date, k_stat_date_legal);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var bad_a: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BADA.BIN", &bad_a));
    try expectInvalid(&bad_a.created);
    try expectInvalid(&bad_a.modified);
    try expectInvalid(&bad_a.accessed);

    var bad_b: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BADB.BIN", &bad_b));
    try expectInvalid(&bad_b.created);
    try expectInvalid(&bad_b.modified);
    try expectEpoch(&bad_b.accessed);

    var bad_c: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BADC.BIN", &bad_c));
    try expectInvalid(&bad_c.created);
    try expectEpoch(&bad_c.modified);
    try expectEpoch(&bad_c.accessed);

    var bad_d: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BADD.BIN", &bad_d));
    try expectInvalid(&bad_d.created);
    try expectEpoch(&bad_d.modified);
    try expectEpoch(&bad_d.accessed);

    var good: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/GOOD.BIN", &good));
    try std.testing.expect(good.created.valid);
    try std.testing.expect(!good.created.utc_offset_valid);
    try std.testing.expectEqual(k_stat_exp_year, good.created.value.year);
    try std.testing.expectEqual(k_stat_exp_month, good.created.value.month);
    try std.testing.expectEqual(k_stat_exp_day, good.created.value.day);
    try std.testing.expectEqual(@as(u8, 0), good.created.value.hour);
    try std.testing.expectEqual(@as(u8, 0), good.created.value.minute);
    try std.testing.expectEqual(k_stat_exp_crt_second, good.created.value.second);
    try std.testing.expectEqual(k_stat_exp_csec, good.created.value.centisecond);

    try std.testing.expect(good.modified.valid);
    try std.testing.expectEqual(k_stat_exp_year, good.modified.value.year);
    try std.testing.expectEqual(k_stat_exp_hour, good.modified.value.hour);
    try std.testing.expectEqual(k_stat_exp_minute, good.modified.value.minute);
    try std.testing.expectEqual(k_stat_exp_second, good.modified.value.second);
    try std.testing.expectEqual(@as(u8, 0), good.modified.value.centisecond);

    try std.testing.expect(good.accessed.valid);
    try std.testing.expectEqual(k_stat_exp_year, good.accessed.value.year);
    try std.testing.expectEqual(k_stat_exp_day, good.accessed.value.day);
    try std.testing.expectEqual(@as(u8, 0), good.accessed.value.hour);
}

test "stat on exFAT: UTC-offset decoding and its inclusive span" {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_exfat);
    defer fmt_fix.internal_free_volume();
    const opts = c.ra8_fs_format_opts_t{ .type = c.k_ra8_fs_type_exfat, .label = "EXUTC" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));

    var payload: [k_stat_payload_bytes]u8 = @splat(0);
    fill(&payload);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "AAA.TXT", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h.?, "BBB.TXT", &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));
    h = null;

    try patchExfatU32('A', k_stat_off_ex_ctime, k_stat_exfat_stamp_month_zero);
    try patchExfatU8('A', k_stat_off_ex_cutc, k_stat_utc_zero_valid);
    try patchExfatU8('A', k_stat_off_ex_mutc, k_stat_utc_minus_8h);
    try patchExfatU8('A', k_stat_off_ex_autc, k_stat_utc_below_span);
    try patchExfatU8('B', k_stat_off_ex_cutc, k_stat_utc_above_span);
    try patchExfatU32('B', k_stat_off_ex_mtime, k_stat_exfat_stamp_legal);
    try patchExfatU8('B', k_stat_off_ex_m10ms, k_stat_tenth_max);
    try patchExfatU8('B', k_stat_off_ex_mutc, k_stat_utc_span_lo);
    try patchExfatU8('B', k_stat_off_ex_autc, k_stat_utc_span_hi);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var sta: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/AAA.TXT", &sta));
    try expectInvalid(&sta.created);
    try expectEpochCivil(&sta.modified);
    try std.testing.expect(sta.modified.utc_offset_valid);
    try std.testing.expectEqual(k_stat_exp_utc_minus_480, sta.modified.value.utc_offset_min);
    try expectEpoch(&sta.accessed);
    try std.testing.expectEqual(@as(i16, 0), sta.accessed.value.utc_offset_min);

    var stb: c.ra8_fs_stat_t = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mount, "/BBB.TXT", &stb));
    try expectEpoch(&stb.created);
    try std.testing.expectEqual(@as(i16, 0), stb.created.value.utc_offset_min);
    try std.testing.expect(stb.modified.valid);
    try std.testing.expect(stb.modified.utc_offset_valid);
    try std.testing.expectEqual(k_stat_exp_utc_min, stb.modified.value.utc_offset_min);
    try std.testing.expectEqual(k_stat_exp_year, stb.modified.value.year);
    try std.testing.expectEqual(k_stat_exp_month, stb.modified.value.month);
    try std.testing.expectEqual(k_stat_exp_day, stb.modified.value.day);
    try std.testing.expectEqual(k_stat_exp_hour, stb.modified.value.hour);
    try std.testing.expectEqual(k_stat_exp_minute, stb.modified.value.minute);
    try std.testing.expectEqual(k_stat_exp_mod_second, stb.modified.value.second);
    try std.testing.expectEqual(k_stat_exp_csec, stb.modified.value.centisecond);
    try expectEpochCivil(&stb.accessed);
    try std.testing.expect(stb.accessed.utc_offset_valid);
    try std.testing.expectEqual(k_stat_exp_utc_max, stb.accessed.value.utc_offset_min);
}
