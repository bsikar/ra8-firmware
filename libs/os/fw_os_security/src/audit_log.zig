//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap SHA-256 hash-chained security event log (`RA8FW-1977`).
//!
//! Records boot verification, `.fwapp` rejections, anti-rollback trips, OTA
//! commits/rollbacks, key revocations, tamper attempts, and factory resets in
//! a fixed-capacity ring with continuous SHA-256 chaining and full `verifyChain`.

const std = @import("std");
const Sha256 = std.crypto.hash.sha2.Sha256;

/// Default retained security event capacity in the fixed ring buffer.
pub const default_audit_capacity: usize = 64;

pub const AuditEventKind = enum(u16) {
    boot_verified = 0x0001,
    boot_fallback = 0x0002,
    boot_failed = 0x0003,
    fwapp_verified = 0x0010,
    fwapp_rejected = 0x0011,
    anti_rollback_trip = 0x0020,
    ota_staged = 0x0030,
    ota_committed = 0x0031,
    ota_rolled_back = 0x0032,
    key_imported = 0x0040,
    key_revoked = 0x0041,
    key_access_denied = 0x0042,
    secret_tamper_detected = 0x0050,
    factory_reset = 0x0060,
};

pub const AuditSeverity = enum(u8) {
    info = 0,
    warning = 1,
    critical = 2,
};

/// Single tamper-evident entry inside `SecurityAuditLog`.
pub const AuditEntry = struct {
    seq: u32 = 0,
    timestamp_ms: u64 = 0,
    kind: AuditEventKind = .boot_verified,
    severity: AuditSeverity = .info,
    subject_id: u32 = 0,
    detail_code: u32 = 0,
    prev_hash: [32]u8 = @splat(0),
    entry_hash: [32]u8 = @splat(0),
};

/// Result of verifying the SHA-256 hash chain across all retained entries.
pub const ChainVerification = struct {
    valid: bool,
    entries_checked: usize,
    first_bad_seq: ?u32 = null,
};

/// Computes the canonical SHA-256 hash of `entry`:
///   SHA256("RA8-AUDIT-V1\x00" || prev_hash || seq || timestamp_ms || kind || severity || subject_id || detail_code)
pub fn computeEntryHash(entry: *const AuditEntry) [32]u8 {
    var h = Sha256.init(.{});
    h.update("RA8-AUDIT-V1\x00");
    h.update(&entry.prev_hash);

    var fields: [24]u8 = undefined;
    std.mem.writeInt(u32, fields[0..4], entry.seq, .little);
    std.mem.writeInt(u64, fields[4..12], entry.timestamp_ms, .little);
    std.mem.writeInt(u16, fields[12..14], @backingInt(entry.kind), .little);
    fields[14] = @backingInt(entry.severity);
    fields[15] = 0;
    std.mem.writeInt(u32, fields[16..20], entry.subject_id, .little);
    std.mem.writeInt(u32, fields[20..24], entry.detail_code, .little);
    h.update(&fields);

    var out: [32]u8 = undefined;
    h.final(&out);
    return out;
}

