//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Runtime volume-label read/set round-trips (ra8_fs_{get,set}_label).

const std = @import("std");
const c = @import("storage_test_compat");
const fmt_fix = @import("test_ra8_fs_format_fixture.zig").forC(c);

const k_lb_f16_off: usize = 43;
const k_lb_f32_off: usize = 71;
const k_lb_width: usize = 11;
const k_lb_dir_name: usize = 0;
const k_lb_dir_attr: usize = 11;
const k_lb_entry_size: usize = 32;
const k_lb_attr_volid: u8 = 0x08;
const k_lb_attr_lfn: u8 = 0x0F;
const k_lb_free_perm: u8 = 0x00;
const k_lb_free_used: u8 = 0xE5;
const k_lb_first_clus: u32 = 2;
const k_lb_xf_lbl_off: usize = 64;
const k_lb_xf_lbl_tag: u8 = 0x83;
const k_lb_inuse_bit: u8 = 0x80;
const k_lb_attr_arch: u8 = 0x20;
const k_lb_name_char: u8 = 0x41;

const k_lb_fat32_ent: u64 = 4;
const k_lb_fat32_eoc: u32 = 0x0FFFFFFF;
const k_lb_far_cluster: u32 = 128;
const k_lb_skip_none: u32 = 0;
const k_lb_skip_first: u32 = 1;

fn diskBootLabel(h: *const c.ra8_fs_mount_t, out: *[c.k_ra8_fs_label_cap]u8) []const u8 {
    const off: usize = if (h.type == c.k_ra8_fs_type_fat32) k_lb_f32_off else k_lb_f16_off;
    var n: usize = k_lb_width;
    while (n > 0 and fmt_fix.s_disk.bytes[off + n - 1] == ' ') {
        n -= 1;
    }
    @memset(out, 0);
    @memcpy(out[0..n], fmt_fix.s_disk.bytes[off .. off + n]);
    return out[0..n];
}

fn fat16FindVolid(h: *const c.ra8_fs_mount_t, out_entry: *[k_lb_entry_size]u8) bool {
    const base: usize = @intCast((h.partition_base_lba + h.first_root_lba) * fmt_fix.k_fmt_block_size);
    for (0..h.root_entries) |e| {
        const off = base + (e * k_lb_entry_size);
        const name0 = fmt_fix.s_disk.bytes[off + k_lb_dir_name];
        const attr = fmt_fix.s_disk.bytes[off + k_lb_dir_attr];
        if (name0 == k_lb_free_perm) return false;
        if (name0 == k_lb_free_used) continue;
        if (attr == k_lb_attr_lfn) continue;
        if ((attr & k_lb_attr_volid) != 0) {
            @memcpy(out_entry, fmt_fix.s_disk.bytes[off .. off + k_lb_entry_size]);
            return true;
        }
    }
    return false;
}

fn fmtMount(blocks: u32, fs_type: c.ra8_fs_type_t, label: ?[*:0]const u8) !*c.ra8_fs_mount_t {
    fmt_fix.internal_alloc_garbage_card(blocks);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = fs_type;
    opts.label = label;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_backend, &h));
    return h.?;
}

fn expectLabel(h: *c.ra8_fs_mount_t, want: []const u8) !void {
    var got: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_get_label(h, &got, got.len));
    const len = std.mem.indexOfScalar(u8, &got, 0).?;
    try std.testing.expectEqualStrings(want, got[0..len]);
}

fn clusOff(h: *const c.ra8_fs_mount_t, clus: u32) usize {
    const vlba: u64 = h.first_data_lba + (@as(u64, clus - k_lb_first_clus) * h.sectors_per_cluster);
    return @intCast((h.partition_base_lba + vlba) * fmt_fix.k_fmt_block_size);
}

fn fatLba(h: *const c.ra8_fs_mount_t, clus: u32) u64 {
    const byte_off: u64 = @as(u64, clus) * k_lb_fat32_ent;
    return h.partition_base_lba + h.first_fat_lba + (byte_off / fmt_fix.k_fmt_block_size);
}

