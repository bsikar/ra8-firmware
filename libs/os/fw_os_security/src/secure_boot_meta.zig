//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dual-copy (A/B) CRC-32 + Ed25519-signed boot manifest aligned with
//! `fw_os.OtaBootMeta` and `fw_os.CrashRecovery` (`RA8FW-1977`).
//!
//! Security & durability invariants:
//! - Every update writes to the older copy with an incremented monotonic
//!   `sequence`, preserving the surviving valid copy across power loss.
//! - Both copies are independently checked for magic, version, inner
//!   `OtaBootMeta` CRC-32, outer manifest CRC-32, anti-rollback epoch floor,
//!   key revocation, and domain-separated Ed25519 signature (`boot_manifest`).
//! - Trial-boot audit mirrors `fw_os.OtaManager.onBoot` + `CrashRecovery`:
//!   automatically rolls back on safe-mode crash or exceeded trial boot limit.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const fwapp_verify = @import("fwapp_verify.zig");

/// Magic matching `fw_os.OTA_META_MAGIC` (`"FOTA"` LE).
pub const ota_meta_magic: u32 = 0x4154_4F46;
pub const ota_meta_version: u16 = 1;

/// Magic for the outer signed boot manifest (`"RA8M"` LE).
pub const manifest_magic: u32 = 0x4D38_4152;
pub const manifest_version: u16 = 1;

pub const BootMetaError = error{
    InvalidManifest,
    CrcMismatch,
    SignatureInvalid,
    RollbackRejected,
    NoValidBootManifest,
};

pub const BootCopy = enum(u8) {
    copy_a = 0,
    copy_b = 1,

    pub fn other(self: BootCopy) BootCopy {
        return if (self == .copy_a) .copy_b else .copy_a;
    }
};

/// Structural mirror of `fw_os.OtaSlot`.
pub const OtaSlot = enum(u8) {
    slot_a = 0,
    slot_b = 1,

    pub fn other(self: OtaSlot) OtaSlot {
        return if (self == .slot_a) .slot_b else .slot_a;
    }
};

/// Structural mirror of `fw_os.SemVer`.
pub const SemVer = extern struct {
    major: u16 = 0,
    minor: u16 = 0,
    patch: u16 = 0,
    _pad: u16 = 0,

    pub fn compare(a: SemVer, b: SemVer) std.math.Order {
        if (a.major != b.major) return std.math.order(a.major, b.major);
        if (a.minor != b.minor) return std.math.order(a.minor, b.minor);
        return std.math.order(a.patch, b.patch);
    }

    pub fn toPackedU32(self: SemVer) u32 {
        return (@as(u32, self.major) << 16) | (@as(u32, self.minor) << 8) | @as(u32, @truncate(self.patch));
    }
};

/// Exact binary layout mirror of `fw_os.OtaBootMeta` (`52` bytes).
pub const OtaBootMeta = extern struct {
    magic: u32 = ota_meta_magic,
    meta_version: u16 = ota_meta_version,
    active_slot: u8 = 0,
    pending_slot: u8 = 0,
    trial_boot_pending: u8 = 0,
    trial_boot_attempts: u8 = 0,
    max_trial_boots: u8 = 2,
    _pad0: u8 = 0,
    security_epoch: u32 = 1,
    slot_a_ver: SemVer = .{ .major = 1, .minor = 0, .patch = 0 },
    slot_b_ver: SemVer = .{},
    min_version: SemVer = .{ .major = 1, .minor = 0, .patch = 0 },
    rollbacks_performed: u32 = 0,
    updates_confirmed: u32 = 0,
    crc32: u32 = 0,

    pub fn computeCrc(self: *const OtaBootMeta) u32 {
        const bytes = std.mem.asBytes(self);
        return std.hash.Crc32.hash(bytes[0 .. bytes.len - 4]);
    }

    pub fn seal(self: *OtaBootMeta) void {
        self.magic = ota_meta_magic;
        self.meta_version = ota_meta_version;
        self.crc32 = self.computeCrc();
    }

    pub fn isValid(self: *const OtaBootMeta) bool {
        if (self.magic != ota_meta_magic or self.meta_version != ota_meta_version) return false;
        if (self.active_slot > 1 or self.pending_slot > 1) return false;
        return self.crc32 == self.computeCrc();
    }

    pub fn activeSlotEnum(self: *const OtaBootMeta) OtaSlot {
        return if (self.active_slot == 0) .slot_a else .slot_b;
    }

    pub fn activeVersion(self: *const OtaBootMeta) SemVer {
        return if (self.active_slot == 0) self.slot_a_ver else self.slot_b_ver;
    }
};

