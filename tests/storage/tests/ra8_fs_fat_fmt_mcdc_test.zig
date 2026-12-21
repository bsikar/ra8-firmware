//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MC/DC vectors for FAT format-time and BPB-parse compound decisions.

const std = @import("std");
const c = @import("storage_api");

const k_disk_block_size: u32 = 512;
const k_disk_blocks_fat16: u32 = 8 * 1024;
const k_tiny_total_sectors: u32 = 100;
const k_tiny_overhead_secs: u32 = 1;
const k_clear_lba: u64 = 0;
const k_clear_count: u64 = 1;
const k_bad_bytes_per_sector: u16 = 1024;
const k_fmt_byte_mask: u16 = 0xFF;

const ClrCtx = struct {
    erase_calls: u32 = 0,
    write_calls: u32 = 0,
    erase_ok: bool = true,
};

const MemDisk = struct {
    bytes: ?[]u8 = null,
    block_count: u32 = 0,
};

var s_disk: MemDisk = .{};

fn scratchPut16(off: usize, v: u16) void {
    c.g_fs_scratch[off] = @intCast(v & k_fmt_byte_mask);
    c.g_fs_scratch[off + 1] = @intCast((v >> 8) & k_fmt_byte_mask);
}

fn seedValidBpb() void {
    @memset(&c.g_fs_scratch, 0);
    c.g_fs_scratch[@intCast(c.k_bpb_off_signature_lo)] = @intCast(c.k_bpb_sig_lo);
    c.g_fs_scratch[@intCast(c.k_bpb_off_signature_hi)] = @intCast(c.k_bpb_sig_hi);
    scratchPut16(@intCast(c.k_bpb_off_bytes_per_sec), @intCast(c.k_ra8_fs_sector_min));
    c.g_fs_scratch[@intCast(c.k_bpb_off_sec_per_clus)] = 1;
    scratchPut16(@intCast(c.k_bpb_off_rsvd_sec_cnt), 1);
    c.g_fs_scratch[@intCast(c.k_bpb_off_num_fats)] = 2;
    scratchPut16(@intCast(c.k_bpb_off_fat_sz_16), 1);
}

fn clrErase(ctx: ?*anyopaque, lba: u64, count: u64) callconv(.c) c.ra8_err_t {
    _ = lba;
    _ = count;
    const clr: *ClrCtx = @ptrCast(@alignCast(ctx.?));
    clr.erase_calls += 1;
    return if (clr.erase_ok) c.k_ra8_ok else c.k_ra8_err_out_of_range;
}

fn clrWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = lba;
    _ = count;
    _ = buf;
    const clr: *ClrCtx = @ptrCast(@alignCast(ctx.?));
    clr.write_calls += 1;
    return c.k_ra8_ok;
}

fn memRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @intCast(count * k_disk_block_size);
    @memcpy(buf[0..len], d.bytes.?[off .. off + len]);
    return c.k_ra8_ok;
}

