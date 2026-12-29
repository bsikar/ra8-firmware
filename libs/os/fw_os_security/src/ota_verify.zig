//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap Ed25519-signed OTA firmware manifest verifier, monotonic
//! anti-rollback epoch enforcer, fail-closed board-ID / hardware-revision /
//! SemVer downgrade guard, and incremental SHA-256 streaming image checker
//! (`RA8FW-1977`).
//!
//! Security invariants:
//! - Manifest authenticity, key revocation, artifact digest revocation,
//!   board-ID match, hardware-revision range, SemVer downgrade protection, and
//!   monotonic anti-rollback epoch are all verified fail-closed BEFORE any
//!   firmware bytes are accepted.
//! - Firmware payloads are hashed incrementally via `OtaStreamVerifier.update`
//!   so Cortex-M85 can verify multi-megabyte flash images with ~256 bytes of
//!   stack/state RAM and zero heap allocations.
//! - Anti-rollback epochs advance ONLY via `finishAndAdvanceEpoch` after an
//!   exact byte-count and constant-time SHA-256 digest match.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;
const keystore = @import("keystore.zig");
const fwapp_verify = @import("fwapp_verify.zig");

/// Firmware semantic version (`8` bytes, structural mirror of `fw_os.SemVer`).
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

const manifest_domain = "RA8-OTA-MANIFEST-V1\x00";
const manifest_magic: [4]u8 = .{ 'R', 'A', '8', 'M' };
pub const manifest_format_version: u16 = 1;

/// Default flash partition safety ceiling (4 MiB).
pub const default_max_image_bytes: u32 = 4 * 1024 * 1024;

pub const OtaVerifyError = error{
    InvalidManifest,
    CorruptData,
    BufferTooSmall,
    BoardIdMismatch,
    HardwareRevMismatch,
    EpochRollback,
    VersionDowngrade,
    ImageTooLarge,
    ImageOverflow,
    SizeMismatch,
    DigestMismatch,
    UnknownKey,
    KeyRetired,
    KeyRevoked,
    ArtifactRevoked,
    DomainNotAllowed,
    SignatureInvalid,
    AlreadyFinalized,
    CryptoFailed,
};

/// Target core for the OTA firmware image.
pub const OtaImageTarget = enum(u8) {
    cpu0_m85 = 0,
    cpu1_m33 = 1,

    pub fn signingDomain(self: OtaImageTarget) fwapp_verify.SigningDomain {
        return switch (self) {
            .cpu0_m85 => .ota_cpu0,
            .cpu1_m33 => .ota_cpu1,
        };
    }

    pub fn epochSlot(self: OtaImageTarget) u8 {
        return switch (self) {
            .cpu0_m85 => keystore.EpochSlot.ota_cpu0_floor,
            .cpu1_m33 => keystore.EpochSlot.ota_cpu1_floor,
        };
    }
};

/// Device-side fail-closed policy checked against every incoming OTA manifest.
pub const OtaDevicePolicy = struct {
    expected_board_id: u32,
    hardware_rev: u16,
    current_version: SemVer,
    allow_same_version: bool = false,
    max_image_bytes: u32 = default_max_image_bytes,
};