/// Zero-heap fixed-capacity SHA-256 hash-chained security audit ring.
pub fn AuditLog(comptime capacity_entries: usize) type {
    comptime {
        std.debug.assert(capacity_entries >= 4);
    }
    return struct {
        const Self = @This();
        pub const capacity = capacity_entries;
        const genesis_hash: [32]u8 = @splat(0);

        ring: [capacity_entries]AuditEntry = @splat(.{}),
        head: usize = 0, // Index of oldest retained entry
        count: usize = 0,
        next_seq: u32 = 1,
        dropped_entries: u64 = 0,
        last_hash: [32]u8 = genesis_hash,

        pub fn init() Self {
            return .{};
        }

        pub fn len(self: *const Self) usize {
            return self.count;
        }

        pub fn totalLogged(self: *const Self) u64 {
            return self.dropped_entries + self.count;
        }

        /// Appends a new security event linked to `last_hash` via SHA-256.
        /// Overwrites the oldest slot on ring wraparound while preserving chain
        /// continuity across all retained entries.
        pub fn append(
            self: *Self,
            timestamp_ms: u64,
            kind: AuditEventKind,
            severity: AuditSeverity,
            subject_id: u32,
            detail_code: u32,
        ) *const AuditEntry {
            var entry: AuditEntry = .{
                .seq = self.next_seq,
                .timestamp_ms = timestamp_ms,
                .kind = kind,
                .severity = severity,
                .subject_id = subject_id,
                .detail_code = detail_code,
                .prev_hash = self.last_hash,
            };
            entry.entry_hash = computeEntryHash(&entry);

            const write_idx = if (self.count < capacity_entries) blk: {
                const idx = (self.head + self.count) % capacity_entries;
                self.count += 1;
                break :blk idx;
            } else blk: {
                const idx = self.head;
                self.head = (self.head + 1) % capacity_entries;
                self.dropped_entries +|= 1;
                break :blk idx;
            };

            self.ring[write_idx] = entry;
            self.last_hash = entry.entry_hash;
            self.next_seq +%= 1;
            return &self.ring[write_idx];
        }

        /// Returns the `i`-th retained entry (`0` = oldest, `len() - 1` = newest).
        pub fn get(self: *const Self, i: usize) ?*const AuditEntry {
            if (i >= self.count) return null;
            return &self.ring[(self.head + i) % capacity_entries];
        }

        /// Copies up to `out.len` most recent entries (newest first) for UI display.
        pub fn copyRecent(self: *const Self, out: []AuditEntry) usize {
            const n = @min(out.len, self.count);
            for (0..n) |i| {
                const idx = (self.head + self.count - 1 - i) % capacity_entries;
                out[i] = self.ring[idx];
            }
            return n;
        }

        /// Walks every retained entry oldest-to-newest verifying:
        /// 1. Monotonic contiguous sequence numbers (`seq[i] == seq[i-1] + 1`)
        /// 2. Genesis zero `prev_hash` when no entries have wrapped
        /// 3. Exact `prev_hash == prior.entry_hash` links across all entries
        /// 4. Exact SHA-256 `entry_hash` recomputation per entry
        /// 5. Exact tail anchor equality with `self.last_hash`
        pub fn verifyChain(self: *const Self) ChainVerification {
            if (self.count == 0) {
                const ok = std.crypto.timing_safe.eql([32]u8, self.last_hash, genesis_hash);
                return .{ .valid = ok, .entries_checked = 0, .first_bad_seq = if (ok) null else 0 };
            }

            var expected_prev: [32]u8 = genesis_hash;
            var expected_seq: u32 = self.next_seq -% @as(u32, @intCast(self.count));

            for (0..self.count) |i| {
                const e = &self.ring[(self.head + i) % capacity_entries];
                if (i == 0) {
                    if (e.seq != expected_seq) {
                        return .{ .valid = false, .entries_checked = i + 1, .first_bad_seq = e.seq };
                    }
                    if (self.dropped_entries == 0 and !std.crypto.timing_safe.eql([32]u8, e.prev_hash, genesis_hash)) {
                        return .{ .valid = false, .entries_checked = i + 1, .first_bad_seq = e.seq };
                    }
                } else {
                    if (e.seq != expected_seq) {
                        return .{ .valid = false, .entries_checked = i + 1, .first_bad_seq = e.seq };
                    }
                    if (!std.crypto.timing_safe.eql([32]u8, e.prev_hash, expected_prev)) {
                        return .{ .valid = false, .entries_checked = i + 1, .first_bad_seq = e.seq };
                    }
                }

                const recomputed = computeEntryHash(e);
                if (!std.crypto.timing_safe.eql([32]u8, recomputed, e.entry_hash)) {
                    return .{ .valid = false, .entries_checked = i + 1, .first_bad_seq = e.seq };
                }

                expected_prev = e.entry_hash;
                expected_seq = e.seq +% 1;
            }

            if (!std.crypto.timing_safe.eql([32]u8, expected_prev, self.last_hash)) {
                const tail = self.get(self.count - 1).?;
                return .{ .valid = false, .entries_checked = self.count, .first_bad_seq = tail.seq };
            }

            return .{ .valid = true, .entries_checked = self.count, .first_bad_seq = null };
        }
    };
}

/// Default 64-entry SHA-256 hash-chained security audit log.
pub const SecurityAuditLog = AuditLog(default_audit_capacity);

test "AuditLog verifyChain stays valid across u32 sequence wraparound" {
    var log = AuditLog(4).init();
    log.next_seq = std.math.maxInt(u32) - 1;
    _ = log.append(10, .boot_verified, .info, 1, 0);
    _ = log.append(20, .fwapp_verified, .info, 2, 0);
    _ = log.append(30, .ota_staged, .warning, 3, 0);
    _ = log.append(40, .ota_committed, .info, 4, 0);
    const v = log.verifyChain();
    try std.testing.expect(v.valid);
    try std.testing.expectEqual(@as(usize, 4), v.entries_checked);
    try std.testing.expectEqual(@as(?u32, null), v.first_bad_seq);
}

const sec = @import("root.zig");