/// Signed boot manifest combining `OtaBootMeta`, dual-core image hashes,
/// `CrashRecovery` state, CRC-32, and a domain-separated Ed25519 signature.
pub const SignedBootManifest = struct {
    const ota_start: usize = 16;
    const ota_end: usize = ota_start + @sizeOf(OtaBootMeta); // 68
    const cpu0_end: usize = ota_end + 32; // 100
    const cpu1_end: usize = cpu0_end + 32; // 132
    const crc_offset: usize = cpu1_end + 4; // 136
    const sig_offset: usize = crc_offset + 4; // 140
    /// Fixed canonical encoded wire size in bytes (`204` bytes).
    pub const encoded_bytes: usize = sig_offset + 64;

    sequence: u32 = 1,
    key_id: u32 = 1,
    ota: OtaBootMeta = .{},
    cpu0_sha256: [32]u8 = @splat(0),
    cpu1_sha256: [32]u8 = @splat(0),
    crash_boot_attempts: u16 = 0,
    safe_mode_latched: u8 = 0,
    manifest_crc32: u32 = 0,
    signature: [64]u8 = @splat(0),

    /// Encodes the unsigned body `[0..crc_offset]` in canonical little-endian order.
    fn encodeBody(self: *const SignedBootManifest, out: *[crc_offset]u8) void {
        std.mem.writeInt(u32, out[0..4], manifest_magic, .little);
        std.mem.writeInt(u16, out[4..6], manifest_version, .little);
        std.mem.writeInt(u16, out[6..8], 0, .little);
        std.mem.writeInt(u32, out[8..12], self.sequence, .little);
        std.mem.writeInt(u32, out[12..16], self.key_id, .little);
        @memcpy(out[ota_start..ota_end], std.mem.asBytes(&self.ota));
        @memcpy(out[ota_end..cpu0_end], &self.cpu0_sha256);
        @memcpy(out[cpu0_end..cpu1_end], &self.cpu1_sha256);
        std.mem.writeInt(u16, out[cpu1_end .. cpu1_end + 2], self.crash_boot_attempts, .little);
        out[cpu1_end + 2] = self.safe_mode_latched;
        out[cpu1_end + 3] = 0;
    }

    /// Seals inner `OtaBootMeta` CRC-32, outer `manifest_crc32`, and signs with
    /// Ed25519 under `SigningDomain.boot_manifest`.
    pub fn sealAndSign(self: *SignedBootManifest, key_id: u32, kp: Ed25519.KeyPair) BootMetaError!void {
        self.key_id = key_id;
        self.ota.seal();

        var body: [crc_offset]u8 = undefined;
        self.encodeBody(&body);
        self.manifest_crc32 = std.hash.Crc32.hash(&body);

        const body_digest = fwapp_verify.sha256Bytes(&body);
        self.signature = fwapp_verify.signArtifact(
            .boot_manifest,
            self.sequence,
            self.ota.security_epoch,
            &body,
            body_digest,
            kp,
        ) catch return error.SignatureInvalid;
    }

    /// Encodes the complete signed 208-byte manifest.
    pub fn encode(self: *const SignedBootManifest, out: *[encoded_bytes]u8) void {
        self.encodeBody(out[0..crc_offset]);
        std.mem.writeInt(u32, out[crc_offset..sig_offset], self.manifest_crc32, .little);
        @memcpy(out[sig_offset..encoded_bytes], &self.signature);
    }

    /// Decodes a raw 208-byte manifest and validates framing + both CRC-32s.
    pub fn decode(raw: *const [encoded_bytes]u8) BootMetaError!SignedBootManifest {
        if (std.mem.readInt(u32, raw[0..4], .little) != manifest_magic) return error.InvalidManifest;
        if (std.mem.readInt(u16, raw[4..6], .little) != manifest_version) return error.InvalidManifest;

        const stored_crc = std.mem.readInt(u32, raw[crc_offset..sig_offset], .little);
        const actual_crc = std.hash.Crc32.hash(raw[0..crc_offset]);
        if (stored_crc != actual_crc) return error.CrcMismatch;

        var m: SignedBootManifest = .{
            .sequence = std.mem.readInt(u32, raw[8..12], .little),
            .key_id = std.mem.readInt(u32, raw[12..16], .little),
            .crash_boot_attempts = std.mem.readInt(u16, raw[cpu1_end .. cpu1_end + 2], .little),
            .safe_mode_latched = raw[cpu1_end + 2],
            .manifest_crc32 = stored_crc,
        };
        @memcpy(std.mem.asBytes(&m.ota), raw[ota_start..ota_end]);
        @memcpy(&m.cpu0_sha256, raw[ota_end..cpu0_end]);
        @memcpy(&m.cpu1_sha256, raw[cpu0_end..cpu1_end]);
        @memcpy(&m.signature, raw[sig_offset..encoded_bytes]);

        if (!m.ota.isValid()) return error.CrcMismatch;
        return m;
    }

    /// Verifies both CRC-32s, revocation/key-ring policy, anti-rollback epoch,
    /// and the domain-separated Ed25519 signature.
    pub fn verify(
        self: *const SignedBootManifest,
        verifier: *const fwapp_verify.ArtifactVerifier,
        min_epoch: u32,
    ) BootMetaError!void {
        if (!self.ota.isValid()) return error.CrcMismatch;
        if (self.ota.security_epoch < min_epoch) return error.RollbackRejected;

        var body: [crc_offset]u8 = undefined;
        self.encodeBody(&body);
        if (std.hash.Crc32.hash(&body) != self.manifest_crc32) return error.CrcMismatch;

        const body_digest = fwapp_verify.sha256Bytes(&body);
        _ = verifier.verifyDigest(
            .boot_manifest,
            self.key_id,
            self.sequence,
            self.ota.security_epoch,
            &body,
            body_digest,
            self.signature,
        ) catch |err| switch (err) {
            error.RollbackVersion => return error.RollbackRejected,
            else => return error.SignatureInvalid,
        };
    }

    /// Copies the inner `OtaBootMeta` into any structurally matching `fw_os.OtaBootMeta`.
    pub fn exportOtaBootMeta(self: *const SignedBootManifest, comptime TargetMeta: type) TargetMeta {
        comptime {
            if (@sizeOf(TargetMeta) != @sizeOf(OtaBootMeta)) {
                @compileError("TargetMeta size mismatch with OtaBootMeta");
            }
        }
        var out: TargetMeta = undefined;
        @memcpy(std.mem.asBytes(&out), std.mem.asBytes(&self.ota));
        return out;
    }
};