/// Signed OTA firmware manifest (fixed `136`-byte canonical wire encoding).
pub const OtaFirmwareManifest = struct {
    // 4(magic) + 2(fmt_ver) + 1(target) + 1(flags) + 4(board_id) + 2(min_rev)
    // + 2(max_rev) + 2(maj) + 2(min) + 2(patch) + 2(pad) + 4(epoch) + 4(size)
    // + 32(sha256) + 4(key_id) + 64(sig) + 4(crc32) = 136 bytes.
    pub const wire_bytes: usize = 136;
    const signed_body_bytes: usize = 68;

    format_version: u16 = manifest_format_version,
    target: OtaImageTarget = .cpu0_m85,
    flags: u8 = 0,
    board_id: u32 = 0,
    min_hardware_rev: u16 = 1,
    max_hardware_rev: u16 = 0xFFFF,
    version: SemVer = .{ .major = 0, .minor = 0, .patch = 0 },
    security_epoch: u32 = 0,
    image_size: u32 = 0,
    image_sha256: [32]u8 = @splat(0),
    key_id: u32 = 0,
    signature: [Ed25519.Signature.encoded_length]u8 = @splat(0),

    /// Signs this manifest under `manifest_domain` + target signing domain tag.
    pub fn sign(
        self: *OtaFirmwareManifest,
        signer_seed: [Ed25519.KeyPair.seed_length]u8,
        key_id: u32,
    ) OtaVerifyError!void {
        self.key_id = key_id;
        const kp = Ed25519.KeyPair.generateDeterministic(signer_seed) catch return error.CryptoFailed;
        var msg_buf: [signing_msg_max_len]u8 = undefined;
        const msg = encodeSigningMessage(&msg_buf, self);
        const sig = kp.sign(msg, null) catch return error.CryptoFailed;
        self.signature = sig.toBytes();
    }

    /// Serializes the manifest into a fixed 136-byte little-endian frame with CRC-32.
    pub fn serialize(self: *const OtaFirmwareManifest, out: []u8) OtaVerifyError![]const u8 {
        if (out.len < wire_bytes) return error.BufferTooSmall;
        encodeBody(out[0..signed_body_bytes], self);
        @memcpy(out[signed_body_bytes..][0..64], &self.signature);
        const crc = std.hash.Crc32.hash(out[0 .. signed_body_bytes + 64]);
        std.mem.writeInt(u32, out[signed_body_bytes + 64 ..][0..4], crc, .little);
        return out[0..wire_bytes];
    }

    /// Deserializes and validates framing + IEEE CRC-32 (does NOT verify Ed25519 signature).
    pub fn deserialize(data: []const u8) OtaVerifyError!OtaFirmwareManifest {
        if (data.len != wire_bytes) return error.CorruptData;
        if (!std.mem.eql(u8, data[0..4], &manifest_magic)) return error.CorruptData;
        const fmt_ver = std.mem.readInt(u16, data[4..6], .little);
        if (fmt_ver != manifest_format_version) return error.CorruptData;

        const expected_crc = std.mem.readInt(u32, data[132..136], .little);
        if (expected_crc != std.hash.Crc32.hash(data[0..132])) return error.CorruptData;

        const target: OtaImageTarget = switch (data[6]) {
            0 => .cpu0_m85,
            1 => .cpu1_m33,
            else => return error.CorruptData,
        };

        var m: OtaFirmwareManifest = .{
            .format_version = fmt_ver,
            .target = target,
            .flags = data[7],
            .board_id = std.mem.readInt(u32, data[8..12], .little),
            .min_hardware_rev = std.mem.readInt(u16, data[12..14], .little),
            .max_hardware_rev = std.mem.readInt(u16, data[14..16], .little),
            .version = .{
                .major = std.mem.readInt(u16, data[16..18], .little),
                .minor = std.mem.readInt(u16, data[18..20], .little),
                .patch = std.mem.readInt(u16, data[20..22], .little),
            },
            .security_epoch = std.mem.readInt(u32, data[24..28], .little),
            .image_size = std.mem.readInt(u32, data[28..32], .little),
            .key_id = std.mem.readInt(u32, data[64..68], .little),
        };
        @memcpy(&m.image_sha256, data[32..64]);
        @memcpy(&m.signature, data[68..132]);
        return m;
    }
};

/// Receipt returned only after manifest AND full streaming SHA-256 verification succeed.
pub const OtaReceipt = struct {
    target: OtaImageTarget,
    board_id: u32,
    version: SemVer,
    security_epoch: u32,
    image_size: u32,
    image_sha256: [32]u8,
    key_id: u32,
};

