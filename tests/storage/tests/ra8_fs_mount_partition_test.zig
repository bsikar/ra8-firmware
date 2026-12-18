const std = @import("std");
const c = @import("storage_test_compat");
const fm_util = @import("fs_fat_mount_test_util.zig").forC(c);

const k_mp_part_sectors: u32 = 8192;
const k_mp_base0: u32 = 2048;
const k_mp_base1: u32 = 10240;
const k_mp_card_sectors: u32 = 18432;
const k_mp_small_card: u32 = 4;

const k_mp_mbr_stride: usize = 16;
const k_mp_mbr_type_fat16: u8 = 0x0E;
const k_mp_gpt_stride: usize = 128;
const k_mp_gpt_ent_lba: usize = 0x20;
const k_mp_gpt_ent_lba_hi: usize = 0x24;
const k_mp_gpt_hdr_lba: u32 = 2;
const k_mp_gpt_hdr_count: u32 = 4;
const k_mp_gpt_entry_bytes: u32 = 128;
const k_mp_read_buf: usize = 32;

const s_mp_basic_guid = [16]u8{
    0xA2, 0xA0, 0xD0, 0xEB, 0xE5, 0xB9, 0x33, 0x44,
    0x87, 0xC0, 0x68, 0xB6, 0xB7, 0x26, 0x99, 0xC7,
};

const SubDev = struct {
    base: u32,
    sectors: u32,
};

fn subRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *const SubDev = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    if (lba + count > d.sectors) return c.k_ra8_err_out_of_range;
    return fm_util.internal_mc_read(@ptrCast(&fm_util.s_disk), lba + d.base, count, buf);
}

fn subWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *const SubDev = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    if (lba + count > d.sectors) return c.k_ra8_err_out_of_range;
    return fm_util.internal_mc_write(@ptrCast(&fm_util.s_disk), lba + d.base, count, buf);
}

fn subCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *const SubDev = @ptrCast(@alignCast(ctx orelse return c.k_ra8_err_null_ptr));
    block_count.* = d.sectors;
    block_size.* = fm_util.k_mc_blk;
    return c.k_ra8_ok;
}

const NamesT = struct {
    count: u32 = 0,
    saw_p0: i32 = 0,
    saw_p1: i32 = 0,
};

fn namesCb(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    const n: *NamesT = @ptrCast(@alignCast(ctx orelse return));
    n.count += 1;
    const s = std.mem.span(@as([*:0]const u8, @ptrCast(name)));
    if (std.mem.eql(u8, s, "P0.TXT") or std.mem.eql(u8, s, "G0.TXT")) {
        n.saw_p0 = 1;
    }
    if (std.mem.eql(u8, s, "P1.TXT") or std.mem.eql(u8, s, "G1.TXT")) {
        n.saw_p1 = 1;
    }
}

fn seedPartition(base: u32, fname: [*:0]const u8, text: []const u8) !void {
    var d = SubDev{ .base = base, .sectors = k_mp_part_sectors };
    const be = c.ra8_fs_backend_t{
        .read_block = subRead,
        .write_block = subWrite,
        .erase_blocks = null,
        .get_capacity = subCapacity,
        .ctx = &d,
    };
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&be, &opts));

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &h));
    const mount = h.?;
    defer _ = c.ra8_fs_unmount(mount);

    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mount, fname, c.k_ra8_fs_mode_write, &f));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write(f, text.ptr, @intCast(text.len)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn assertFileBytes(h: *c.ra8_fs_mount_t, name: [*:0]const u8, expected: []const u8) !void {
    var f: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(h, name, c.k_ra8_fs_mode_read, &f));
    var buf: [k_mp_read_buf]u8 = @splat(0);
    var got: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_read(f, &buf, @intCast(expected.len), &got));
    try std.testing.expectEqual(@as(u32, @intCast(expected.len)), got);
    try std.testing.expectEqualSlices(u8, expected, buf[0..expected.len]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_close(f));
}

fn writeMbrEntry(mbr: [*]u8, idx: u8, ptype: u8, lba: u32) void {
    const slot: usize = @as(usize, idx) * k_mp_mbr_stride;
    mbr[fm_util.k_mbr_off_part_type + slot] = ptype;
    fm_util.internal_put32(mbr, @intCast(fm_util.k_mbr_off_part_lba + slot), lba);
}

fn writeGptBasicEntry(sector: [*]u8, idx: u8, lba: u32) void {
    const slot: usize = @as(usize, idx) * k_mp_gpt_stride;
    @memcpy(sector[slot .. slot + s_mp_basic_guid.len], &s_mp_basic_guid);
    fm_util.internal_put32(sector, @intCast(slot + k_mp_gpt_ent_lba), lba);
}

fn gptPrologue(count: u32) [*]u8 {
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, k_mp_gpt_hdr_lba);
    const lba1 = &fm_util.s_disk.bytes[fm_util.k_mc_blk];
    fm_util.internal_write_gpt_header(lba1, k_mp_gpt_hdr_lba, 0, count, k_mp_gpt_entry_bytes);
    return @ptrCast(fm_util.s_disk.bytes + (2 * fm_util.k_mc_blk));
}

