//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap SPKI SHA-256 TLS certificate pinning table and policy validator
//! (`RA8FW-1977`).
//!
//! Security invariants:
//! - Primary + independent backup SPKI SHA-256 pins enable zero-downtime key
//!   rotation (`rotatePins` promotes backup -> primary and installs a fresh
//!   backup pin with monotonic `pin_epoch`).
//! - Critical network services (`opds`, `kosync`, `ota`) are strictly
//!   fail-closed: unpinned hosts, expired pins, unset clocks (`now_unix_s == 0`),
//!   and mismatched SPKI digests are unconditionally rejected.
//! - Digest comparisons run in constant time (`std.crypto.timing_safe.eql`).

const std = @import("std");
const Sha256 = std.crypto.hash.sha2.Sha256;

pub const max_pin_entries: usize = 16;
pub const max_host_len: usize = 64;

/// Default warning window before pin expiry (`14` days in seconds).
pub const default_expiry_warn_window_s: u64 = 14 * 24 * 60 * 60;

pub const PinError = error{
    TableFull,
    InvalidHost,
    InvalidPin,
    PolicyMustBeFailClosed,
    PinNotFound,
    HostNotPinned,
    PinMismatch,
    PinExpired,
    PinNotYetValid,
    ClockUnset,
    EpochRollback,
    CorruptData,
    BufferTooSmall,
};

pub const ServiceKind = enum(u8) {
    opds = 0,
    kosync = 1,
    ota = 2,
    custom = 3,

    /// Returns true for core firmware/reader services that MUST fail closed.
    pub fn requiresFailClosed(self: ServiceKind) bool {
        return switch (self) {
            .opds, .kosync, .ota => true,
            .custom => false,
        };
    }
};

pub const PinPolicy = enum(u8) {
    fail_closed = 0,
    report_only = 1,
};

pub const PinMatchKind = enum(u8) {
    matched_primary = 0,
    matched_backup = 1,
};

pub const PinValidationResult = struct {
    matched: PinMatchKind,
    service: ServiceKind,
    pin_epoch: u32,
    expires_at_unix_s: u64,
    rotation_recommended: bool,
};

/// Single SPKI SHA-256 pin record for `(service, host)`.
pub const PinEntry = struct {
    occupied: bool = false,
    service: ServiceKind = .opds,
    policy: PinPolicy = .fail_closed,
    host_len: u8 = 0,
    has_backup: bool = false,
    pin_epoch: u32 = 0,
    not_before_unix_s: u64 = 0,
    expires_at_unix_s: u64 = 0,
    host: [max_host_len]u8 = @splat(0),
    primary_spki_sha256: [32]u8 = @splat(0),
    backup_spki_sha256: [32]u8 = @splat(0),

    pub fn hostSlice(self: *const PinEntry) []const u8 {
        return self.host[0..@min(@as(usize, self.host_len), max_host_len)];
    }
};

/// Computes the canonical SPKI SHA-256 pin digest from raw DER-encoded
/// SubjectPublicKeyInfo bytes.
pub fn computeSpkiSha256(spki_der: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    Sha256.hash(spki_der, &out, .{});
    return out;
}

