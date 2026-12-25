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
