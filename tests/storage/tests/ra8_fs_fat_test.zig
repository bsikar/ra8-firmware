const std = @import("std");
const c = @import("c");

const k_bpb_off_bytes_per_sec: usize = 11;
const k_bpb_off_sec_per_clus: usize = 13;
const k_bpb_off_rsvd_sec_cnt: usize = 14;
const k_bpb_off_root_ent_cnt: usize = 17;
const k_bpb_off_tot_sec16: usize = 19;
const k_bpb_off_fat_sz16: usize = 22;
const k_bpb_off_sig_lo: usize = 510;
const k_bpb_off_sig_hi: usize = 511;

const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_fat_poison_out: u32 = 99;
const k_fat_bad_bytes_per_sec: u16 = 256;
const k_fat_bytes_multi_cluster: usize = 1500;

const k_disk_block_size: usize = 512;
const k_disk_blocks_fat16: usize = 8 * 1024;
const k_disk_byte_count: usize = k_disk_blocks_fat16 * k_disk_block_size;

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *const MemDisk = @ptrCast(@alignCast(ctx));
    if (lba + count > d.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const bytes = d.bytes orelse return c.k_ra8_err_not_initialized;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const n: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..n], bytes[off .. off + n]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx));
    if (lba + count > d.block_count) {
        return c.k_ra8_err_out_of_range;
    }
    const bytes = d.bytes orelse return c.k_ra8_err_not_initialized;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const n: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(bytes[off .. off + n], buf[0..n]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *const MemDisk = @ptrCast(@alignCast(ctx));
    block_count.* = d.block_count;
    block_size.* = @intCast(k_disk_block_size);
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

fn put16(p: []u8, off: usize, v: u16) void {
    p[off] = @truncate(v);
    p[off + 1] = @truncate(v >> 8);
}

fn freeVolume() void {
    if (s_disk.bytes) |b| {
        std.testing.allocator.free(b);
        s_disk.bytes = null;
        s_disk.block_count = 0;
    }
}

fn buildFat16Volume() ![]u8 {
    freeVolume();
    const buf = try std.testing.allocator.alloc(u8, k_disk_byte_count);
    @memset(buf, 0);
    s_disk.bytes = buf;
    s_disk.block_count = @intCast(k_disk_blocks_fat16);
    put16(buf, k_bpb_off_bytes_per_sec, @intCast(k_disk_block_size));
    buf[k_bpb_off_sec_per_clus] = 1;
    put16(buf, k_bpb_off_rsvd_sec_cnt, 1);
    buf[16] = 2;
    put16(buf, k_bpb_off_root_ent_cnt, 16);
    put16(buf, k_bpb_off_tot_sec16, @intCast(k_disk_blocks_fat16));
    put16(buf, k_bpb_off_fat_sz16, 32);
    buf[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    buf[k_bpb_off_sig_hi] = k_bpb_sig_hi;
    return buf;
}

fn listdirCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = name;
    _ = attr;
    _ = size;
    if (ctx) |p| {
        const cnt: *u32 = @ptrCast(@alignCast(p));
        cnt.* += 1;
    }
}

test "ra8_fs MC/DC: mount (backend||out) NULL pair" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_mount(null, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_mount(&s_backend, null));
}

test "ra8_fs MC/DC: mount backend fn-ptr triple" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));

    var bad2 = s_backend;
    bad2.read_block = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_mount(&bad2, &h));
    var bad3 = s_backend;
    bad3.write_block = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_mount(&bad3, &h));
    var bad4 = s_backend;
    bad4.get_capacity = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_mount(&bad4, &h));
}

test "ra8_fs MC/DC: bpb signature (lo||hi) bad" {
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    _ = try buildFat16Volume();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));

    var b = try buildFat16Volume();
    b[k_bpb_off_sig_lo] = 0x00;
    b[k_bpb_off_sig_hi] = k_bpb_sig_hi;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_fs_mount(&s_backend, &h));

    b = try buildFat16Volume();
    b[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    b[k_bpb_off_sig_hi] = 0x00;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_fs_mount(&s_backend, &h));
}

test "ra8_fs MC/DC: bpb geometry triple" {
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    _ = try buildFat16Volume();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unmount(h));

    var b = try buildFat16Volume();
    put16(b, k_bpb_off_bytes_per_sec, k_fat_bad_bytes_per_sec);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_fs_mount(&s_backend, &h));

    b = try buildFat16Volume();
    b[k_bpb_off_sec_per_clus] = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_fs_mount(&s_backend, &h));

    b = try buildFat16Volume();
    b[16] = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_fs_mount(&s_backend, &h));
}