/// Zero-heap streaming OTA firmware verifier.
pub const OtaStreamVerifier = struct {
    manifest: OtaFirmwareManifest,
    hasher: Sha256,
    bytes_received: u32 = 0,
    finalized: bool = false,
    verified: bool = false,

    /// Verifies manifest policy, anti-rollback epoch, revocations, and Ed25519
    /// signature fail-closed, returning an incremental SHA-256 stream verifier.
    pub fn begin(
        manifest: OtaFirmwareManifest,
        policy: OtaDevicePolicy,
        keyring: *const fwapp_verify.KeyRing,
        revocations: *const fwapp_verify.RevocationList,
        epochs: *const keystore.EpochStore,
    ) OtaVerifyError!OtaStreamVerifier {
        if (manifest.format_version != manifest_format_version) return error.InvalidManifest;
        if (manifest.board_id == 0 or policy.expected_board_id == 0) return error.BoardIdMismatch;
        if (manifest.board_id != policy.expected_board_id) return error.BoardIdMismatch;
        if (manifest.min_hardware_rev == 0 or manifest.min_hardware_rev > manifest.max_hardware_rev) {
            return error.InvalidManifest;
        }
        if (policy.hardware_rev < manifest.min_hardware_rev or policy.hardware_rev > manifest.max_hardware_rev) {
            return error.HardwareRevMismatch;
        }
        if (manifest.image_size == 0) return error.InvalidManifest;
        if (manifest.image_size > policy.max_image_bytes) return error.ImageTooLarge;
        if (isAllZero(&manifest.image_sha256)) return error.InvalidManifest;

        // Fail-closed SemVer downgrade guard.
        const cmp = SemVer.compare(manifest.version, policy.current_version);
        if (cmp == .lt or (cmp == .eq and !policy.allow_same_version)) {
            return error.VersionDowngrade;
        }

        // Monotonic anti-rollback epoch floor check.
        const floor = epochs.get(manifest.target.epochSlot()) catch return error.InvalidManifest;
        if (manifest.security_epoch < floor) return error.EpochRollback;

        // Revocation checks (key ID and artifact SHA-256).
        if (revocations.isKeyRevoked(manifest.key_id)) return error.KeyRevoked;
        if (revocations.isDigestRevoked(manifest.image_sha256)) return error.ArtifactRevoked;

        // KeyRing lookup + domain separation + key min_epoch + Ed25519 verify.
        const key_entry = keyring.lookup(manifest.key_id) orelse return error.UnknownKey;
        if (!key_entry.active) return error.KeyRetired;
        const domain = manifest.target.signingDomain();
        if ((key_entry.allowed_domains & domain.bit()) == 0) return error.DomainNotAllowed;
        if (manifest.security_epoch < key_entry.min_epoch) return error.EpochRollback;

        if (isAllZero(&manifest.signature)) return error.SignatureInvalid;
        var msg_buf: [signing_msg_max_len]u8 = undefined;
        const msg = encodeSigningMessage(&msg_buf, &manifest);
        const pk = Ed25519.PublicKey.fromBytes(key_entry.public_key) catch return error.SignatureInvalid;
        const sig = Ed25519.Signature.fromBytes(manifest.signature);
        sig.verify(msg, pk) catch return error.SignatureInvalid;

        return .{
            .manifest = manifest,
            .hasher = Sha256.init(.{}),
            .bytes_received = 0,
            .finalized = false,
            .verified = false,
        };
    }

    /// Feeds the next streamed firmware chunk into the incremental SHA-256 hasher.
    /// Rejects any overflow beyond `manifest.image_size` fail-closed.
    pub fn update(self: *OtaStreamVerifier, chunk: []const u8) OtaVerifyError!void {
        if (self.finalized) return error.AlreadyFinalized;
        const remaining: u64 = @as(u64, self.manifest.image_size) - @as(u64, self.bytes_received);
        if (chunk.len > remaining) return error.ImageOverflow;
        if (chunk.len == 0) return;

        self.hasher.update(chunk);
        self.bytes_received += @intCast(chunk.len);
    }

    /// Finalizes the incremental SHA-256 digest and verifies exact size and
    /// constant-time digest equality against the signed manifest.
    pub fn finish(self: *OtaStreamVerifier) OtaVerifyError!OtaReceipt {
        if (self.finalized) return error.AlreadyFinalized;
        self.finalized = true;

        if (self.bytes_received != self.manifest.image_size) {
            return error.SizeMismatch;
        }

        var computed: [32]u8 = undefined;
        self.hasher.final(&computed);
        if (!std.crypto.timing_safe.eql([32]u8, computed, self.manifest.image_sha256)) {
            return error.DigestMismatch;
        }

        self.verified = true;
        return .{
            .target = self.manifest.target,
            .board_id = self.manifest.board_id,
            .version = self.manifest.version,
            .security_epoch = self.manifest.security_epoch,
            .image_size = self.manifest.image_size,
            .image_sha256 = computed,
            .key_id = self.manifest.key_id,
        };
    }

    /// Finalizes streaming verification and advances the monotonic `EpochStore`
    /// floor ONLY if the full image hash matches the signed manifest.
    pub fn finishAndAdvanceEpoch(
        self: *OtaStreamVerifier,
        epochs: *keystore.EpochStore,
    ) OtaVerifyError!OtaReceipt {
        const receipt = try self.finish();
        const slot = receipt.target.epochSlot();
        epochs.advance(slot, receipt.security_epoch) catch |err| switch (err) {
            error.RollbackAttempt => return error.EpochRollback,
            else => return error.InvalidManifest,
        };
        return receipt;
    }
};

