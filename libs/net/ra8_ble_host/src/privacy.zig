//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.4 LE Privacy: Resolvable Private Address (RPA) generation,
//! IRK resolution (Vol 6 Part B 1.3.2.2 & Vol 3 Part H 2.2.2), and periodic
//! RPA rotation scheduler (`TGAP(private_addr_int)`). Zero heap allocation.

const std = @import("std");
const types = @import("types.zig");
const sc = @import("smp_crypto.zig");

const BleError = types.BleError;
const BdAddr = types.BdAddr;

/// Default RPA rotation period: 15 minutes (`TGAP(private_addr_int)` = 900 s).
pub const default_rotation_interval_ms: u32 = 900_000;

/// Returns true if the 2 MSBs of the 48-bit address are `0b01` (RPA).
pub fn isRpa(addr: BdAddr) bool {
    return (addr.bytes[5] & 0xC0) == 0x40;
}

/// Returns true if the 2 MSBs are `0b11` (Static Device Address).
pub fn isStaticRandom(addr: BdAddr) bool {
    return (addr.bytes[5] & 0xC0) == 0xC0;
}

/// Returns true if the 2 MSBs are `0b00` (Non-Resolvable Private Address).
pub fn isNonResolvable(addr: BdAddr) bool {
    return (addr.bytes[5] & 0xC0) == 0x00;
}

/// Generate a spec-compliant Resolvable Private Address from `irk_le` (wire
/// LSB-first IRK) and caller RNG. Wire format: `hash_le[0..3] || prand_le[3..6]`.
pub fn generateRpa(irk_le: [16]u8, rng: types.Rng) BdAddr {
    var prand_be: [3]u8 = undefined;
    var attempts: usize = 0;
    while (attempts < 16) : (attempts += 1) {
        rng.fill(&prand_be);
        // Set 2 MSBs to 0b01 (Vol 6 Part B 1.3.2.2).
        prand_be[0] = (prand_be[0] & 0x3F) | 0x40;
        const low22: u24 = (@as(u24, prand_be[0] & 0x3F) << 16) |
            (@as(u24, prand_be[1]) << 8) |
            @as(u24, prand_be[2]);
        if (low22 != 0 and low22 != 0x3F_FFFF) break;
    }
    const final_low22: u24 = (@as(u24, prand_be[0] & 0x3F) << 16) |
        (@as(u24, prand_be[1]) << 8) |
        @as(u24, prand_be[2]);
    if (final_low22 == 0 or final_low22 == 0x3F_FFFF) {
        prand_be[2] ^= 0x01;
    }
    var irk_be = sc.reverseBytes(16, irk_le);
    defer std.crypto.secureZero(u8, &irk_be);
    const hash_be = sc.ah(irk_be, prand_be);
    const hash_le = sc.reverseBytes(3, hash_be);
    const prand_le = sc.reverseBytes(3, prand_be);
    return .{ .bytes = .{
        hash_le[0],  hash_le[1],  hash_le[2],
        prand_le[0], prand_le[1], prand_le[2],
    } };
}

/// Resolve an incoming RPA against `irk_le` (wire LSB-first) in constant time.
pub fn resolveRpa(addr: BdAddr, irk_le: [16]u8) bool {
    if (!isRpa(addr)) return false;
    const prand_be = sc.reverseBytes(3, addr.bytes[3..6].*);
    const hash_be = sc.reverseBytes(3, addr.bytes[0..3].*);
    var irk_be = sc.reverseBytes(16, irk_le);
    defer std.crypto.secureZero(u8, &irk_be);
    return sc.eql3(sc.ah(irk_be, prand_be), hash_be);
}