/// Result of loading and authenticating dual A/B boot manifest copies.
pub const LoadResult = struct {
    manifest: SignedBootManifest,
    selected_copy: BootCopy,
    fallback_used: bool,
    copy_a_valid: bool,
    copy_b_valid: bool,
};

/// Outcome of startup trial-boot & crash-recovery audit.
pub const TrialAuditResult = struct {
    active_slot: OtaSlot,
    rolled_back: bool,
    trial_active: bool,
    safe_mode_requested: bool,
};

/// Power-loss-safe dual-copy (A/B) signed boot manifest store.
pub const DualBootMetaStore = struct {
    copy_a: [SignedBootManifest.encoded_bytes]u8 = @splat(0xFF),
    copy_b: [SignedBootManifest.encoded_bytes]u8 = @splat(0xFF),
    last_written_copy: BootCopy = .copy_b,
    last_sequence: u32 = 0,

    pub fn init() DualBootMetaStore {
        return .{};
    }

    /// Signs `manifest` with the next monotonic sequence and writes to the
    /// alternate A/B copy, keeping the previous valid copy intact on power loss.
    pub fn commitSigned(
        self: *DualBootMetaStore,
        manifest: *SignedBootManifest,
        key_id: u32,
        kp: Ed25519.KeyPair,
    ) BootMetaError!BootCopy {
        const next_seq = std.math.add(u32, self.last_sequence, 1) catch return error.InvalidManifest;
        manifest.sequence = next_seq;
        try manifest.sealAndSign(key_id, kp);

        const target = self.last_written_copy.other();
        switch (target) {
            .copy_a => manifest.encode(&self.copy_a),
            .copy_b => manifest.encode(&self.copy_b),
        }
        self.last_sequence = next_seq;
        self.last_written_copy = target;
        return target;
    }

    /// Independently decodes and cryptographically verifies both A/B copies,
    /// returning the highest-sequence valid manifest with automatic fallback.
    pub fn loadVerified(
        self: *const DualBootMetaStore,
        verifier: *const fwapp_verify.ArtifactVerifier,
        min_epoch: u32,
    ) BootMetaError!LoadResult {
        const res_a = verifyRawCopy(&self.copy_a, verifier, min_epoch);
        const res_b = verifyRawCopy(&self.copy_b, verifier, min_epoch);

        if (res_a) |ma| {
            if (res_b) |mb| {
                if (mb.sequence >= ma.sequence) {
                    return .{
                        .manifest = mb,
                        .selected_copy = .copy_b,
                        .fallback_used = false,
                        .copy_a_valid = true,
                        .copy_b_valid = true,
                    };
                }
                return .{
                    .manifest = ma,
                    .selected_copy = .copy_a,
                    .fallback_used = false,
                    .copy_a_valid = true,
                    .copy_b_valid = true,
                };
            }
            return .{
                .manifest = ma,
                .selected_copy = .copy_a,
                .fallback_used = true,
                .copy_a_valid = true,
                .copy_b_valid = false,
            };
        }

        if (res_b) |mb| {
            return .{
                .manifest = mb,
                .selected_copy = .copy_b,
                .fallback_used = true,
                .copy_a_valid = false,
                .copy_b_valid = true,
            };
        }

        return error.NoValidBootManifest;
    }
};