/// One-shot convenience helper for verifying an in-memory OTA image buffer.
pub fn verifyBuffer(
    manifest: OtaFirmwareManifest,
    image: []const u8,
    policy: OtaDevicePolicy,
    keyring: *const fwapp_verify.KeyRing,
    revocations: *const fwapp_verify.RevocationList,
    epochs: *const keystore.EpochStore,
) OtaVerifyError!OtaReceipt {
    var stream = try OtaStreamVerifier.begin(manifest, policy, keyring, revocations, epochs);
    try stream.update(image);
    return stream.finish();
}

const signing_msg_max_len: usize = manifest_domain.len + 24 + OtaFirmwareManifest.signed_body_bytes;

fn encodeBody(out: *[OtaFirmwareManifest.signed_body_bytes]u8, m: *const OtaFirmwareManifest) void {
    @memcpy(out[0..4], &manifest_magic);
    std.mem.writeInt(u16, out[4..6], m.format_version, .little);
    out[6] = @backingInt(m.target);
    out[7] = m.flags;
    std.mem.writeInt(u32, out[8..12], m.board_id, .little);
    std.mem.writeInt(u16, out[12..14], m.min_hardware_rev, .little);
    std.mem.writeInt(u16, out[14..16], m.max_hardware_rev, .little);
    std.mem.writeInt(u16, out[16..18], m.version.major, .little);
    std.mem.writeInt(u16, out[18..20], m.version.minor, .little);
    std.mem.writeInt(u16, out[20..22], m.version.patch, .little);
    out[22] = 0;
    out[23] = 0;
    std.mem.writeInt(u32, out[24..28], m.security_epoch, .little);
    std.mem.writeInt(u32, out[28..32], m.image_size, .little);
    @memcpy(out[32..64], &m.image_sha256);
    std.mem.writeInt(u32, out[64..68], m.key_id, .little);
}

