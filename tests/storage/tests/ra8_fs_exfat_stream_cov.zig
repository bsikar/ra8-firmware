const std = @import("std");
const c = @import("storage_api");
const flt_util = @import("fs_exfat_stream_fault_test_util.zig").forC(c);

const xsf_cross_len: u32 = 4200;
const xsf_slots: usize = 4;
const xsf_root_first: u32 = 3;
const xsf_root_strm: u32 = 4;
const xsf_root_end: u32 = 128;
const xsf_type_name: u8 = 0xC1;
const xsf_off_clus: u32 = 0x14;
const xsf_off_dlen: u32 = 0x18;
const xsf_bad_cluster: u32 = 1;
const xsf_fat_eoc: u32 = 0xFFFFFFFF;
const xsf_fill_a: u8 = 0x5A;
const xsf_fill_b: u8 = 0x33;
const xsf_fill_c: u8 = 0x77;
const xsf_fill_d: u8 = 0x21;
const xsf_fill_e: u8 = 0x44;

var payload: [flt_util.flt_payload]u8 = @splat(0);

fn rootAt(idx: u32) u32 {
    return (flt_util.flt.dir_lba * @as(u32, @intCast(flt_util.flt_block_size))) + (idx * @as(u32, @intCast(flt_util.flt_entry)));
}

fn fatAt(clus: u32) u32 {
    return (flt_util.flt.fat_lba * @as(u32, @intCast(flt_util.flt_block_size))) + (clus * 4);
}

fn poke32(off: u32, val: u32) void {
    const p = flt_util.flt.bytes[off .. off + 4];
    p[0] = @truncate(val);
    p[1] = @truncate(val >> 8);
    p[2] = @truncate(val >> 16);
    p[3] = @truncate(val >> 24);
}

fn peek32(off: u32) u32 {
    const p = flt_util.flt.bytes[off .. off + 4];
    return @as(u32, p[0]) | (@as(u32, p[1]) << 8) | (@as(u32, p[2]) << 16) | (@as(u32, p[3]) << 24);
}

fn makeAdjacentPair(h: *c.Ra8FsMount) u32 {
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));
    flt_util.fltMakeFile(h, "B.BIN", @intCast(flt_util.flt_small));
    return peek32(rootAt(xsf_root_strm) + xsf_off_clus);
}

fn dropFatCache(other: *c.Ra8FsMount, deep: u32) !void {
    var ef: ?*c.Ra8FsFile = null;
    var one: u8 = 0;
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(other, "A.BIN", c.k_ra8_fs_mode_read, &ef));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_seek(ef, deep));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_read(ef, @ptrCast(&one), 1, &got));
    try std.testing.expectEqual(@as(u32, 1), got);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(ef));
}

test "exfat stream cov: bitmap lookup read failure" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "X.BIN", c.k_ra8_fs_mode_write, &f));
    const one: u8 = 'x';
    flt_util.fltArmRead(flt_util.flt_region_dir);
    try std.testing.expect(c.ra8_fs_write(f, @ptrCast(&one), 1) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: contiguity probe read failure" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    @memset(&payload, xsf_fill_a);
    flt_util.fltArmRead(flt_util.flt_region_bitmap);
    try std.testing.expect(c.ra8_fs_write(f, &payload, xsf_cross_len) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: bitmap mark write failure" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    @memset(&payload, xsf_fill_a);
    flt_util.fltArmWrite(flt_util.flt_region_bitmap);
    try std.testing.expect(c.ra8_fs_write(f, &payload, xsf_cross_len) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: FAT write failure during the transition" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    _ = makeAdjacentPair(h.?);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    @memset(&payload, xsf_fill_b);
    flt_util.fltArmWrite(flt_util.flt_region_fat);
    try std.testing.expect(c.ra8_fs_write(f, &payload, xsf_cross_len) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: data sector read and write failures" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));

    @memset(&payload, xsf_fill_c);
    var f: ?*c.Ra8FsFile = null;

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    flt_util.fltArmRead(flt_util.flt_region_data);
    try std.testing.expect(c.ra8_fs_write(f, &payload, @intCast(flt_util.flt_small)) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    flt_util.fltArmWrite(flt_util.flt_region_data);
    try std.testing.expect(c.ra8_fs_write(f, &payload, @intCast(flt_util.flt_small)) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: entry-set flush read and write failures" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));

    const one: u8 = 'q';
    var f: ?*c.Ra8FsFile = null;

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    flt_util.fltArmRead(flt_util.flt_region_dir);
    try std.testing.expect(c.ra8_fs_write(f, @ptrCast(&one), 1) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    flt_util.fltArmWrite(flt_util.flt_region_dir);
    try std.testing.expect(c.ra8_fs_write(f, @ptrCast(&one), 1) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: open lookup read failure" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));

    var f: ?*c.Ra8FsFile = null;
    flt_util.fltArmRead(flt_util.flt_region_dir);
    try std.testing.expect(c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &f) != c.k_ra8_ok);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: truncate bitmap write failure" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", xsf_cross_len);

    var f: ?*c.Ra8FsFile = null;
    flt_util.fltArmWrite(flt_util.flt_region_bitmap);
    try std.testing.expect(c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_write, &f) != c.k_ra8_ok);

    var held: [xsf_slots]?*c.Ra8FsFile = @splat(null);
    for (&held) |*slot| {
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, slot));
    }
    for (held) |slot| {
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(slot));
    }
}

test "exfat stream cov: create with a full file table" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));

    var held: [xsf_slots]?*c.Ra8FsFile = @splat(null);
    for (&held) |*slot| {
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_read, slot));
    }
    var extra: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_no_mem), c.ra8_fs_open(h, "NEW.BIN", c.k_ra8_fs_mode_write, &extra));
    for (held) |slot| {
        try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(slot));
    }

    var st: c.Ra8FsStat = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_found), c.ra8_fs_stat(h, "NEW.BIN", &st));
}

