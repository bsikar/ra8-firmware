//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static zero-heap BLE SMP Bonding Store supporting LTK, IRK, identity
//! address, CSRK, anti-replay signing counters, RPA resolution lookup, and
//! deterministic binary serialization with CRC-32 integrity validation for
//! non-volatile flash persistence on RA8 targets.

const std = @import("std");
const types = @import("types.zig");
const sc = @import("smp_crypto.zig");

const BleError = types.BleError;
const BdAddr = types.BdAddr;
const AddrType = types.AddrType;
const SecurityLevel = types.SecurityLevel;

pub const max_bonds: usize = 8;

/// Serialized header magic (`"RB8B"`).
const wire_magic: [4]u8 = .{ 'R', 'B', '8', 'B' };
const wire_version: u8 = 1;
const wire_header_len: usize = 8; // magic(4) + ver(1) + count(1) + reserved(2)
const wire_entry_len: usize = 76;
const wire_crc_len: usize = 4;

/// Maximum serialized byte footprint for a full `BondStore`.
pub const max_serialized_len: usize = wire_header_len + (max_bonds * wire_entry_len) + wire_crc_len;

/// Stored LE Secure Connections bond entry.
pub const BondEntry = struct {
    in_use: bool = false,
    peer_addr_type: AddrType = .public,
    peer_addr: BdAddr = BdAddr.zero,
    /// LTK stored in HCI LSB-first wire order.
    ltk_le: [16]u8 = @splat(0),
    security: SecurityLevel = .encrypted,

    /// Optional peer Identity Resolving Key (LSB-first wire order).
    has_irk: bool = false,
    irk_le: [16]u8 = @splat(0),
    has_identity_addr: bool = false,
    identity_addr_type: AddrType = .public,
    identity_addr: BdAddr = BdAddr.zero,

    /// Optional peer Connection Signature Resolving Key (LSB-first wire order)
    /// and monotonic signing counters for ATT Signed Writes (0xD2).
    has_csrk: bool = false,
    csrk_le: [16]u8 = @splat(0),
    peer_sign_counter: u32 = 0,
    peer_sign_counter_set: bool = false,
    local_sign_counter: u32 = 0,

    /// Check if `rpa` resolves against this bond's stored peer IRK.
    pub fn matchesRpa(self: *const BondEntry, rpa: BdAddr) bool {
        if (!self.in_use or !self.has_irk) return false;
        if ((rpa.bytes[5] & 0xC0) != 0x40) return false;
        const prand_be = sc.reverseBytes(3, rpa.bytes[3..6].*);
        const hash_be = sc.reverseBytes(3, rpa.bytes[0..3].*);
        const irk_be = sc.reverseBytes(16, self.irk_le);
        return sc.eql3(sc.ah(irk_be, prand_be), hash_be);
    }

    /// Validate and advance the peer's monotonic ATT signing counter (anti-replay).
    pub fn checkAndAdvancePeerSignCounter(self: *BondEntry, counter: u32) bool {
        if (self.peer_sign_counter_set and counter <= self.peer_sign_counter) {
            return false;
        }
        self.peer_sign_counter = counter;
        self.peer_sign_counter_set = true;
        return true;
    }

    /// Allocate the next outbound local signing counter.
    pub fn nextLocalSignCounter(self: *BondEntry) u32 {
        const cur = self.local_sign_counter;
        self.local_sign_counter +%= 1;
        return cur;
    }

    /// Securely wipe cryptographic keys (LTK, IRK, CSRK) and reset entry.
    pub fn zeroize(self: *BondEntry) void {
        std.crypto.secureZero(u8, &self.ltk_le);
        std.crypto.secureZero(u8, &self.irk_le);
        std.crypto.secureZero(u8, &self.csrk_le);
        self.* = .{};
    }
};