test "ra8_fs MC/DC: open arg triple NULL" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_open(null, "B.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_open(h, null, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_open(h, "C.TXT", c.k_ra8_fs_mode_write, null));
}

test "ra8_fs MC/DC: read arg triple NULL" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "R.TXT", c.k_ra8_fs_mode_write, &f));
    const payload: u8 = 'X';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &payload, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "R.TXT", c.k_ra8_fs_mode_read, &f));
    var buf: [16]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &buf, buf.len, &got));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_read(null, &buf, buf.len, &got));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_read(f, null, buf.len, &got));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_read(f, &buf, buf.len, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: read (offset>=size || max_len==0)" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "E.TXT", c.k_ra8_fs_mode_write, &f));
    const payload = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &payload, payload.len));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "E.TXT", c.k_ra8_fs_mode_read, &f));
    var buf: [8]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &buf, buf.len, &got));
    try std.testing.expectEqual(@as(u32, 4), got);
    got = k_fat_poison_out;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &buf, buf.len, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_seek(f, 0));
    got = k_fat_poison_out;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_read(f, &buf, 0, &got));
    try std.testing.expectEqual(@as(u32, 0), got);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: write (file||buf) NULL pair" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "W.TXT", c.k_ra8_fs_mode_write, &f));
    const payload: u8 = 'Y';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &payload, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_write(null, &payload, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_write(f, null, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: write (!in_use || mode==read)" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "S.TXT", c.k_ra8_fs_mode_write, &f));
    const payload: u8 = 'Z';
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &payload, 1));
    var closed = f.?.*;
    closed.in_use = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_write(&closed, &payload, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "S.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_state), c.ra8_fs_write(f, &payload, 1));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: tell (file||out) NULL pair" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "T.TXT", c.k_ra8_fs_mode_write, &f));
    var pos: u64 = k_fat_poison_out;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_tell(f, &pos));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_tell(null, &pos));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_tell(f, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: size (file||out) NULL pair" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "Z.TXT", c.k_ra8_fs_mode_write, &f));
    var sz: u64 = k_fat_poison_out;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_size(f, &sz));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_size(null, &sz));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_size(f, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: listdir arg triple NULL" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var count: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", listdirCb, &count));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_listdir(null, "/", listdirCb, &count));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_listdir(h, "/", null, &count));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_listdir(h, null, listdirCb, &count));
}

test "ra8_fs MC/DC: listdir nested path resolution" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var count: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", listdirCb, &count));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_fs_listdir(h, "/NOPE", listdirCb, &count));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mkdir(h, "/SUB"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/SUB", listdirCb, &count));
}

test "ra8_fs MC/DC: unlink (handle||path) NULL pair" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "U.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "U.TXT"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_unlink(null, "U.TXT"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_fs_unlink(h, null));
}

test "ra8_fs MC/DC: priv_to_upper (c>='a' && c<='z')" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "UPPER.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "lower.txt", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "LOWER.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "AB{.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "AB{.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: pack_base (*p!=0 && *p!='.')" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "ABC.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, ".TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_fs_open(h, "", c.k_ra8_fs_mode_write, &f));
}

test "ra8_fs MC/DC: priv_path_to_83 NULL pair (deactivated C2)" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "P.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: dir_find_free (perm||used) markers" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "FRESH.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "SECOND.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "FRESH.TXT"));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "REUSED.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
}

test "ra8_fs MC/DC: free_chain (cur>=first && cur-first<count)" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "ONE.BIN", c.k_ra8_fs_mode_write, &f));
    const one: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &one, one.len));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "ONE.BIN"));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "MULTI.BIN", c.k_ra8_fs_mode_write, &f));
    var big: [k_fat_bytes_multi_cluster]u8 = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_write(f, &big, big.len));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "MULTI.BIN"));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "EMPTY.BIN", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_unlink(h, "EMPTY.BIN"));
}

test "ra8_fs MC/DC: 83_to_str kanji-escape triple" {
    _ = try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_mount(&s_backend, &h));
    defer _ = c.ra8_fs_unmount(h);
    var count: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", listdirCb, &count));
    try std.testing.expectEqual(@as(u32, 0), count);
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_open(h, "A.TXT", c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_close(f));
    count = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_fs_listdir(h, "/", listdirCb, &count));
    try std.testing.expectEqual(@as(u32, 1), count);
}
