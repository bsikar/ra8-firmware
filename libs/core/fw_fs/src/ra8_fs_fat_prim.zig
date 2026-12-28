//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The primitive layer: little-endian field access, the mount-geometry reads,
//! the byte fill/copy helpers, the end-of-chain classifier, and the sector
//! read/write wrappers that forward to the mount's block backend. Every other
//! unit in the adapter builds on these; nothing here allocates.
//!
//! (RA8FW-1097): the readers, the 16-bit writer,
//! the byte fill/copy, the geometry reads, the backend wrappers, and the
//! end-of-chain check now come from Zig. The FAT entry get/set layer and its
//! FAT12 straddle helpers stay in C until the test fakes run on a real block
//! backend (the next slice).

const std = @import("std");
const c = @import("standalone_fs_types.zig");

const Mount = c.FsMount;
/// Read a little-endian 16-bit field.
pub fn rd16(p: [*]const u8) u16 {
    return @as(u16, p[0]) | (@as(u16, p[1]) << 8);
}

/// Read a little-endian 32-bit field.
pub fn rd32(p: [*]const u8) u32 {
    return @as(u32, p[0]) | (@as(u32, p[1]) << 8) | (@as(u32, p[2]) << 16) | (@as(u32, p[3]) << 24);
}

/// Read a little-endian 64-bit field.
pub fn rd64(p: [*]const u8) u64 {
    return @as(u64, rd32(p)) | (@as(u64, rd32(p + 4)) << 32);
}

/// Write a little-endian 16-bit field.
pub fn wr16(p: [*]u8, v: u16) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> 8);
}

/// Bytes per sector, straight from the mount geometry.
pub fn bps(m: *const Mount) u32 {
    return @as(u32, m.bytes_per_sector);
}

/// Bytes per cluster: sectors per cluster times bytes per sector.
pub fn cluster_bytes(m: *const Mount) u32 {
    return @as(u32, m.sectors_per_cluster) * @as(u32, m.bytes_per_sector);
}

/// Directory entries per sector: 32 bytes per MS FAT directory entry.
pub fn dir_eps(m: *const Mount) u32 {
    return @as(u32, m.bytes_per_sector) / c.ra8_fs_dir_entry_bytes;
}

/// Fill `n` bytes with `value`.
pub fn byte_fill(dst: [*]u8, value: u8, n: u32) void {
    if (n == 0) return;
    @memset(dst[0..n], value);
}

/// Copy `n` bytes from `src` to `dst`.
pub fn byte_copy(dst: [*]u8, src: [*]const u8, n: u32) void {
    if (n == 0) return;
    @memcpy(dst[0..n], src[0..n]);
}

/// Read one sector through the mount's block backend, adding the partition
/// base LBA so callers work in volume-relative sector numbers.
pub fn read_sector(m: *const Mount, lba: u64, buf: [*]u8) u16 {
    // fail closed: a mount without a block backend is a configuration
    // error, not a crash; callers get not_supported and can report it.
    if (m.backend.read_block == null) return c.ra8_err_not_supported;
    const abs = std.math.add(u64, lba, m.partition_base_lba) catch return c.ra8_err_out_of_range;
    const read_fn = m.backend.read_block orelse return c.ra8_err_null_ptr;
    return read_fn(m.backend.ctx, abs, 1, buf);
}

/// Write one sector through the mount's block backend, adding the partition
/// base LBA so callers work in volume-relative sector numbers.
pub fn write_sector(m: *const Mount, lba: u64, buf: [*]const u8) u16 {
    if (m.backend.write_block == null) return c.ra8_err_not_supported;
    const abs = std.math.add(u64, lba, m.partition_base_lba) catch return c.ra8_err_out_of_range;
    const write_fn = m.backend.write_block orelse return c.ra8_err_null_ptr;
    return write_fn(m.backend.ctx, abs, 1, buf);
}

/// Whether `value` reads as an end-of-chain marker on this FAT type. The
/// thresholds come from the MS FAT spec sec 4.1/4.2 and the exFAT spec.
pub fn is_eoc(m: *const Mount, value: u32) bool {
    return switch (m.type) {
        .fat12 => value >= c.cluster_eoc_min_fat12,
        .fat16 => value >= c.cluster_eoc_min_fat16,
        .exfat => value >= c.cluster_eoc_min_exfat,
        else => value >= c.cluster_eoc_min_fat32,
    };
}