fn memWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    if (lba + count > d.block_count) return c.k_ra8_err_out_of_range;
    const off: usize = @intCast(lba * k_disk_block_size);
    const len: usize = @intCast(count * k_disk_block_size);
    @memcpy(d.bytes.?[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn memCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    const d: *MemDisk = @ptrCast(@alignCast(ctx.?));
    block_count.* = d.block_count;
    block_size.* = k_disk_block_size;
    return c.k_ra8_ok;
}

const s_backend: c.ra8_fs_backend_t = .{
    .read_block = memRead,
    .write_block = memWrite,
    .get_capacity = memCapacity,
    .ctx = &s_disk,
};

fn freeVolume() void {
    if (s_disk.bytes) |buf| {
        std.testing.allocator.free(buf);
        s_disk.bytes = null;
    }
}

fn allocCard(blocks: u32) !void {
    freeVolume();
    s_disk.block_count = blocks;
    const total: usize = @as(usize, blocks) * @as(usize, k_disk_block_size);
    const buf = try std.testing.allocator.alloc(u8, total);
    @memset(buf, 0);
    s_disk.bytes = buf;
}

test "fw_fs MC/DC: priv_parse_bpb_into_mount signature and field guards" {
    var m: c.ra8_fs_mount_t = std.mem.zeroes(c.ra8_fs_mount_t);
    m.bytes_per_sector = @intCast(c.k_ra8_fs_sector_min);

    seedValidBpb();
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_parse_bpb_into_mount(&m));

    seedValidBpb();
    c.g_fs_scratch[@intCast(c.k_bpb_off_signature_lo)] = 0x00;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.priv_parse_bpb_into_mount(&m));

    seedValidBpb();
    c.g_fs_scratch[@intCast(c.k_bpb_off_signature_hi)] = 0x00;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.priv_parse_bpb_into_mount(&m));

    seedValidBpb();
    scratchPut16(@intCast(c.k_bpb_off_bytes_per_sec), k_bad_bytes_per_sector);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.priv_parse_bpb_into_mount(&m));

    seedValidBpb();
    c.g_fs_scratch[@intCast(c.k_bpb_off_sec_per_clus)] = 0;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.priv_parse_bpb_into_mount(&m));

    seedValidBpb();
    c.g_fs_scratch[@intCast(c.k_bpb_off_num_fats)] = 0;
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.priv_parse_bpb_into_mount(&m));
}

test "fw_fs MC/DC: priv_fmt_choose_geometry sweep exhaustion" {
    var g: c.ra8_fs_fmt_geom_t = std.mem.zeroes(c.ra8_fs_fmt_geom_t);
    g.type = c.k_ra8_fs_type_fat16;
    g.total_sectors = k_tiny_total_sectors;
    g.reserved_sectors = k_tiny_overhead_secs;
    g.root_sectors = k_tiny_overhead_secs;

    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_fmt_choose_geometry(&g, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_fmt_choose_geometry(&g, 1));
}

test "fw_fs MC/DC: priv_fmt_clear_region erase-hook fast path" {
    var clr: ClrCtx = .{};
    var b: c.ra8_fs_backend_t = std.mem.zeroes(c.ra8_fs_backend_t);
    b.write_block = clrWrite;
    b.ctx = &clr;

    clr = .{ .erase_calls = 0, .write_calls = 0, .erase_ok = true };
    b.erase_blocks = clrErase;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_fmt_clear_region(&b, k_clear_lba, k_clear_count, @intCast(c.k_ra8_fs_sector_min)),
    );
    try std.testing.expectEqual(@as(u32, 1), clr.erase_calls);
    try std.testing.expectEqual(@as(u32, 0), clr.write_calls);

    clr = .{ .erase_calls = 0, .write_calls = 0, .erase_ok = true };
    b.erase_blocks = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_fmt_clear_region(&b, k_clear_lba, k_clear_count, @intCast(c.k_ra8_fs_sector_min)),
    );
    try std.testing.expectEqual(@as(u32, 0), clr.erase_calls);
    try std.testing.expect(clr.write_calls >= 1);

    clr = .{ .erase_calls = 0, .write_calls = 0, .erase_ok = false };
    b.erase_blocks = clrErase;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.priv_fmt_clear_region(&b, k_clear_lba, k_clear_count, @intCast(c.k_ra8_fs_sector_min)),
    );
    try std.testing.expectEqual(@as(u32, 1), clr.erase_calls);
    try std.testing.expect(clr.write_calls >= 1);
}

test "fw_fs MC/DC: priv_fmt_label_field copy/pad" {
    defer freeVolume();
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat16;

    try allocCard(k_disk_blocks_fat16);
    opts.label = "AB";
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    freeVolume();

    try allocCard(k_disk_blocks_fat16);
    opts.label = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&s_backend, &opts));
    h = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&s_backend, &h));
    try std.testing.expectEqual(c.k_ra8_fs_type_fat16, h.?.type);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    freeVolume();
}