fn verifyRawCopy(
    raw: *const [SignedBootManifest.encoded_bytes]u8,
    verifier: *const fwapp_verify.ArtifactVerifier,
    min_epoch: u32,
) ?SignedBootManifest {
    const m = SignedBootManifest.decode(raw) catch return null;
    m.verify(verifier, min_epoch) catch return null;
    return m;
}

/// Evaluates startup trial-boot health against `CrashRecovery` signals and
/// performs automatic slot rollback when safe mode or `max_trial_boots` trips.
pub fn auditTrialBoot(
    manifest: *SignedBootManifest,
    crash_in_safe_mode: bool,
    crash_boot_attempts: u16,
) TrialAuditResult {
    manifest.crash_boot_attempts = crash_boot_attempts;
    manifest.safe_mode_latched = if (crash_in_safe_mode) 1 else 0;

    if (manifest.ota.trial_boot_pending == 0) {
        return .{
            .active_slot = manifest.ota.activeSlotEnum(),
            .rolled_back = false,
            .trial_active = false,
            .safe_mode_requested = crash_in_safe_mode,
        };
    }

    if (crash_in_safe_mode or manifest.ota.trial_boot_attempts >= manifest.ota.max_trial_boots) {
        const prev_slot = manifest.ota.activeSlotEnum().other();
        manifest.ota.active_slot = @backingInt(prev_slot);
        manifest.ota.pending_slot = @backingInt(prev_slot);
        manifest.ota.trial_boot_pending = 0;
        manifest.ota.trial_boot_attempts = 0;
        manifest.ota.rollbacks_performed +|= 1;
        manifest.ota.seal();
        return .{
            .active_slot = prev_slot,
            .rolled_back = true,
            .trial_active = false,
            .safe_mode_requested = crash_in_safe_mode,
        };
    }

    manifest.ota.trial_boot_attempts +|= 1;
    manifest.ota.seal();
    return .{
        .active_slot = manifest.ota.activeSlotEnum(),
        .rolled_back = false,
        .trial_active = true,
        .safe_mode_requested = false,
    };
}