fn encodeSigningMessage(buf: *[signing_msg_max_len]u8, m: *const OtaFirmwareManifest) []const u8 {
    const domain_tag = m.target.signingDomain().contextTag();
    var p: usize = 0;
    @memcpy(buf[p..][0..manifest_domain.len], manifest_domain);
    p += manifest_domain.len;
    @memcpy(buf[p..][0..domain_tag.len], domain_tag);
    p += domain_tag.len;
    encodeBody(buf[p..][0..OtaFirmwareManifest.signed_body_bytes], m);
    p += OtaFirmwareManifest.signed_body_bytes;
    return buf[0..p];
}

fn isAllZero(bytes: []const u8) bool {
    var acc: u8 = 0;
    for (bytes) |b| acc |= b;
    return acc == 0;
}

test "OtaStreamVerifier finishAndAdvanceEpoch rejects concurrent epoch floor advance (TOCTOU)" {
    const seed: [32]u8 = @splat(0x5A);
    const kp = try Ed25519.KeyPair.generateDeterministic(seed);
    var kr = fwapp_verify.KeyRing.init();
    try kr.addKey(1, kp.public_key.toBytes(), fwapp_verify.DomainMask.all_ota, 1);
    const rev = fwapp_verify.RevocationList.init();
    var epochs = keystore.EpochStore{};
    try epochs.advance(keystore.EpochSlot.ota_cpu0_floor, 5);
    const img = "firmware-image-v2";
    var manifest = OtaFirmwareManifest{
        .target = .cpu0_m85,
        .board_id = 0x1234_5678,
        .version = .{ .major = 2, .minor = 0, .patch = 0 },
        .security_epoch = 6,
        .image_size = img.len,
        .image_sha256 = fwapp_verify.sha256Bytes(img),
    };
    try manifest.sign(seed, 1);
    const policy = OtaDevicePolicy{
        .expected_board_id = 0x1234_5678,
        .hardware_rev = 1,
        .current_version = .{ .major = 1, .minor = 0, .patch = 0 },
    };
    var stream = try OtaStreamVerifier.begin(manifest, policy, &kr, &rev, &epochs);
    try stream.update(img);
    // Simulate concurrent epoch advance to 7 before finishAndAdvanceEpoch.
    try epochs.advance(keystore.EpochSlot.ota_cpu0_floor, 7);
    try std.testing.expectError(error.EpochRollback, stream.finishAndAdvanceEpoch(&epochs));
}

const sec = @import("root.zig");

fn makeSeed(seed_byte: u8) [32]u8 {
    var out: [32]u8 = undefined;
    for (&out, 0..) |*b, i| b.* = seed_byte ^ @as(u8, @truncate((i * 29) + 7));
    return out;
}

fn hashBytes(data: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    Sha256.hash(data, &out, .{});
    return out;
}