/// Zero-heap SPKI SHA-256 certificate pinning table with primary+backup rotation.
pub const TlsPinTable = struct {
    const magic: [4]u8 = .{ 'R', 'A', '8', 'P' };
    const format_version: u16 = 1;
    const header_bytes: usize = 8; // magic:4, ver:2, count:2
    const entry_wire_bytes: usize = 24 + max_host_len + 32 + 32; // 152 bytes
    const footer_bytes: usize = 4; // crc32
    pub const max_serialized_bytes: usize = header_bytes + (max_pin_entries * entry_wire_bytes) + footer_bytes;

    entries: [max_pin_entries]PinEntry = @splat(.{}),
    reject_count: u32 = 0,
    backup_hit_count: u32 = 0,
    report_only_violations: u32 = 0,

    pub fn init() TlsPinTable {
        return .{};
    }

    pub fn count(self: *const TlsPinTable) usize {
        var n: usize = 0;
        for (self.entries) |e| {
            if (e.occupied) n += 1;
        }
        return n;
    }

    /// Inserts or updates a pin entry for `(service, host)`.
    /// Enforces fail-closed policy for `opds`, `kosync`, and `ota`, rejects
    /// all-zero digests or identical primary/backup pins, and prevents
    /// downgrading `pin_epoch` on an existing host.
    pub fn upsert(
        self: *TlsPinTable,
        service: ServiceKind,
        host: []const u8,
        primary_spki_sha256: [32]u8,
        backup_spki_sha256: ?[32]u8,
        not_before_unix_s: u64,
        expires_at_unix_s: u64,
        pin_epoch: u32,
        policy: PinPolicy,
    ) PinError!void {
        if (service.requiresFailClosed() and policy != .fail_closed) {
            return error.PolicyMustBeFailClosed;
        }
        var norm_buf: [max_host_len]u8 = @splat(0);
        const norm_host = try normalizeHost(host, &norm_buf);

        if (isAllZero(&primary_spki_sha256)) return error.InvalidPin;
        if (backup_spki_sha256) |b| {
            if (isAllZero(&b)) return error.InvalidPin;
            if (std.crypto.timing_safe.eql([32]u8, primary_spki_sha256, b)) return error.InvalidPin;
        }
        if (expires_at_unix_s == 0 or expires_at_unix_s <= not_before_unix_s) {
            return error.InvalidPin;
        }
        if (pin_epoch == 0) return error.InvalidPin;

        const slot_idx = if (self.findIndex(service, norm_host)) |idx| blk: {
            if (pin_epoch < self.entries[idx].pin_epoch) return error.EpochRollback;
            break :blk idx;
        } else self.findFreeSlot() orelse return error.TableFull;

        const e = &self.entries[slot_idx];
        e.* = .{
            .occupied = true,
            .service = service,
            .policy = policy,
            .host_len = @intCast(norm_host.len),
            .has_backup = backup_spki_sha256 != null,
            .pin_epoch = pin_epoch,
            .not_before_unix_s = not_before_unix_s,
            .expires_at_unix_s = expires_at_unix_s,
            .host = norm_buf,
            .primary_spki_sha256 = primary_spki_sha256,
            .backup_spki_sha256 = backup_spki_sha256 orelse @splat(0),
        };
    }

    /// Performs zero-downtime pin rotation for `(service, host)`:
    /// promotes the existing `backup_spki_sha256` to `primary_spki_sha256`,
    /// installs `new_backup_spki_sha256` (must be non-zero and distinct from
    /// the promoted primary), advances `pin_epoch`, and updates `expires_at_unix_s`.
    pub fn rotatePins(
        self: *TlsPinTable,
        service: ServiceKind,
        host: []const u8,
        new_backup_spki_sha256: [32]u8,
        new_not_before_unix_s: u64,
        new_expires_at_unix_s: u64,
        new_pin_epoch: u32,
    ) PinError!void {
        var norm_buf: [max_host_len]u8 = @splat(0);
        const norm_host = try normalizeHost(host, &norm_buf);
        const idx = self.findIndex(service, norm_host) orelse return error.PinNotFound;
        const e = &self.entries[idx];

        if (!e.has_backup) return error.InvalidPin;
        if (isAllZero(&new_backup_spki_sha256)) return error.InvalidPin;
        if (std.crypto.timing_safe.eql([32]u8, e.backup_spki_sha256, new_backup_spki_sha256)) {
            return error.InvalidPin;
        }
        if (new_pin_epoch <= e.pin_epoch) return error.EpochRollback;
        if (new_expires_at_unix_s == 0 or new_expires_at_unix_s <= new_not_before_unix_s) {
            return error.InvalidPin;
        }

        e.primary_spki_sha256 = e.backup_spki_sha256;
        e.backup_spki_sha256 = new_backup_spki_sha256;
        e.has_backup = true;
        e.not_before_unix_s = new_not_before_unix_s;
        e.expires_at_unix_s = new_expires_at_unix_s;
        e.pin_epoch = new_pin_epoch;
    }

    /// Removes the pin entry for `(service, host)`.
    pub fn remove(self: *TlsPinTable, service: ServiceKind, host: []const u8) bool {
        var norm_buf: [max_host_len]u8 = @splat(0);
        const norm_host = normalizeHost(host, &norm_buf) catch return false;
        const idx = self.findIndex(service, norm_host) orelse return false;
        self.entries[idx] = .{};
        return true;
    }

    /// Validates a single peer certificate SPKI SHA-256 digest against the table.
    pub fn validatePeerSpki(
        self: *TlsPinTable,
        service: ServiceKind,
        host: []const u8,
        peer_spki_sha256: [32]u8,
        now_unix_s: u64,
    ) PinError!PinValidationResult {
        const chain = [_][32]u8{peer_spki_sha256};
        return self.validatePeerChain(service, host, &chain, now_unix_s);
    }

    /// Validates a presented TLS certificate chain (leaf + intermediates)
    /// against the pinned `(service, host)` entry at `now_unix_s`.
    ///
    /// Fail-closed rules:
    /// - `now_unix_s == 0` -> `error.ClockUnset` (never skips expiry enforcement)
    /// - Missing pin for `service` + `host` -> `error.HostNotPinned`
    /// - `now_unix_s < not_before_unix_s` -> `error.PinNotYetValid`
    /// - `now_unix_s >= expires_at_unix_s` -> `error.PinExpired`
    /// - No chain SPKI matches primary or backup -> `error.PinMismatch`
    pub fn validatePeerChain(
        self: *TlsPinTable,
        service: ServiceKind,
        host: []const u8,
        chain_spki_sha256: []const [32]u8,
        now_unix_s: u64,
    ) PinError!PinValidationResult {
        if (now_unix_s == 0) {
            self.reject_count +|= 1;
            return error.ClockUnset;
        }
        var norm_buf: [max_host_len]u8 = @splat(0);
        const norm_host = normalizeHost(host, &norm_buf) catch {
            self.reject_count +|= 1;
            return error.InvalidHost;
        };

        const idx = self.findIndex(service, norm_host) orelse {
            self.reject_count +|= 1;
            return error.HostNotPinned;
        };
        const e = &self.entries[idx];

        // Enforce fail-closed for critical services regardless of memory state.
        const effective_policy: PinPolicy = if (service.requiresFailClosed()) .fail_closed else e.policy;

        if (now_unix_s < e.not_before_unix_s) {
            self.reject_count +|= 1;
            return error.PinNotYetValid;
        }
        if (now_unix_s >= e.expires_at_unix_s) {
            self.reject_count +|= 1;
            return error.PinExpired;
        }

        const expiring_soon = (e.expires_at_unix_s - now_unix_s) <= default_expiry_warn_window_s;

        for (chain_spki_sha256) |spki| {
            if (std.crypto.timing_safe.eql([32]u8, spki, e.primary_spki_sha256)) {
                return .{
                    .matched = .matched_primary,
                    .service = service,
                    .pin_epoch = e.pin_epoch,
                    .expires_at_unix_s = e.expires_at_unix_s,
                    .rotation_recommended = expiring_soon,
                };
            }
        }

        if (e.has_backup) {
            for (chain_spki_sha256) |spki| {
                if (std.crypto.timing_safe.eql([32]u8, spki, e.backup_spki_sha256)) {
                    self.backup_hit_count +|= 1;
                    return .{
                        .matched = .matched_backup,
                        .service = service,
                        .pin_epoch = e.pin_epoch,
                        .expires_at_unix_s = e.expires_at_unix_s,
                        .rotation_recommended = true,
                    };
                }
            }
        }

        if (effective_policy == .report_only) {
            self.report_only_violations +|= 1;
        }
        self.reject_count +|= 1;
        return error.PinMismatch;
    }

    /// Serializes all occupied pin entries with IEEE CRC-32 for NVM persistence.
    pub fn serialize(self: *const TlsPinTable, out: []u8) PinError![]const u8 {
        const n = self.count();
        const total = header_bytes + n * entry_wire_bytes + footer_bytes;
        if (out.len < total) return error.BufferTooSmall;

        @memcpy(out[0..4], &magic);
        std.mem.writeInt(u16, out[4..6], format_version, .little);
        std.mem.writeInt(u16, out[6..8], @intCast(n), .little);

        var pos: usize = header_bytes;
        for (self.entries) |e| {
            if (!e.occupied) continue;
            out[pos] = @backingInt(e.service);
            out[pos + 1] = @backingInt(e.policy);
            out[pos + 2] = e.host_len;
            out[pos + 3] = if (e.has_backup) 1 else 0;
            std.mem.writeInt(u32, out[pos + 4 ..][0..4], e.pin_epoch, .little);
            std.mem.writeInt(u64, out[pos + 8 ..][0..8], e.not_before_unix_s, .little);
            std.mem.writeInt(u64, out[pos + 16 ..][0..8], e.expires_at_unix_s, .little);
            var p = pos + 24;
            @memcpy(out[p..][0..max_host_len], &e.host);
            p += max_host_len;
            @memcpy(out[p..][0..32], &e.primary_spki_sha256);
            p += 32;
            @memcpy(out[p..][0..32], &e.backup_spki_sha256);
            pos += entry_wire_bytes;
        }

        const crc = std.hash.Crc32.hash(out[0..pos]);
        std.mem.writeInt(u32, out[pos..][0..4], crc, .little);
        return out[0 .. pos + footer_bytes];
    }

    /// Deserializes a CRC-32 protected pin table, re-validating every entry's
    /// fail-closed policy and pin invariants.
    pub fn deserialize(data: []const u8) PinError!TlsPinTable {
        if (data.len < header_bytes + footer_bytes) return error.CorruptData;
        if (!std.mem.eql(u8, data[0..4], &magic)) return error.CorruptData;
        if (std.mem.readInt(u16, data[4..6], .little) != format_version) return error.CorruptData;

        const n = std.mem.readInt(u16, data[6..8], .little);
        if (n > max_pin_entries) return error.CorruptData;
        const expected_len = header_bytes + @as(usize, n) * entry_wire_bytes + footer_bytes;
        if (data.len != expected_len) return error.CorruptData;

        const payload_end = expected_len - footer_bytes;
        const expected_crc = std.mem.readInt(u32, data[payload_end..][0..4], .little);
        if (expected_crc != std.hash.Crc32.hash(data[0..payload_end])) return error.CorruptData;

        var table = TlsPinTable.init();
        var pos: usize = header_bytes;
        for (0..n) |_| {
            const service: ServiceKind = switch (data[pos]) {
                0 => .opds,
                1 => .kosync,
                2 => .ota,
                3 => .custom,
                else => return error.CorruptData,
            };
            const policy: PinPolicy = switch (data[pos + 1]) {
                0 => .fail_closed,
                1 => .report_only,
                else => return error.CorruptData,
            };
            const host_len = data[pos + 2];
            if (data[pos + 3] > 1) return error.CorruptData;
            const has_backup = data[pos + 3] == 1;
            const pin_epoch = std.mem.readInt(u32, data[pos + 4 ..][0..4], .little);
            const not_before = std.mem.readInt(u64, data[pos + 8 ..][0..8], .little);
            const expires_at = std.mem.readInt(u64, data[pos + 16 ..][0..8], .little);
            if (host_len == 0 or host_len > max_host_len) return error.CorruptData;
            const p = pos + 24;
            const host = data[p..][0..host_len];
            var primary: [32]u8 = undefined;
            @memcpy(&primary, data[p + max_host_len ..][0..32]);
            var backup_val: [32]u8 = undefined;
            @memcpy(&backup_val, data[p + max_host_len + 32 ..][0..32]);
            const backup: ?[32]u8 = if (has_backup) backup_val else null;

            var norm_buf: [max_host_len]u8 = @splat(0);
            const norm_host = normalizeHost(host, &norm_buf) catch return error.CorruptData;
            if (table.findIndex(service, norm_host) != null) return error.CorruptData;
            table.upsert(service, host, primary, backup, not_before, expires_at, pin_epoch, policy) catch {
                return error.CorruptData;
            };
            pos += entry_wire_bytes;
        }
        return table;
    }

    fn findIndex(self: *const TlsPinTable, service: ServiceKind, norm_host: []const u8) ?usize {
        for (self.entries, 0..) |e, idx| {
            if (e.occupied and e.service == service and std.mem.eql(u8, e.hostSlice(), norm_host)) {
                return idx;
            }
        }
        return null;
    }

    fn findFreeSlot(self: *const TlsPinTable) ?usize {
        for (self.entries, 0..) |e, idx| {
            if (!e.occupied) return idx;
        }
        return null;
    }
};

