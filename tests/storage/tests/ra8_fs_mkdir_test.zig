const std = @import("std");
const c = @import("storage_test_compat");

const k_bpb_off_bytes_per_sec: usize = 11;
const k_bpb_off_sec_per_clus: usize = 13;
const k_bpb_off_rsvd_sec_cnt: usize = 14;
const k_bpb_off_num_fats: usize = 16;
const k_bpb_off_root_ent_cnt: usize = 17;
const k_bpb_off_tot_sec16: usize = 19;
const k_bpb_off_fat_sz16: usize = 22;
const k_bpb_off_sig_lo: usize = 510;
const k_bpb_off_sig_hi: usize = 511;

const k_bpb_sig_lo: u8 = 0x55;
const k_bpb_sig_hi: u8 = 0xAA;
const k_mkdir_seed_small: u32 = 0x11;
const k_mkdir_seed_medium: u32 = 0x55;
const k_mkdir_seed_large: u32 = 0x7A;
const k_mkdir_seed_stride: u32 = 5;
const k_mkdir_bytes_tiny: usize = 64;
const k_mkdir_bytes_small: usize = 200;

const k_disk_block_size: u32 = 512;
const k_disk_blocks_fat16: u32 = 8 * 1024;

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    const bytes = d.bytes orelse return c.k_ra8_err_null_ptr;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(buf[0..len], bytes[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    const bytes = d.bytes orelse return c.k_ra8_err_null_ptr;
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @as(usize, @intCast(lba)) * k_disk_block_size;
    const len: usize = @as(usize, count) * k_disk_block_size;
    @memcpy(bytes[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    block_count.* = d.block_count;
    block_size.* = k_disk_block_size;
    return c.k_ra8_ok;
}

const s_backend = c.ra8_fs_backend_t{
    .read_block = memRead,
    .write_block = memWrite,
    .erase_blocks = null,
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
    }
    s_disk.block_count = 0;
}

fn buildFat16Volume() !void {
    freeVolume();
    const byte_count: usize = k_disk_blocks_fat16 * k_disk_block_size;
    const bytes = try std.testing.allocator.alloc(u8, byte_count);
    @memset(bytes, 0);
    s_disk.bytes = bytes;
    s_disk.block_count = k_disk_blocks_fat16;

    put16(bytes, k_bpb_off_bytes_per_sec, k_disk_block_size);
    bytes[k_bpb_off_sec_per_clus] = 1;
    put16(bytes, k_bpb_off_rsvd_sec_cnt, 1);
    bytes[k_bpb_off_num_fats] = 2;
    put16(bytes, k_bpb_off_root_ent_cnt, 16);
    put16(bytes, k_bpb_off_tot_sec16, @truncate(k_disk_blocks_fat16));
    put16(bytes, k_bpb_off_fat_sz16, 32);
    bytes[k_bpb_off_sig_lo] = k_bpb_sig_lo;
    bytes[k_bpb_off_sig_hi] = k_bpb_sig_hi;
}

const ScanCtx = struct {
    want: []const u8,
    count: u32 = 0,
    found: bool = false,
    found_attr: u8 = 0,
};

fn scanCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = size;
    const sc: *ScanCtx = @ptrCast(@alignCast(ctx orelse return));
    sc.count += 1;
    const s = std.mem.span(@as([*:0]const u8, @ptrCast(name)));
    if (std.mem.eql(u8, s, sc.want)) {
        sc.found = true;
        sc.found_attr = attr;
    }
}

fn fill(buf: []u8, seed: u32) void {
    for (buf, 0..) |*b, i| {
        const v: u32 = @as(u32, @intCast(i)) *% k_mkdir_seed_stride +% seed;
        b.* = @truncate(v);
    }
}

test "mkdir basic + root listing" {
    try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_err_exists, c.ra8_fs_mkdir(mount, "/BOOKS"));

    var sc = ScanCtx{ .want = "BOOKS" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/", scanCb, &sc));
    try std.testing.expect(sc.found);
    try std.testing.expect((sc.found_attr & c.k_ra8_fs_attr_directory) != 0);
}

test "file inside a subdirectory" {
    try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));

    var data: [k_mkdir_bytes_small]u8 = @splat(0);
    fill(&data, k_mkdir_seed_small);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/BOOKS/A.TXT", &data, data.len));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/BOOKS/A.TXT", c.k_ra8_fs_mode_read, &f));
    var got: [k_mkdir_bytes_small]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, got.len, &got_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(u32, data.len), got_len);
    try std.testing.expectEqualSlices(u8, &data, &got);

    var sc = ScanCtx{ .want = "A.TXT" };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mount, "/BOOKS", scanCb, &sc));
    try std.testing.expect(sc.found);
}

test "nested directories two levels deep" {
    try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS/SCIFI"));

    var data: [k_mkdir_bytes_tiny]u8 = @splat(0);
    fill(&data, k_mkdir_seed_medium);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/BOOKS/SCIFI/X.TXT", &data, data.len));

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/BOOKS/SCIFI/X.TXT", c.k_ra8_fs_mode_read, &f));
    var got: [k_mkdir_bytes_tiny]u8 = @splat(0);
    var got_len: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &got, got.len, &got_len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(@as(u32, data.len), got_len);
    try std.testing.expectEqualSlices(u8, &data, &got);
}

test "mkdir error paths" {
    try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mkdir(null, "/X"));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mkdir(mount, null));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mkdir(mount, "/NOPE/X"));

    const data: [8]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/F.TXT", &data, data.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_mkdir(mount, "/F.TXT/X"));
}

test "rename + unlink inside a subdirectory" {
    try buildFat16Volume();
    defer freeVolume();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mkdir(mount, "/BOOKS"));

    var data: [16]u8 = @splat(0);
    fill(&data, k_mkdir_seed_large);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(mount, "/BOOKS/A.TXT", &data, data.len));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mount, "/BOOKS/A.TXT", "/BOOKS/B.TXT"));
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, "/BOOKS/B.TXT", c.k_ra8_fs_mode_read, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(mount, "/BOOKS/A.TXT", c.k_ra8_fs_mode_read, &f));

    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_fs_rename(mount, "/BOOKS/B.TXT", "/C.TXT"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mount, "/BOOKS/B.TXT"));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_open(mount, "/BOOKS/B.TXT", c.k_ra8_fs_mode_read, &f));
}