test "ota_verify streams multi-chunk firmware image, validates Ed25519 manifest, and advances epoch only on match" {
    const signer_seed = makeSeed(0x41);
    const kp = try Ed25519.KeyPair.generateDeterministic(signer_seed);

    var ring = sec.KeyRing.init();
    try ring.addKey(101, kp.public_key.toBytes(), sec.DomainMask.all_ota, 1);
    const rev = sec.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    try epochs.advance(sec.EpochSlot.ota_cpu0_floor, 4);

    // Deterministic synthetic 1024-byte firmware payload streamed across uneven chunks.
    var firmware: [1024]u8 = undefined;
    for (&firmware, 0..) |*b, i| b.* = @truncate((i * 17) ^ 0x5A);

    var manifest: sec.OtaFirmwareManifest = .{
        .target = .cpu0_m85,
        .board_id = 0x5241_3850,
        .min_hardware_rev = 1,
        .max_hardware_rev = 5,
        .version = .{ .major = 1, .minor = 4, .patch = 0 },
        .security_epoch = 5,
        .image_size = firmware.len,
        .image_sha256 = hashBytes(&firmware),
    };
    try manifest.sign(signer_seed, 101);

    // Wire round-trip of the 136-byte signed manifest.
    var wire: [sec.OtaFirmwareManifest.wire_bytes]u8 = undefined;
    const raw = try manifest.serialize(&wire);
    const parsed = try sec.OtaFirmwareManifest.deserialize(raw);

    const policy: sec.OtaDevicePolicy = .{
        .expected_board_id = 0x5241_3850,
        .hardware_rev = 3,
        .current_version = .{ .major = 1, .minor = 3, .patch = 9 },
    };

    var stream = try sec.OtaStreamVerifier.begin(parsed, policy, &ring, &rev, &epochs);
    try stream.update(firmware[0..137]);
    try stream.update(firmware[137..512]);
    try stream.update(firmware[512..999]);
    try stream.update(firmware[999..1024]);

    const receipt = try stream.finishAndAdvanceEpoch(&epochs);
    try std.testing.expectEqual(sec.OtaImageTarget.cpu0_m85, receipt.target);
    try std.testing.expectEqual(@as(u32, 5), receipt.security_epoch);
    try std.testing.expectEqual(@as(u32, 1024), receipt.image_size);
    try std.testing.expectEqual(@as(u32, 5), try epochs.get(sec.EpochSlot.ota_cpu0_floor));

    // Double-finalize or post-finalize update rejected.
    try std.testing.expectError(error.AlreadyFinalized, stream.finish());
    try std.testing.expectError(error.AlreadyFinalized, stream.update("x"));
}

test "ota_verify enforces fail-closed board-ID, hardware-rev, SemVer downgrade, and epoch anti-rollback guards" {
    const signer_seed = makeSeed(0x52);
    const kp = try Ed25519.KeyPair.generateDeterministic(signer_seed);

    var ring = sec.KeyRing.init();
    try ring.addKey(201, kp.public_key.toBytes(), sec.DomainMask.all_ota, 2);
    const rev = sec.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    try epochs.advance(sec.EpochSlot.ota_cpu0_floor, 10);

    const img = "RA8P1_FIRMWARE_IMAGE_PAYLOAD";
    const base_policy: sec.OtaDevicePolicy = .{
        .expected_board_id = 0xAA01,
        .hardware_rev = 3,
        .current_version = .{ .major = 2, .minor = 1, .patch = 0 },
        .max_image_bytes = 64,
    };

    // 1. Board ID mismatch.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA02,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 10,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.BoardIdMismatch,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }

    // 2. Hardware revision out of range.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .min_hardware_rev = 4,
            .max_hardware_rev = 6,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 10,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.HardwareRevMismatch,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }

    // 3. SemVer downgrade (strictly older and equal when allow_same_version=false).
    {
        var m_old: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .version = .{ .major = 2, .minor = 0, .patch = 9 },
            .security_epoch = 11,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m_old.sign(signer_seed, 201);
        try std.testing.expectError(
            error.VersionDowngrade,
            sec.OtaStreamVerifier.begin(m_old, base_policy, &ring, &rev, &epochs),
        );

        var m_same = m_old;
        m_same.version = base_policy.current_version;
        try m_same.sign(signer_seed, 201);
        try std.testing.expectError(
            error.VersionDowngrade,
            sec.OtaStreamVerifier.begin(m_same, base_policy, &ring, &rev, &epochs),
        );
    }

    // 4. Anti-rollback security epoch regression.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 9,
            .image_size = img.len,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.EpochRollback,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }

    // 5. Image size exceeds partition ceiling.
    {
        var m: sec.OtaFirmwareManifest = .{
            .board_id = 0xAA01,
            .version = .{ .major = 2, .minor = 2, .patch = 0 },
            .security_epoch = 10,
            .image_size = 65,
            .image_sha256 = hashBytes(img),
        };
        try m.sign(signer_seed, 201);
        try std.testing.expectError(
            error.ImageTooLarge,
            sec.OtaStreamVerifier.begin(m, base_policy, &ring, &rev, &epochs),
        );
    }
}