fn fat32Set(h: *const c.ra8_fs_mount_t, clus: u32, val: u32) void {
    const off: usize = @intCast(((h.partition_base_lba + h.first_fat_lba) * fmt_fix.k_fmt_block_size) + (@as(u64, clus) * k_lb_fat32_ent));
    fmt_fix.s_disk.bytes[off] = @truncate(val & 0xFF);
    fmt_fix.s_disk.bytes[off + 1] = @truncate((val >> 8) & 0xFF);
    fmt_fix.s_disk.bytes[off + 2] = @truncate((val >> 16) & 0xFF);
    fmt_fix.s_disk.bytes[off + 3] = @truncate((val >> 24) & 0xFF);
}

fn fillOccupied(base: usize, byte_len: usize) void {
    var o: usize = 0;
    while (o < byte_len) : (o += k_lb_entry_size) {
        @memset(fmt_fix.s_disk.bytes[base + o .. base + o + k_lb_entry_size], ' ');
        fmt_fix.s_disk.bytes[base + o + k_lb_dir_name] = k_lb_name_char;
        fmt_fix.s_disk.bytes[base + o + k_lb_dir_attr] = k_lb_attr_arch;
    }
}

fn fat32FullRoot() !*c.ra8_fs_mount_t {
    fmt_fix.internal_alloc_garbage_card(fmt_fix.k_fmt_blocks_fat32);
    var opts: c.ra8_fs_format_opts_t = std.mem.zeroes(c.ra8_fs_format_opts_t);
    opts.type = c.k_ra8_fs_type_fat32;
    opts.label = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_format(&fmt_fix.s_backend, &opts));
    var h: ?*c.ra8_fs_mount_t = null;
    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&fmt_fix.s_fault_backend, &h));
    fillOccupied(clusOff(h.?, h.?.root_cluster), @as(usize, h.?.sectors_per_cluster) * fmt_fix.k_fmt_block_size);
    fmt_fix.internal_fault_reset();
    return h.?;
}

test "fw_fs label: FAT16 format/set/rewrite/clear round-trip" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "SCRATCH");
    try expectLabel(h, "SCRATCH");
    var entry: [k_lb_entry_size]u8 = @splat(0);
    try std.testing.expect(!fat16FindVolid(h, &entry));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "MYDISK"));
    try expectLabel(h, "MYDISK");
    var boot: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqualStrings("MYDISK", diskBootLabel(h, &boot));
    try std.testing.expect(fat16FindVolid(h, &entry));
    try std.testing.expectEqualSlices(u8, "MYDISK     ", entry[k_lb_dir_name .. k_lb_dir_name + k_lb_width]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "SECOND"));
    try expectLabel(h, "SECOND");
    try std.testing.expect(fat16FindVolid(h, &entry));
    try std.testing.expectEqualSlices(u8, "SECOND     ", entry[k_lb_dir_name .. k_lb_dir_name + k_lb_width]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, null));
    try expectLabel(h, "");
    try std.testing.expectEqualStrings("NO NAME", diskBootLabel(h, &boot));
    try std.testing.expect(!fat16FindVolid(h, &entry));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "SET"));
    try expectLabel(h, "SET");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, ""));
    try expectLabel(h, "");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label: unlabelled FAT16 reports empty" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, null);
    try expectLabel(h, "");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label: FAT32 set/get/clear round-trip" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_fat32, c.k_ra8_fs_type_fat32, "BIG32");
    try expectLabel(h, "BIG32");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "F32NAME"));
    try expectLabel(h, "F32NAME");
    var boot: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqualStrings("F32NAME", diskBootLabel(h, &boot));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, null));
    try expectLabel(h, "");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label: exFAT set/get/clear + create-when-absent" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat, "RTRIP");
    try expectLabel(h, "RTRIP");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "NEWEXF"));
    try expectLabel(h, "NEWEXF");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, null));
    try expectLabel(h, "");

    const root_byte = clusOff(h, h.root_cluster);
    @memset(fmt_fix.s_disk.bytes[root_byte + k_lb_xf_lbl_off .. root_byte + k_lb_xf_lbl_off + k_lb_entry_size], 0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "MADE"));
    try expectLabel(h, "MADE");
    try std.testing.expectEqual(k_lb_xf_lbl_tag, fmt_fix.s_disk.bytes[root_byte + k_lb_xf_lbl_off]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs get_label MC/DC: (handle||out) NULL pair + out_len + state" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "G");
    var out: [c.k_ra8_fs_label_cap]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_get_label(h, &out, out.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_get_label(null, &out, out.len));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_get_label(h, null, out.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_get_label(h, &out, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_get_label(h, &out, out.len));
}

test "fw_fs set_label MC/DC: (label && overlong) guard + handle/state" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, "S");
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_set_label(null, "X"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "DATA"));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_fs_set_label(h, "ABCDEFGHIJKL"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_fs_set_label(h, "Y"));
}