test "exfat stream cov: a full root grows to hold a create" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);

    for (xsf_root_first..xsf_root_end) |i| {
        flt_util.flt.bytes[rootAt(@intCast(i))] = xsf_type_name;
    }

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "NEW.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "exfat stream cov: survey refuses a chain below cluster 2" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    const first = makeAdjacentPair(h.?);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    @memset(&payload, xsf_fill_d);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, &payload, xsf_cross_len));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_unmount(h));
    poke32(fatAt(first), xsf_bad_cluster);
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_protocol_error), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
}

test "exfat stream cov: zero length with a cluster still recorded" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    flt_util.fltMakeFile(h, "A.BIN", @intCast(flt_util.flt_small));

    const strm = rootAt(xsf_root_strm);
    poke32(strm + xsf_off_dlen, 0);
    try std.testing.expect(peek32(strm + xsf_off_clus) >= 2);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    var at: u64 = 1;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_tell(f, &at));
    try std.testing.expectEqual(@as(u64, 0), at);
    const one: u8 = 'z';
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, @ptrCast(&one), 1));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(u32, 1), peek32(strm + xsf_off_dlen));
}

test "exfat stream cov: a length with no cluster is surveyed empty" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);

    const nothing: u8 = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write_file(h, "E.BIN", @ptrCast(&nothing), 0));

    const strm = rootAt(xsf_root_strm);
    try std.testing.expectEqual(@as(u32, 0), peek32(strm + xsf_off_clus));
    poke32(strm + xsf_off_dlen, @intCast(flt_util.flt_small));

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "E.BIN", c.k_ra8_fs_mode_append, &f));
    var at: u64 = 1;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_tell(f, &at));
    try std.testing.expectEqual(@as(u64, @intCast(flt_util.flt_small)), at);
    const one: u8 = 'y';
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, @ptrCast(&one), 1));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(u32, @intCast(flt_util.flt_small)) + 1, peek32(strm + xsf_off_dlen));
    try std.testing.expect(peek32(strm + xsf_off_clus) >= 2);
}

test "exfat stream cov: the chain ends before the file does" {
    flt_util.fltBuildVolume();
    defer flt_util.fltFreeVolume();
    var h: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&h);
    defer _ = c.ra8_fs_unmount(h);
    const first = makeAdjacentPair(h.?);

    var f: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    @memset(&payload, xsf_fill_e);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_write(f, &payload, xsf_cross_len));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    const one: u8 = 'e';
    const deep: u32 = xsf_cross_len;
    var evict: ?*c.Ra8FsMount = null;
    flt_util.fltMount(&evict);
    defer _ = c.ra8_fs_unmount(evict);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    try dropFatCache(evict.?, deep);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_seek(f, deep));
    flt_util.fltArmRead(flt_util.flt_region_fat);
    try std.testing.expect(c.ra8_fs_write(f, @ptrCast(&one), 1) != c.k_ra8_ok);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_open(h, "A.BIN", c.k_ra8_fs_mode_append, &f));
    try dropFatCache(evict.?, deep);
    poke32(fatAt(first), xsf_fat_eoc);
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_seek(f, deep));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_state), c.ra8_fs_write(f, @ptrCast(&one), 1));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_fs_close(f));
}