test "ra8_fs_mount_partition: MBR selects partition 1 then 0" {
    fm_util.internal_alloc_disk(k_mp_card_sectors);
    defer fm_util.internal_free_disk();
    try seedPartition(k_mp_base0, "P0.TXT", "partition-zero");
    try seedPartition(k_mp_base1, "P1.TXT", "partition-one");

    const mbr: [*]u8 = fm_util.s_disk.bytes;
    mbr[fm_util.k_bpb_off_sig0] = fm_util.k_bpb_sig0_val;
    mbr[fm_util.k_bpb_off_sig1] = fm_util.k_bpb_sig1_val;
    writeMbrEntry(mbr, 0, k_mp_mbr_type_fat16, k_mp_base0);
    writeMbrEntry(mbr, 1, k_mp_mbr_type_fat16, k_mp_base1);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount_partition(&fm_util.s_backend, 1, &h));
    try std.testing.expectEqual(@as(u64, k_mp_base1), h.?.partition_base_lba);
    var n1: NamesT = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h.?, "/", namesCb, &n1));
    try std.testing.expectEqual(@as(u32, 1), n1.count);
    try std.testing.expectEqual(@as(i32, 1), n1.saw_p1);
    try std.testing.expectEqual(@as(i32, 0), n1.saw_p0);
    try assertFileBytes(h.?, "P1.TXT", "partition-one");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount_partition(&fm_util.s_backend, 0, &h));
    try std.testing.expectEqual(@as(u64, k_mp_base0), h.?.partition_base_lba);
    try assertFileBytes(h.?, "P0.TXT", "partition-zero");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));
}

test "ra8_fs_mount_partition: MBR index errors" {
    fm_util.internal_alloc_disk(k_mp_small_card);
    defer fm_util.internal_free_disk();
    const mbr: [*]u8 = fm_util.s_disk.bytes;
    mbr[fm_util.k_bpb_off_sig0] = fm_util.k_bpb_sig0_val;
    mbr[fm_util.k_bpb_off_sig1] = fm_util.k_bpb_sig1_val;
    writeMbrEntry(mbr, 0, k_mp_mbr_type_fat16, 3);
    writeMbrEntry(mbr, 2, k_mp_mbr_type_fat16, 0);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount_partition(&fm_util.s_backend, 4, &h));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mount_partition(&fm_util.s_backend, 1, &h));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount_partition(&fm_util.s_backend, 2, &h));
}

test "ra8_fs_mount_partition: GPT selects the second Basic Data volume" {
    fm_util.internal_alloc_disk(k_mp_card_sectors);
    defer fm_util.internal_free_disk();
    try seedPartition(k_mp_base0, "G0.TXT", "gpt-zero");
    try seedPartition(k_mp_base1, "G1.TXT", "gpt-one");
    const entries = gptPrologue(k_mp_gpt_hdr_count);
    writeGptBasicEntry(entries, 0, k_mp_base0);
    writeGptBasicEntry(entries, 1, k_mp_base1);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount_partition(&fm_util.s_backend, 1, &h));
    try std.testing.expectEqual(@as(u64, k_mp_base1), h.?.partition_base_lba);
    var n1: NamesT = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(h.?, "/", namesCb, &n1));
    try std.testing.expectEqual(@as(u32, 1), n1.count);
    try std.testing.expectEqual(@as(i32, 1), n1.saw_p1);
    try std.testing.expectEqual(@as(i32, 0), n1.saw_p0);
    try assertFileBytes(h.?, "G1.TXT", "gpt-one");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));

    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount_partition(&fm_util.s_backend, 0, &h));
    try std.testing.expectEqual(@as(u64, k_mp_base0), h.?.partition_base_lba);
    try assertFileBytes(h.?, "G0.TXT", "gpt-zero");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));
}

test "ra8_fs_mount_partition: GPT index errors" {
    fm_util.internal_alloc_disk(k_mp_small_card);
    defer fm_util.internal_free_disk();
    const entries = gptPrologue(k_mp_gpt_hdr_count);
    writeGptBasicEntry(entries, 0, 3);
    const e2: usize = 2 * k_mp_gpt_stride;
    @memcpy(entries[e2 .. e2 + s_mp_basic_guid.len], &s_mp_basic_guid);
    entries[e2 + k_mp_gpt_ent_lba_hi] = 1;
    writeGptBasicEntry(entries, 3, 0);

    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount_partition(&fm_util.s_backend, 4, &h));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mount_partition(&fm_util.s_backend, 1, &h));
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount_partition(&fm_util.s_backend, 2, &h));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount_partition(&fm_util.s_backend, 3, &h));
}

test "ra8_fs_mount_partition: GPT header + entry-read faults" {
    defer fm_util.internal_free_disk();
    var h: ?*c.ra8_fs_mount_t = null;

    fm_util.internal_alloc_disk(k_mp_small_card);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, k_mp_gpt_hdr_lba);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_fs_mount_partition(&fm_util.s_backend, 0, &h));
    fm_util.internal_free_disk();

    fm_util.internal_alloc_disk(3);
    fm_util.internal_write_protective_mbr(fm_util.s_disk.bytes, k_mp_gpt_hdr_lba);
    fm_util.internal_write_gpt_header(&fm_util.s_disk.bytes[fm_util.k_mc_blk], k_mp_gpt_hdr_lba, 0, 8, k_mp_gpt_entry_bytes);
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_fs_mount_partition(&fm_util.s_backend, 4, &h));
}

test "ra8_fs_mount_partition: no partition table returns not_found" {
    fm_util.internal_alloc_disk(k_mp_small_card);
    defer fm_util.internal_free_disk();
    var h: ?*c.ra8_fs_mount_t = null;

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mount_partition(&fm_util.s_backend, 0, &h));
    fm_util.s_disk.bytes[fm_util.k_bpb_off_sig0] = fm_util.k_bpb_sig0_val;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mount_partition(&fm_util.s_backend, 0, &h));
}

test "ra8_fs_mount_partition: superfloppy still mounts via the default" {
    fm_util.internal_build_fat16_volume();
    defer fm_util.internal_free_disk();
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fm_util.s_backend, &h));
    try std.testing.expectEqual(@as(u64, 0), h.?.partition_base_lba);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h.?));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_mount_partition(&fm_util.s_backend, 0, &h));
}