/// Static zero-heap bond store keyed by peer address, identity address, or IRK/RPA.
pub const BondStore = struct {
    entries: [max_bonds]BondEntry = @splat(.{}),
    next_evict: usize = 0,

    pub fn clear(self: *BondStore) void {
        for (&self.entries) |*e| e.zeroize();
        self.next_evict = 0;
    }

    pub fn count(self: *const BondStore) usize {
        var n: usize = 0;
        for (self.entries) |e| {
            if (e.in_use) n += 1;
        }
        return n;
    }

    pub fn findRef(self: *const BondStore, addr_type: AddrType, addr: BdAddr) ?*const BondEntry {
        for (&self.entries) |*e| {
            if (!e.in_use) continue;
            if (e.peer_addr_type == addr_type and e.peer_addr.eql(addr)) return e;
            if (e.has_identity_addr and e.identity_addr_type == addr_type and e.identity_addr.eql(addr)) return e;
        }
        if (addr_type == .random and (addr.bytes[5] & 0xC0) == 0x40) {
            return self.findByRpa(addr);
        }
        return null;
    }

    pub fn find(self: *const BondStore, addr_type: AddrType, addr: BdAddr) ?BondEntry {
        const ref = self.findRef(addr_type, addr) orelse return null;
        return ref.*;
    }

    pub fn findMut(self: *BondStore, addr_type: AddrType, addr: BdAddr) ?*BondEntry {
        for (&self.entries) |*e| {
            if (!e.in_use) continue;
            if (e.peer_addr_type == addr_type and e.peer_addr.eql(addr)) return e;
            if (e.has_identity_addr and e.identity_addr_type == addr_type and e.identity_addr.eql(addr)) return e;
        }
        if (addr_type == .random and (addr.bytes[5] & 0xC0) == 0x40) {
            return self.findByRpaMut(addr);
        }
        return null;
    }

    pub fn findByRpa(self: *const BondStore, rpa: BdAddr) ?*const BondEntry {
        for (&self.entries) |*e| {
            if (e.matchesRpa(rpa)) return e;
        }
        return null;
    }

    pub fn findByRpaMut(self: *BondStore, rpa: BdAddr) ?*BondEntry {
        for (&self.entries) |*e| {
            if (e.matchesRpa(rpa)) return e;
        }
        return null;
    }

    /// Insert or update a bond. Refuses to overwrite an existing bond with a
    /// lower `SecurityLevel` (e.g. unauthenticated Just Works overwriting an
    /// authenticated bond) unless the caller explicitly removed it first.
    pub fn upsert(
        self: *BondStore,
        addr_type: AddrType,
        addr: BdAddr,
        ltk_le: [16]u8,
        sec: SecurityLevel,
    ) bool {
        if (self.findMut(addr_type, addr)) |existing| {
            if (!sec.meets(existing.security)) {
                return false;
            }
            existing.peer_addr_type = addr_type;
            existing.peer_addr = addr;
            existing.ltk_le = ltk_le;
            existing.security = sec;
            return true;
        }
        for (&self.entries) |*e| {
            if (!e.in_use) {
                e.* = .{
                    .in_use = true,
                    .peer_addr_type = addr_type,
                    .peer_addr = addr,
                    .ltk_le = ltk_le,
                    .security = sec,
                };
                return true;
            }
        }
        // Prefer evicting an unauthenticated bond before an authenticated bond.
        var evict_idx = self.next_evict % max_bonds;
        for (0..max_bonds) |offset| {
            const candidate = (self.next_evict + offset) % max_bonds;
            if (!self.entries[candidate].security.meets(.authenticated)) {
                evict_idx = candidate;
                break;
            }
        }
        self.next_evict = (evict_idx + 1) % max_bonds;
        self.entries[evict_idx].zeroize();
        self.entries[evict_idx] = .{
            .in_use = true,
            .peer_addr_type = addr_type,
            .peer_addr = addr,
            .ltk_le = ltk_le,
            .security = sec,
        };
        return true;
    }

    pub fn put(
        self: *BondStore,
        addr_type: AddrType,
        addr: BdAddr,
        ltk_le: [16]u8,
        sec: SecurityLevel,
    ) void {
        _ = self.upsert(addr_type, addr, ltk_le, sec);
    }

    pub fn setPeerIrk(self: *BondStore, addr_type: AddrType, addr: BdAddr, irk_le: [16]u8) bool {
        const entry = self.findMut(addr_type, addr) orelse return false;
        entry.has_irk = true;
        entry.irk_le = irk_le;
        return true;
    }

    pub fn setPeerIdentityAddr(
        self: *BondStore,
        addr_type: AddrType,
        addr: BdAddr,
        id_type: AddrType,
        id_addr: BdAddr,
    ) bool {
        const entry = self.findMut(addr_type, addr) orelse return false;
        entry.has_identity_addr = true;
        entry.identity_addr_type = id_type;
        entry.identity_addr = id_addr;
        return true;
    }

    pub fn setPeerCsrk(self: *BondStore, addr_type: AddrType, addr: BdAddr, csrk_le: [16]u8) bool {
        const entry = self.findMut(addr_type, addr) orelse return false;
        entry.has_csrk = true;
        entry.csrk_le = csrk_le;
        entry.peer_sign_counter = 0;
        entry.peer_sign_counter_set = false;
        return true;
    }

    pub fn remove(self: *BondStore, addr_type: AddrType, addr: BdAddr) bool {
        if (self.findMut(addr_type, addr)) |e| {
            e.zeroize();
            return true;
        }
        return false;
    }

    /// Serialize active bonds into `out` with magic header and CRC-32 trailer
    /// for non-volatile persistence.
    pub fn serialize(self: *const BondStore, out: []u8) BleError![]const u8 {
        const n = self.count();
        const total = wire_header_len + (n * wire_entry_len) + wire_crc_len;
        if (out.len < total) return error.BufferTooSmall;

        @memcpy(out[0..4], &wire_magic);
        out[4] = wire_version;
        out[5] = @intCast(n);
        out[6] = 0;
        out[7] = 0;

        var pos: usize = wire_header_len;
        for (self.entries) |e| {
            if (!e.in_use) continue;
            var flags: u8 = 0;
            if (e.has_irk) flags |= 0x01;
            if (e.has_identity_addr) flags |= 0x02;
            if (e.has_csrk) flags |= 0x04;
            if (e.peer_sign_counter_set) flags |= 0x08;

            out[pos] = flags;
            out[pos + 1] = @backingInt(e.peer_addr_type);
            @memcpy(out[pos + 2 .. pos + 8], &e.peer_addr.bytes);
            out[pos + 8] = @backingInt(e.security);
            out[pos + 9] = @backingInt(e.identity_addr_type);
            @memcpy(out[pos + 10 .. pos + 16], &e.identity_addr.bytes);
            @memcpy(out[pos + 16 .. pos + 32], &e.ltk_le);
            @memcpy(out[pos + 32 .. pos + 48], &e.irk_le);
            @memcpy(out[pos + 48 .. pos + 64], &e.csrk_le);
            types.writeU32Le(out[pos + 64 .. pos + 68], e.peer_sign_counter);
            types.writeU32Le(out[pos + 68 .. pos + 72], e.local_sign_counter);
            @memset(out[pos + 72 .. pos + 76], 0);
            pos += wire_entry_len;
        }

        const crc = std.hash.Crc32.hash(out[0..pos]);
        types.writeU32Le(out[pos .. pos + 4], crc);
        return out[0..total];
    }

    /// Restore bond table from a serialized image, validating magic, version,
    /// length, and CRC-32 before mutating state.
    pub fn deserialize(self: *BondStore, raw: []const u8) BleError!usize {
        if (raw.len < wire_header_len + wire_crc_len) return error.Truncated;
        if (!std.mem.eql(u8, raw[0..4], &wire_magic)) return error.InvalidPdu;
        if (raw[4] != wire_version) return error.NotSupported;
        const n: usize = raw[5];
        if (n > max_bonds) return error.InvalidLength;
        const expected_len = wire_header_len + (n * wire_entry_len) + wire_crc_len;
        if (raw.len != expected_len) return error.InvalidLength;

        const body_end = expected_len - wire_crc_len;
        const expected_crc = types.readU32Le(raw[body_end .. body_end + 4]);
        const actual_crc = std.hash.Crc32.hash(raw[0..body_end]);
        if (expected_crc != actual_crc) return error.ConfirmMismatch;

        var parsed: [max_bonds]BondEntry = @splat(.{});
        errdefer for (&parsed) |*e| e.zeroize();
        var pos: usize = wire_header_len;
        for (0..n) |i| {
            const flags = raw[pos];
            const peer_type = try AddrType.fromByte(raw[pos + 1]);
            const sec = switch (raw[pos + 8]) {
                0 => SecurityLevel.none,
                1 => SecurityLevel.encrypted,
                2 => SecurityLevel.authenticated,
                3 => SecurityLevel.lesc_authenticated,
                else => return error.InvalidParameter,
            };
            const id_type = try AddrType.fromByte(raw[pos + 9]);

            parsed[i] = .{
                .in_use = true,
                .peer_addr_type = peer_type,
                .peer_addr = .{ .bytes = raw[pos + 2 ..][0..6].* },
                .security = sec,
                .has_irk = (flags & 0x01) != 0,
                .has_identity_addr = (flags & 0x02) != 0,
                .has_csrk = (flags & 0x04) != 0,
                .peer_sign_counter_set = (flags & 0x08) != 0,
                .identity_addr_type = id_type,
                .identity_addr = .{ .bytes = raw[pos + 10 ..][0..6].* },
                .ltk_le = raw[pos + 16 ..][0..16].*,
                .irk_le = raw[pos + 32 ..][0..16].*,
                .csrk_le = raw[pos + 48 ..][0..16].*,
                .peer_sign_counter = types.readU32Le(raw[pos + 64 .. pos + 68]),
                .local_sign_counter = types.readU32Le(raw[pos + 68 .. pos + 72]),
            };
            pos += wire_entry_len;
        }

        for (&self.entries) |*e| e.zeroize();
        self.entries = parsed;
        self.next_evict = n % max_bonds;
        return n;
    }
};