test "audit_log records security lifecycle events and passes verifyChain" {
    var log = sec.SecurityAuditLog.init();
    try std.testing.expect(log.verifyChain().valid);
    try std.testing.expectEqual(@as(usize, 0), log.len());

    _ = log.append(100, .boot_verified, .info, 0, 1);
    _ = log.append(250, .fwapp_rejected, .warning, 0x42, 0x03);
    _ = log.append(400, .anti_rollback_trip, .critical, 0x01, 0x09);
    _ = log.append(550, .ota_committed, .info, 0x02, 0x00);
    _ = log.append(700, .ota_rolled_back, .warning, 0x02, 0x04);
    _ = log.append(850, .key_revoked, .warning, 0x11, 0x01);
    _ = log.append(950, .secret_tamper_detected, .critical, 0x05, 0x01);
    _ = log.append(1100, .factory_reset, .critical, 0x00, 0x00);

    try std.testing.expectEqual(@as(usize, 8), log.len());
    try std.testing.expectEqual(@as(u64, 8), log.totalLogged());

    const res = log.verifyChain();
    try std.testing.expect(res.valid);
    try std.testing.expectEqual(@as(usize, 8), res.entries_checked);
    try std.testing.expectEqual(@as(?u32, null), res.first_bad_seq);

    // copyRecent returns entries newest-first.
    var recent: [3]sec.AuditEntry = undefined;
    const n = log.copyRecent(&recent);
    try std.testing.expectEqual(@as(usize, 3), n);
    try std.testing.expectEqual(@as(u32, 8), recent[0].seq);
    try std.testing.expectEqual(sec.AuditEventKind.factory_reset, recent[0].kind);
    try std.testing.expectEqual(@as(u32, 7), recent[1].seq);
    try std.testing.expectEqual(@as(u32, 6), recent[2].seq);
}

test "audit_log preserves SHA-256 chain continuity across ring wraparound" {
    var log = sec.SecurityAuditLog.init();
    const total: usize = 100;
    for (0..total) |i| {
        const kind: sec.AuditEventKind = switch (i % 4) {
            0 => .boot_verified,
            1 => .fwapp_verified,
            2 => .ota_staged,
            else => .key_imported,
        };
        _ = log.append(@as(u64, i) * 10, kind, .info, @intCast(i), @intCast(i * 3));
    }

    try std.testing.expectEqual(@as(usize, 64), log.len());
    try std.testing.expectEqual(@as(u64, 36), log.dropped_entries);
    try std.testing.expectEqual(@as(u64, 100), log.totalLogged());

    // Oldest retained entry is seq 37, newest is seq 100.
    try std.testing.expectEqual(@as(u32, 37), log.get(0).?.seq);
    try std.testing.expectEqual(@as(u32, 100), log.get(63).?.seq);

    const res = log.verifyChain();
    try std.testing.expect(res.valid);
    try std.testing.expectEqual(@as(usize, 64), res.entries_checked);
    try std.testing.expectEqual(@as(?u32, null), res.first_bad_seq);
}

test "audit_log detects tampering in payload, link hash, sequence, and tail anchor" {
    var base = sec.AuditLog(8).init();
    for (0..12) |i| {
        _ = base.append(@as(u64, i + 1) * 50, .fwapp_rejected, .warning, @intCast(i), 0x10);
    }
    // Retained sequences: 5..12.
    try std.testing.expect(base.verifyChain().valid);

    // 1. Tamper payload field in middle entry (seq 8 -> retained index 3).
    {
        var log = base;
        const idx = (log.head + 3) % 8;
        log.ring[idx].detail_code ^= 0x01;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 8), v.first_bad_seq);
    }

    // 2. Tamper prev_hash in entry seq 9 (retained index 4).
    {
        var log = base;
        const idx = (log.head + 4) % 8;
        log.ring[idx].prev_hash[0] ^= 0xFF;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 9), v.first_bad_seq);
    }

    // 3. Re-hash a tampered middle entry (seq 7) without updating successor (seq 8):
    // chain break is caught at seq 8.
    {
        var log = base;
        const idx = (log.head + 2) % 8;
        log.ring[idx].severity = .info;
        log.ring[idx].entry_hash = sec.audit_log.computeEntryHash(&log.ring[idx]);
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 8), v.first_bad_seq);
    }

    // 4. Tamper tail anchor `last_hash`.
    {
        var log = base;
        log.last_hash[31] ^= 0x01;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 12), v.first_bad_seq);
    }

    // 5. Tamper oldest retained entry's sequence number (seq 5 -> 4).
    {
        var log = base;
        log.ring[log.head].seq = 4;
        const v = log.verifyChain();
        try std.testing.expect(!v.valid);
        try std.testing.expectEqual(@as(?u32, 4), v.first_bad_seq);
    }
}

test "audit_log detects empty-log tail hash corruption and genesis prev_hash tamper" {
    var empty = sec.SecurityAuditLog.init();
    empty.last_hash[0] = 0xAA;
    const ev = empty.verifyChain();
    try std.testing.expect(!ev.valid);
    try std.testing.expectEqual(@as(usize, 0), ev.entries_checked);
    try std.testing.expectEqual(@as(?u32, 0), ev.first_bad_seq);

    var one = sec.SecurityAuditLog.init();
    _ = one.append(10, .boot_verified, .info, 0, 0);
    one.ring[0].prev_hash[3] ^= 0x01;
    one.ring[0].entry_hash = sec.audit_log.computeEntryHash(&one.ring[0]);
    one.last_hash = one.ring[0].entry_hash;
    const ov = one.verifyChain();
    try std.testing.expect(!ov.valid);
    try std.testing.expectEqual(@as(?u32, 1), ov.first_bad_seq);
}