fn normalizeHost(host: []const u8, out: *[max_host_len]u8) PinError![]const u8 {
    if (host.len == 0 or host.len > max_host_len) return error.InvalidHost;
    for (host, 0..) |c, i| {
        const lower = std.ascii.toLower(c);
        const valid = (lower >= 'a' and lower <= 'z') or
            (lower >= '0' and lower <= '9') or
            lower == '.' or lower == '-';
        if (!valid) return error.InvalidHost;
        out[i] = lower;
    }
    if (out[0] == '.' or out[0] == '-' or out[host.len - 1] == '.' or out[host.len - 1] == '-') {
        return error.InvalidHost;
    }
    for (out[0..host.len], 0..) |c, i| {
        if (i > 0 and c == '.' and (out[i - 1] == '.' or out[i - 1] == '-')) return error.InvalidHost;
        if (i > 0 and c == '-' and out[i - 1] == '.') return error.InvalidHost;
    }
    return out[0..host.len];
}

fn isAllZero(bytes: []const u8) bool {
    var acc: u8 = 0;
    for (bytes) |b| acc |= b;
    return acc == 0;
}

test "TlsPinTable rejects malformed DNS labels and duplicate or invalid-flag serialized pin entries" {
    var t = TlsPinTable.init();
    const p1: [32]u8 = @splat(0x11);
    const p2: [32]u8 = @splat(0x22);
    try std.testing.expectError(error.InvalidHost, t.upsert(.ota, "a..b.example.com", p1, null, 1, 100, 1, .fail_closed));
    try std.testing.expectError(error.InvalidHost, t.upsert(.ota, "a.-b.example.com", p1, null, 1, 100, 1, .fail_closed));
    try t.upsert(.ota, "ota.example.com", p1, null, 1, 100, 1, .fail_closed);
    try t.upsert(.ota, "cdn.example.com", p2, null, 1, 100, 1, .fail_closed);
    var wire: [TlsPinTable.max_serialized_bytes]u8 = undefined;
    const raw = try t.serialize(&wire);
    const end = raw.len - 4;
    var dup: [TlsPinTable.max_serialized_bytes]u8 = undefined;
    @memcpy(dup[0..raw.len], raw);
    const e1 = 8 + TlsPinTable.entry_wire_bytes;
    @memcpy(dup[e1 + 24 ..][0..15], "ota.example.com");
    std.mem.writeInt(u32, dup[end..][0..4], std.hash.Crc32.hash(dup[0..end]), .little);
    try std.testing.expectError(error.CorruptData, TlsPinTable.deserialize(dup[0..raw.len]));
    var bad_flag: [TlsPinTable.max_serialized_bytes]u8 = undefined;
    @memcpy(bad_flag[0..raw.len], raw);
    bad_flag[8 + 3] = 2;
    std.mem.writeInt(u32, bad_flag[end..][0..4], std.hash.Crc32.hash(bad_flag[0..end]), .little);
    try std.testing.expectError(error.CorruptData, TlsPinTable.deserialize(bad_flag[0..raw.len]));
}