test "fw_fs label MC/DC: find_free_root (perm||used) slot test" {
    defer fmt_fix.internal_free_volume();
    const body = [2]u8{ 'q', 'q' };

    var h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "AA"));
    try expectLabel(h, "AA");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    fmt_fix.internal_free_volume();

    h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "D.BIN", &body, body.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(h, "D.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "BB"));
    try expectLabel(h, "BB");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
    fmt_fix.internal_free_volume();

    h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, null);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_write_file(h, "E.BIN", &body, body.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "CC"));
    try expectLabel(h, "CC");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label MC/DC: set_label_fat clearing + lookup-result guards" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, null);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "X"));
    try expectLabel(h, "X");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "Y"));
    try expectLabel(h, "Y");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, ""));
    try expectLabel(h, "");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "Z"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, null));
    try expectLabel(h, "");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label MC/DC: exfat_get_label (!present || not-0x83)" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_exfat, c.k_ra8_fs_type_exfat, "PRESENT");
    const lbl = clusOff(h, h.root_cluster) + k_lb_xf_lbl_off;

    try expectLabel(h, "PRESENT");
    fmt_fix.s_disk.bytes[lbl] &= ~k_lb_inuse_bit;
    try expectLabel(h, "");
    @memset(fmt_fix.s_disk.bytes[lbl .. lbl + k_lb_entry_size], 0);
    try expectLabel(h, "");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label: FAT32 root-walk read failure surfaces from find_vol_id" {
    defer fmt_fix.internal_free_volume();
    defer fmt_fix.internal_fault_reset();
    const h = try fat32FullRoot();
    var got: [c.k_ra8_fs_label_cap]u8 = @splat(0);

    fmt_fix.internal_fault_read_lba(fatLba(h, h.root_cluster), k_lb_skip_none);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_get_label(h, &got, got.len));

    fmt_fix.internal_fault_reset();
    try expectLabel(h, "");
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label: FAT32 root-walk read failure surfaces from find_free_root" {
    defer fmt_fix.internal_free_volume();
    defer fmt_fix.internal_fault_reset();
    const h = try fat32FullRoot();

    try std.testing.expect(k_lb_far_cluster < h.count_of_clusters);
    fat32Set(h, h.root_cluster, k_lb_far_cluster);
    fat32Set(h, k_lb_far_cluster, k_lb_fat32_eoc);
    fillOccupied(clusOff(h, k_lb_far_cluster), @as(usize, h.sectors_per_cluster) * fmt_fix.k_fmt_block_size);
    try std.testing.expect(fatLba(h, k_lb_far_cluster) != fatLba(h, h.root_cluster));

    fmt_fix.internal_fault_reset();
    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_set_label(h, "NEW"));

    fmt_fix.internal_fault_reset();
    fmt_fix.internal_fault_read_lba(fatLba(h, h.root_cluster), k_lb_skip_first);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_fs_set_label(h, "NEW"));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}

test "fw_fs label: full FAT16 root reports no_mem" {
    defer fmt_fix.internal_free_volume();
    const h = try fmtMount(fmt_fix.k_fmt_blocks_fat16, c.k_ra8_fs_type_fat16, null);
    const base: usize = @intCast((h.partition_base_lba + h.first_root_lba) * fmt_fix.k_fmt_block_size);
    fillOccupied(base, @as(usize, h.root_entries) * k_lb_entry_size);

    try std.testing.expectEqual(c.k_ra8_err_no_mem, c.ra8_fs_set_label(h, "FULL"));

    const last = base + (@as(usize, h.root_entries - 1) * k_lb_entry_size);
    fmt_fix.s_disk.bytes[last + k_lb_dir_name] = k_lb_free_used;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_set_label(h, "FULL"));
    try expectLabel(h, "FULL");

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unmount(h));
}