/// Confirms a healthy trial boot and ratchets `min_version` forward.
pub fn confirmActiveSlot(manifest: *SignedBootManifest) void {
    manifest.ota.trial_boot_pending = 0;
    manifest.ota.trial_boot_attempts = 0;
    manifest.ota.pending_slot = manifest.ota.active_slot;
    const active_ver = manifest.ota.activeVersion();
    if (SemVer.compare(active_ver, manifest.ota.min_version) == .gt) {
        manifest.ota.min_version = active_ver;
    }
    manifest.ota.updates_confirmed +|= 1;
    manifest.ota.seal();
}

test "DualBootMetaStore commitSigned fails closed when last_sequence is exhausted at maxInt(u32)" {
    const seed: [32]u8 = @splat(0x77);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    var store = DualBootMetaStore.init();
    store.last_sequence = std.math.maxInt(u32);
    var m = SignedBootManifest{};
    try std.testing.expectError(error.InvalidManifest, store.commitSigned(&m, 1, kp));
    try std.testing.expectEqual(std.math.maxInt(u32), store.last_sequence);
}

const sec = @import("root.zig");
const bm = sec.secure_boot_meta;

fn makeKeyPair(seed_byte: u8) Ed25519.KeyPair {
    const seed: [32]u8 = @splat(seed_byte);
    return Ed25519.KeyPair.generateDeterministic(seed) catch unreachable;
}

test "DualBootMetaStore commits alternating signed A/B copies and falls back on torn write or forgery" {
    const kp = makeKeyPair(0x71);
    var ring = sec.KeyRing.init();
    try ring.addKey(1, kp.public_key.toBytes(), sec.DomainMask.boot_manifest, 1);
    var rev = sec.RevocationList.init();
    var verifier = sec.ArtifactVerifier.init(&ring, &rev, null);

    var store = bm.DualBootMetaStore.init();

    // Commit sequence 1 -> copy_a
    var m1: bm.SignedBootManifest = .{
        .ota = .{
            .active_slot = 0,
            .security_epoch = 2,
            .slot_a_ver = .{ .major = 1, .minor = 0, .patch = 0 },
        },
        .cpu0_sha256 = sec.fwapp_verify.sha256Bytes("CPU0_V1"),
        .cpu1_sha256 = sec.fwapp_verify.sha256Bytes("CPU1_V1"),
    };
    const c1 = try store.commitSigned(&m1, 1, kp);
    try std.testing.expectEqual(bm.BootCopy.copy_a, c1);

    // Commit sequence 2 -> copy_b
    var m2 = m1;
    m2.ota.active_slot = 1;
    m2.ota.security_epoch = 3;
    m2.ota.slot_b_ver = .{ .major = 1, .minor = 1, .patch = 0 };
    const c2 = try store.commitSigned(&m2, 1, kp);
    try std.testing.expectEqual(bm.BootCopy.copy_b, c2);

    // Both valid -> selects higher sequence (copy_b, seq=2)
    const loaded = try store.loadVerified(&verifier, 2);
    try std.testing.expectEqual(bm.BootCopy.copy_b, loaded.selected_copy);
    try std.testing.expect(!loaded.fallback_used);
    try std.testing.expectEqual(@as(u32, 2), loaded.manifest.sequence);
    try std.testing.expectEqual(@as(u8, 1), loaded.manifest.ota.active_slot);

    // Simulate power-loss torn write on newer copy_b -> cleanly falls back to signed copy_a!
    @memset(store.copy_b[80..150], 0xFF);
    const fb = try store.loadVerified(&verifier, 2);
    try std.testing.expectEqual(bm.BootCopy.copy_a, fb.selected_copy);
    try std.testing.expect(fb.fallback_used);
    try std.testing.expect(fb.copy_a_valid);
    try std.testing.expect(!fb.copy_b_valid);
    try std.testing.expectEqual(@as(u32, 1), fb.manifest.sequence);

    // Simulate attacker forging copy_b with valid CRC-32 but rogue Ed25519 key -> still rejected!
    const rogue_kp = makeKeyPair(0x99);
    var forged = m2;
    forged.sequence = 99;
    try forged.sealAndSign(1, rogue_kp);
    forged.encode(&store.copy_b);
    const after_forgery = try store.loadVerified(&verifier, 2);
    try std.testing.expectEqual(bm.BootCopy.copy_a, after_forgery.selected_copy);
    try std.testing.expect(after_forgery.fallback_used);

    // Raising min_epoch above copy_a's epoch (2 -> 3) rejects rollback cleanly!
    try std.testing.expectError(error.NoValidBootManifest, store.loadVerified(&verifier, 3));
}