test "ota_verify rejects tampered stream, truncated stream, overflow, cross-core replay, and revoked key/digest" {
    const signer_seed = makeSeed(0x63);
    const kp = try Ed25519.KeyPair.generateDeterministic(signer_seed);

    var ring = sec.KeyRing.init();
    try ring.addKey(301, kp.public_key.toBytes(), sec.DomainMask.ota_cpu0, 1);
    var rev = sec.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    try epochs.advance(sec.EpochSlot.ota_cpu0_floor, 1);

    const img = "CLEAN_CPU0_FIRMWARE_BYTES_0123456789";
    var m: sec.OtaFirmwareManifest = .{
        .target = .cpu0_m85,
        .board_id = 0xBB01,
        .version = .{ .major = 1, .minor = 1, .patch = 0 },
        .security_epoch = 2,
        .image_size = img.len,
        .image_sha256 = hashBytes(img),
    };
    try m.sign(signer_seed, 301);

    const policy: sec.OtaDevicePolicy = .{
        .expected_board_id = 0xBB01,
        .hardware_rev = 1,
        .current_version = .{ .major = 1, .minor = 0, .patch = 0 },
    };

    // 1. Single-bit flip in streamed firmware fails digest check and does NOT advance epoch.
    {
        var bad_img = img.*;
        bad_img[10] ^= 0x01;
        var stream = try sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs);
        try stream.update(&bad_img);
        try std.testing.expectError(error.DigestMismatch, stream.finishAndAdvanceEpoch(&epochs));
        try std.testing.expectEqual(@as(u32, 1), try epochs.get(sec.EpochSlot.ota_cpu0_floor));
    }

    // 2. Truncated stream fails with SizeMismatch.
    {
        var stream = try sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs);
        try stream.update(img[0 .. img.len - 1]);
        try std.testing.expectError(error.SizeMismatch, stream.finish());
    }

    // 3. Overflowing stream fails immediately in update().
    {
        var stream = try sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs);
        try stream.update(img);
        try std.testing.expectError(error.ImageOverflow, stream.update("X"));
    }

    // 4. Cross-core target replay (CPU0 manifest retagged as CPU1) fails domain/signature check.
    {
        var m_cpu1 = m;
        m_cpu1.target = .cpu1_m33;
        try std.testing.expectError(
            error.DomainNotAllowed,
            sec.OtaStreamVerifier.begin(m_cpu1, policy, &ring, &rev, &epochs),
        );
    }

    // 5. Revoked artifact digest or revoked key is refused.
    {
        try rev.revokeDigest(m.image_sha256);
        try std.testing.expectError(
            error.ArtifactRevoked,
            sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs),
        );
        try rev.revokeKey(301);
        try std.testing.expectError(
            error.KeyRevoked,
            sec.OtaStreamVerifier.begin(m, policy, &ring, &rev, &epochs),
        );
    }
}

test "ota_verify manifest deserialization rejects CRC corruption and bad magic" {
    const signer_seed = makeSeed(0x74);
    var m: sec.OtaFirmwareManifest = .{
        .board_id = 0xCC01,
        .version = .{ .major = 1, .minor = 0, .patch = 1 },
        .security_epoch = 1,
        .image_size = 16,
        .image_sha256 = hashBytes("0123456789ABCDEF"),
    };
    try m.sign(signer_seed, 401);

    var wire: [sec.OtaFirmwareManifest.wire_bytes]u8 = undefined;
    _ = try m.serialize(&wire);

    var bad_crc = wire;
    bad_crc[40] ^= 0x04;
    try std.testing.expectError(error.CorruptData, sec.OtaFirmwareManifest.deserialize(&bad_crc));

    var bad_magic = wire;
    bad_magic[0] = 'X';
    try std.testing.expectError(error.CorruptData, sec.OtaFirmwareManifest.deserialize(&bad_magic));
}