const testing = std.testing;

test "BondStore serialize/deserialize round-trip, corruption rejection, and RPA lookup" {
    var store = BondStore{};
    const addr = BdAddr{ .bytes = .{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 } };
    const id_addr = BdAddr{ .bytes = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF } };
    const ltk = [16]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    // Core Spec Appendix D.7 IRK (LSB-first on wire).
    const irk_be = [16]u8{
        0xec, 0x02, 0x34, 0xa3, 0x57, 0xc8, 0xad, 0x05,
        0x34, 0x10, 0x10, 0xa6, 0x0a, 0x39, 0x7d, 0x9b,
    };
    const irk_le = sc.reverseBytes(16, irk_be);
    const csrk = [16]u8{ 0xA1, 0xB2, 0xC3, 0xD4, 0xE5, 0xF6, 0x07, 0x18, 0x29, 0x3A, 0x4B, 0x5C, 0x6D, 0x7E, 0x8F, 0x90 };

    store.put(.random, addr, ltk, .lesc_authenticated);
    try testing.expect(store.setPeerIrk(.random, addr, irk_le));
    try testing.expect(store.setPeerIdentityAddr(.random, addr, .public, id_addr));
    try testing.expect(store.setPeerCsrk(.random, addr, csrk));
    const e_mut = store.findMut(.random, addr).?;
    try testing.expect(e_mut.checkAndAdvancePeerSignCounter(0));
    try testing.expect(!e_mut.checkAndAdvancePeerSignCounter(0));
    try testing.expect(e_mut.checkAndAdvancePeerSignCounter(5));
    try testing.expectEqual(@as(u32, 0), e_mut.nextLocalSignCounter());
    try testing.expectEqual(@as(u32, 1), e_mut.nextLocalSignCounter());

    var buf: [max_serialized_len]u8 = undefined;
    const blob = try store.serialize(&buf);

    // Corrupt a byte -> deserialize fails without mutating target store.
    var bad: [max_serialized_len]u8 = undefined;
    @memcpy(bad[0..blob.len], blob);
    bad[10] ^= 0x80;
    var restored = BondStore{};
    try testing.expectError(error.ConfirmMismatch, restored.deserialize(bad[0..blob.len]));
    try testing.expectEqual(@as(usize, 0), restored.count());

    // Valid deserialize restores all fields + signing counters + RPA lookup.
    const n = try restored.deserialize(blob);
    try testing.expectEqual(@as(usize, 1), n);
    const got = restored.find(.public, id_addr).?;
    try testing.expectEqualSlices(u8, &ltk, &got.ltk_le);
    try testing.expectEqualSlices(u8, &irk_le, &got.irk_le);
    try testing.expectEqualSlices(u8, &csrk, &got.csrk_le);
    try testing.expectEqual(@as(u32, 5), got.peer_sign_counter);
    try testing.expectEqual(@as(u32, 2), got.local_sign_counter);

    // RPA with prand = 0x708194 (MSB) -> hash = 0x0dfbaa (MSB) -> wire LSB-first:
    // hash_le = {0xaa, 0xfb, 0x0d}, prand_le = {0x94, 0x81, 0x70}
    const rpa = BdAddr{ .bytes = .{ 0xaa, 0xfb, 0x0d, 0x94, 0x81, 0x70 } };
    const by_rpa = restored.findByRpa(rpa).?;
    try testing.expectEqualSlices(u8, &ltk, &by_rpa.ltk_le);

    // Removing a bond securely wipes LTK/IRK/CSRK bytes in-place.
    try testing.expect(restored.remove(.public, id_addr));
    for (restored.entries[0].ltk_le) |b| try testing.expectEqual(@as(u8, 0), b);
    for (restored.entries[0].irk_le) |b| try testing.expectEqual(@as(u8, 0), b);
    for (restored.entries[0].csrk_le) |b| try testing.expectEqual(@as(u8, 0), b);
}

test "BondStore.upsert blocks unauthenticated/lower-security overwrite of authenticated bond" {
    var store = BondStore{};
    const addr = BdAddr{ .bytes = .{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 } };
    const auth_ltk: [16]u8 = @splat(0xAA);
    const jw_ltk: [16]u8 = @splat(0xBB);

    try std.testing.expect(store.upsert(.public, addr, auth_ltk, .lesc_authenticated));
    // Downgrade to .encrypted or .authenticated must be rejected without modifying LTK.
    try std.testing.expect(!store.upsert(.public, addr, jw_ltk, .encrypted));
    try std.testing.expect(!store.upsert(.public, addr, jw_ltk, .authenticated));
    const got = store.find(.public, addr).?;
    try std.testing.expectEqual(SecurityLevel.lesc_authenticated, got.security);
    try std.testing.expectEqualSlices(u8, &auth_ltk, &got.ltk_le);

    // Equal security overwrite succeeds.
    const new_auth_ltk: [16]u8 = @splat(0xCC);
    try std.testing.expect(store.upsert(.public, addr, new_auth_ltk, .lesc_authenticated));
    try std.testing.expectEqualSlices(u8, &new_auth_ltk, &store.find(.public, addr).?.ltk_le);
}
