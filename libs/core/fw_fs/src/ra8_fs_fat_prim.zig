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

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The primitive-layer ABI tests: little-endian field access, the
    // mount-geometry reads, byte fill/copy, the end-of-chain classifier, and the
    // sector wrappers that forward to the mount's block backend.

    const fs = @import("root.zig");
    const prim = fs.prim;
    const fake = @import("fs_walker_fake.zig");

    const ok: u16 = c.ra8_ok;

    var seen_lba: u64 = 0;
    var seen_count: u32 = 0;
    var backend_err: u16 = 0;

    fn read_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]u8) u16 {
        _ = ctx;
        seen_lba = lba;
        seen_count = count;
        if (backend_err != 0) return backend_err;
        buf[0] = 0xAA;
        return ok;
    }

    fn write_block_backend(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*]const u8) u16 {
        _ = ctx;
        seen_lba = lba;
        seen_count = count;
        _ = buf;
        if (backend_err != 0) return backend_err;
        return ok;
    }

    fn mount() c.FsMount {
        var m: c.FsMount = .{};
        m.bytes_per_sector = 512;
        m.sectors_per_cluster = 4;
        m.type = c.ra8_fs_type_fat16;
        m.partition_base_lba = 100;
        m.backend.read_block = read_block_backend;
        m.backend.write_block = write_block_backend;
        return m;
    }

    test "little-endian field reads and the 16-bit writer round-trip" {
        var buf: [8]u8 = .{ 0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF };
        try std.testing.expectEqual(@as(u16, 0x2301), prim.rd16(&buf));
        try std.testing.expectEqual(@as(u32, 0x67452301), prim.rd32(&buf));
        try std.testing.expectEqual(@as(u64, 0xEFCDAB8967452301), prim.rd64(&buf));
        var out: [2]u8 = @splat(0);
        prim.wr16(&out, 0xBEEF);
        try std.testing.expectEqualSlices(u8, &.{ 0xEF, 0xBE }, &out);
    }

    test "geometry reads come from the mount fields" {
        const m = mount();
        try std.testing.expectEqual(@as(u32, 512), prim.bps(&m));
        try std.testing.expectEqual(@as(u32, 2048), prim.cluster_bytes(&m));
        try std.testing.expectEqual(@as(u32, 16), prim.dir_eps(&m));
    }

    test "byte fill and byte copy" {
        var dst: [6]u8 = @splat(0);
        prim.byte_fill(&dst, 0x5A, 6);
        try std.testing.expectEqualSlices(u8, &.{ 0x5A, 0x5A, 0x5A, 0x5A, 0x5A, 0x5A }, &dst);
        var other: [6]u8 = @splat(0x11);
        other[3] = 0x22;
        var dst2: [6]u8 = @splat(0);
        prim.byte_copy(&dst2, &other, 6);
        try std.testing.expectEqualSlices(u8, &other, &dst2);
    }

    test "end-of-chain thresholds are per FAT type" {
        var m = mount();
        m.type = c.ra8_fs_type_fat12;
        try std.testing.expect(!prim.is_eoc(&m, 0x0FF7));
        try std.testing.expect(prim.is_eoc(&m, 0x0FF8));
        m.type = c.ra8_fs_type_fat16;
        try std.testing.expect(!prim.is_eoc(&m, 0xFFF7));
        try std.testing.expect(prim.is_eoc(&m, 0xFFFF));
        m.type = c.ra8_fs_type_fat32;
        try std.testing.expect(!prim.is_eoc(&m, 0x0FFFFFF7));
        try std.testing.expect(prim.is_eoc(&m, 0x0FFFFFF8));
        m.type = c.ra8_fs_type_exfat;
        try std.testing.expect(!prim.is_eoc(&m, 0xFFFFFFF7));
        try std.testing.expect(prim.is_eoc(&m, 0xFFFFFFFF));
    }

    test "sector read forwards to the backend with the partition base added" {
        seen_lba = 0;
        seen_count = 0;
        backend_err = 0;
        fake.reset(c.ra8_fs_type_fat16);
        const mp = @constCast(fake.mount());
        mp.*.partition_base_lba = 100;
        mp.*.backend.read_block = read_block_backend;
        mp.*.backend.write_block = write_block_backend;
        var buf: [16]u8 = @splat(0);
        try std.testing.expectEqual(ok, prim.read_sector(mp, 5, &buf));
        try std.testing.expectEqual(@as(u64, 105), seen_lba);
        try std.testing.expectEqual(@as(u32, 1), seen_count);
        try std.testing.expectEqual(@as(u8, 0xAA), buf[0]);
    }

    test "sector write forwards to the backend with the partition base added" {
        seen_lba = 0;
        seen_count = 0;
        backend_err = 0;
        fake.reset(c.ra8_fs_type_fat16);
        const mp = @constCast(fake.mount());
        mp.*.partition_base_lba = 100;
        mp.*.backend.read_block = read_block_backend;
        mp.*.backend.write_block = write_block_backend;
        const buf: [16]u8 = @splat(0x77);
        try std.testing.expectEqual(ok, prim.write_sector(mp, 9, &buf));
        try std.testing.expectEqual(@as(u64, 109), seen_lba);
        try std.testing.expectEqual(@as(u32, 1), seen_count);
    }

    test "backend errors propagate through the sector wrappers" {
        backend_err = 0xBEEF;
        fake.reset(c.ra8_fs_type_fat16);
        const mp = @constCast(fake.mount());
        mp.*.backend.read_block = read_block_backend;
        mp.*.backend.write_block = write_block_backend;
        var buf: [16]u8 = @splat(0);
        try std.testing.expectEqual(@as(u16, 0xBEEF), prim.read_sector(mp, 1, &buf));
        try std.testing.expectEqual(@as(u16, 0xBEEF), prim.write_sector(mp, 1, &buf));
        backend_err = 0;
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