/// Periodic local RPA rotation scheduler.
pub const RpaManager = struct {
    enabled: bool = false,
    local_irk_le: [16]u8 = @splat(0),
    rotation_interval_ms: u32 = default_rotation_interval_ms,
    elapsed_ms: u32 = 0,
    current_rpa: BdAddr = BdAddr.zero,
    rotation_count: u32 = 0,

    pub fn reset(self: *RpaManager) void {
        std.crypto.secureZero(u8, &self.local_irk_le);
        self.* = .{};
    }

    pub fn enable(self: *RpaManager, local_irk_le: [16]u8, interval_ms: u32, rng: types.Rng) BleError!BdAddr {
        if (interval_ms == 0) return error.InvalidParameter;
        self.enabled = true;
        self.local_irk_le = local_irk_le;
        self.rotation_interval_ms = interval_ms;
        self.elapsed_ms = 0;
        self.current_rpa = generateRpa(local_irk_le, rng);
        self.rotation_count = 1;
        return self.current_rpa;
    }

    pub fn disable(self: *RpaManager) void {
        self.enabled = false;
        self.elapsed_ms = 0;
    }

    /// Force immediate rotation to a distinct fresh RPA.
    pub fn rotateNow(self: *RpaManager, rng: types.Rng) BleError!BdAddr {
        if (!self.enabled) return error.InvalidState;
        const prev = self.current_rpa;
        var next = generateRpa(self.local_irk_le, rng);
        var tries: usize = 0;
        while (next.eql(prev) and tries < 8) : (tries += 1) {
            next = generateRpa(self.local_irk_le, rng);
        }
        self.current_rpa = next;
        self.elapsed_ms = 0;
        self.rotation_count +|= 1;
        return next;
    }

    /// Advance elapsed time by `delta_ms`. Returns a newly rotated RPA if the
    /// rotation interval expired, or `null` otherwise.
    pub fn tick(self: *RpaManager, delta_ms: u32, rng: types.Rng) BleError!?BdAddr {
        if (!self.enabled) return null;
        self.elapsed_ms +|= delta_ms;
        if (self.elapsed_ms >= self.rotation_interval_ms) {
            return try self.rotateNow(rng);
        }
        return null;
    }
};

const testing = std.testing;
const sim = @import("sim.zig");

test "RPA generation, resolution, and Core Spec Appendix D.7 vector" {
    const irk_be = [16]u8{
        0xec, 0x02, 0x34, 0xa3, 0x57, 0xc8, 0xad, 0x05,
        0x34, 0x10, 0x10, 0xa6, 0x0a, 0x39, 0x7d, 0x9b,
    };
    const irk_le = sc.reverseBytes(16, irk_be);
    const spec_rpa = BdAddr{ .bytes = .{ 0xaa, 0xfb, 0x0d, 0x94, 0x81, 0x70 } };
    try testing.expect(isRpa(spec_rpa));
    try testing.expect(resolveRpa(spec_rpa, irk_le));

    var wrong_irk = irk_le;
    wrong_irk[0] ^= 0xFF;
    try testing.expect(!resolveRpa(spec_rpa, wrong_irk));

    var drng = sim.DeterministicRng.init(0x1747_0001);
    var mgr = RpaManager{};
    const rpa1 = try mgr.enable(irk_le, 1_000, drng.rng());
    try testing.expect(isRpa(rpa1));
    try testing.expect(resolveRpa(rpa1, irk_le));
    try testing.expectEqual(@as(?BdAddr, null), try mgr.tick(500, drng.rng()));
    const rpa2 = (try mgr.tick(500, drng.rng())).?;
    try testing.expect(isRpa(rpa2));
    try testing.expect(resolveRpa(rpa2, irk_le));
    try testing.expect(!rpa1.eql(rpa2));
    try testing.expectEqual(@as(u32, 2), mgr.rotation_count);

    // Stuck all-zero RNG still yields a spec-compliant non-zero prand RPA.
    const ZeroRng = struct {
        fn fill(_: ?*anyopaque, out: []u8) void {
            @memset(out, 0);
        }
    };
    const zrng = types.Rng{ .ctx = null, .fill_bytes = ZeroRng.fill };
    const zrpa = generateRpa(irk_le, zrng);
    try testing.expect(isRpa(zrpa));
    try testing.expect(resolveRpa(zrpa, irk_le));
    const z_low22: u24 = (@as(u24, zrpa.bytes[5] & 0x3F) << 16) |
        (@as(u24, zrpa.bytes[4]) << 8) | @as(u24, zrpa.bytes[3]);
    try testing.expect(z_low22 != 0 and z_low22 != 0x3F_FFFF);
    mgr.reset();
    for (mgr.local_irk_le) |b| try testing.expectEqual(@as(u8, 0), b);
}