test "auditTrialBoot and confirmActiveSlot align with fw_os OtaManager + CrashRecovery" {
    var m: bm.SignedBootManifest = .{
        .ota = .{
            .active_slot = 1, // Booting trial slot B
            .pending_slot = 1,
            .trial_boot_pending = 1,
            .trial_boot_attempts = 0,
            .max_trial_boots = 2,
            .slot_a_ver = .{ .major = 1, .minor = 0, .patch = 0 },
            .slot_b_ver = .{ .major = 1, .minor = 2, .patch = 0 },
            .min_version = .{ .major = 1, .minor = 0, .patch = 0 },
        },
    };
    m.ota.seal();

    // First normal trial boot increments attempt counter (0 -> 1)
    const r1 = bm.auditTrialBoot(&m, false, 1);
    try std.testing.expect(!r1.rolled_back);
    try std.testing.expect(r1.trial_active);
    try std.testing.expectEqual(bm.OtaSlot.slot_b, r1.active_slot);
    try std.testing.expectEqual(@as(u8, 1), m.ota.trial_boot_attempts);

    // Safe-mode crash during trial boot triggers immediate rollback to slot A!
    const r2 = bm.auditTrialBoot(&m, true, 3);
    try std.testing.expect(r2.rolled_back);
    try std.testing.expect(!r2.trial_active);
    try std.testing.expect(r2.safe_mode_requested);
    try std.testing.expectEqual(bm.OtaSlot.slot_a, r2.active_slot);
    try std.testing.expectEqual(@as(u32, 1), m.ota.rollbacks_performed);
    try std.testing.expect(m.ota.isValid());

    // Confirming a healthy new trial on slot B ratchets min_version -> 1.2.0
    m.ota.active_slot = 1;
    m.ota.trial_boot_pending = 1;
    bm.confirmActiveSlot(&m);
    try std.testing.expectEqual(@as(u8, 0), m.ota.trial_boot_pending);
    try std.testing.expectEqual(@as(u32, 1), m.ota.updates_confirmed);
    try std.testing.expectEqual(bm.SemVer{ .major = 1, .minor = 2, .patch = 0 }, m.ota.min_version);
    try std.testing.expect(m.ota.isValid());

    // Structural OtaBootMeta export preserves exact 52-byte layout
    try std.testing.expectEqual(@as(usize, 52), @sizeOf(bm.OtaBootMeta));
    const copy = m.exportOtaBootMeta(bm.OtaBootMeta);
    try std.testing.expect(copy.isValid());
    try std.testing.expectEqual(m.ota.crc32, copy.crc32);
}
