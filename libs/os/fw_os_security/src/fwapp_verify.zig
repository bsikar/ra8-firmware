//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig Ed25519 + SHA-256 `.fwapp` and OTA image verifier (`RA8FW-1977`).
//!
//! Security properties:
//! - Strict domain separation across `.fwapp` bundles, CPU0 OTA images, CPU1
//!   OTA images, and signed boot manifests (eliminating cross-type replay).
//! - Key-ring rotation (up to 8 active/retiring public keys with per-key
//!   domain mask and minimum epoch).
//! - Key-ID and artifact SHA-256 revocation lists (constant-time digest checks).
//! - Monotonic anti-rollback epoch enforcement via `keystore.EpochStore`.
//! - Comptime structural adapters plugging straight into signature verifier
//!   vtables (including `fw_os.OtaSignatureVerifier`) with zero circular package dependencies.

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;
const keystore = @import("keystore.zig");

pub const max_keyring_entries: usize = 8;
pub const max_revoked_keys: usize = 32;
pub const max_revoked_digests: usize = 32;

pub const VerifyError = error{
    KeyRingFull,
    RevocationListFull,
    UnknownKey,
    KeyRetired,
    KeyRevoked,
    ArtifactRevoked,
    DomainNotAllowed,
    RollbackVersion,
    MalformedSignature,
    SignatureInvalid,
};

/// Domain-separated signing context preventing cross-artifact signature replay.
pub const SigningDomain = enum(u8) {
    fwapp_bundle = 1,
    ota_cpu0 = 2,
    ota_cpu1 = 3,
    boot_manifest = 4,

    pub fn bit(self: SigningDomain) u8 {
        return @as(u8, 1) << @as(u3, @intCast(@backingInt(self) - 1));
    }

    pub fn contextTag(self: SigningDomain) []const u8 {
        return switch (self) {
            .fwapp_bundle => "RA8-FWAPP-V1\x00",
            .ota_cpu0 => "RA8-OTA-CPU0-V1\x00",
            .ota_cpu1 => "RA8-OTA-CPU1-V1\x00",
            .boot_manifest => "RA8-BOOT-META-V1\x00",
        };
    }

    pub fn defaultEpochSlot(self: SigningDomain) u8 {
        return switch (self) {
            .fwapp_bundle => keystore.EpochSlot.fwapp_floor,
            .ota_cpu0 => keystore.EpochSlot.ota_cpu0_floor,
            .ota_cpu1 => keystore.EpochSlot.ota_cpu1_floor,
            .boot_manifest => keystore.EpochSlot.boot_manifest_floor,
        };
    }
};

pub const DomainMask = struct {
    pub const fwapp: u8 = SigningDomain.fwapp_bundle.bit();
    pub const ota_cpu0: u8 = SigningDomain.ota_cpu0.bit();
    pub const ota_cpu1: u8 = SigningDomain.ota_cpu1.bit();
    pub const boot_manifest: u8 = SigningDomain.boot_manifest.bit();
    pub const all_ota: u8 = ota_cpu0 | ota_cpu1 | boot_manifest;
    pub const all: u8 = fwapp | ota_cpu0 | ota_cpu1 | boot_manifest;
};

/// Single Ed25519 verification key entry inside `KeyRing`.
pub const KeyEntry = struct {
    occupied: bool = false,
    active: bool = false,
    key_id: u32 = 0,
    public_key: [32]u8 = @splat(0),
    allowed_domains: u8 = 0,
    min_epoch: u32 = 0,
};

/// Zero-heap Ed25519 public key ring supporting key rotation and graceful retirement.
pub const KeyRing = struct {
    entries: [max_keyring_entries]KeyEntry = @splat(.{}),
    primary_key_id: ?u32 = null,

    pub fn init() KeyRing {
        return .{};
    }

    pub fn addKey(
        self: *KeyRing,
        key_id: u32,
        public_key: [32]u8,
        allowed_domains: u8,
        min_epoch: u32,
    ) VerifyError!void {
        // Validate canonical Ed25519 public key bytes on insertion.
        _ = Ed25519.PublicKey.fromBytes(public_key) catch return error.MalformedSignature;

        for (&self.entries) |*e| {
            if (e.occupied and e.key_id == key_id) {
                e.public_key = public_key;
                e.allowed_domains = allowed_domains;
                e.min_epoch = min_epoch;
                e.active = true;
                if (self.primary_key_id == null) self.primary_key_id = key_id;
                return;
            }
        }
        for (&self.entries) |*e| {
            if (!e.occupied) {
                e.* = .{
                    .occupied = true,
                    .active = true,
                    .key_id = key_id,
                    .public_key = public_key,
                    .allowed_domains = allowed_domains,
                    .min_epoch = min_epoch,
                };
                if (self.primary_key_id == null) self.primary_key_id = key_id;
                return;
            }
        }
        return error.KeyRingFull;
    }

    /// Rotates signing authority to `new_key_id`, optionally keeping the previous
    /// primary active for overlap verification during fleet rollout.
    pub fn rotatePrimary(
        self: *KeyRing,
        new_key_id: u32,
        new_public_key: [32]u8,
        allowed_domains: u8,
        min_epoch: u32,
        retire_previous: bool,
    ) VerifyError!void {
        const prev = self.primary_key_id;
        try self.addKey(new_key_id, new_public_key, allowed_domains, min_epoch);
        self.primary_key_id = new_key_id;
        if (retire_previous) {
            if (prev) |old_id| {
                if (old_id != new_key_id) {
                    _ = self.retireKey(old_id);
                }
            }
        }
    }

    pub fn retireKey(self: *KeyRing, key_id: u32) bool {
        for (&self.entries) |*e| {
            if (e.occupied and e.key_id == key_id) {
                e.active = false;
                if (self.primary_key_id == key_id) self.primary_key_id = null;
                return true;
            }
        }
        return false;
    }

    pub fn lookup(self: *const KeyRing, key_id: u32) ?*const KeyEntry {
        for (&self.entries) |*e| {
            if (e.occupied and e.key_id == key_id) return e;
        }
        return null;
    }

    pub fn activeCount(self: *const KeyRing) usize {
        var n: usize = 0;
        for (self.entries) |e| {
            if (e.occupied and e.active) n += 1;
        }
        return n;
    }
};

/// Zero-heap revocation list for compromised key IDs and revoked artifact digests.
pub const RevocationList = struct {
    revoked_keys: [max_revoked_keys]u32 = @splat(0),
    key_count: usize = 0,
    revoked_digests: [max_revoked_digests][32]u8 = @splat(@splat(0)),
    digest_count: usize = 0,

    pub fn init() RevocationList {
        return .{};
    }

    pub fn revokeKey(self: *RevocationList, key_id: u32) VerifyError!void {
        if (self.isKeyRevoked(key_id)) return;
        if (self.key_count >= max_revoked_keys) return error.RevocationListFull;
        self.revoked_keys[self.key_count] = key_id;
        self.key_count += 1;
    }

    pub fn isKeyRevoked(self: *const RevocationList, key_id: u32) bool {
        for (self.revoked_keys[0..self.key_count]) |k| {
            if (k == key_id) return true;
        }
        return false;
    }

    pub fn revokeDigest(self: *RevocationList, digest: [32]u8) VerifyError!void {
        if (self.isDigestRevoked(digest)) return;
        if (self.digest_count >= max_revoked_digests) return error.RevocationListFull;
        self.revoked_digests[self.digest_count] = digest;
        self.digest_count += 1;
    }

    pub fn isDigestRevoked(self: *const RevocationList, digest: [32]u8) bool {
        for (self.revoked_digests[0..self.digest_count]) |rev| {
            if (std.crypto.timing_safe.eql([32]u8, rev, digest)) return true;
        }
        return false;
    }
};

/// Computes the canonical domain-separated SHA-256 signing transcript:
///   SHA256(domain_tag || version_le32 || epoch_le32 || len(header)_le32 || SHA256(header) || payload_sha256)
pub fn computeSigningTranscript(
    domain: SigningDomain,
    version: u32,
    security_epoch: u32,
    header_bytes: []const u8,
    payload_sha256: [32]u8,
) [32]u8 {
    var hdr_hash: [32]u8 = undefined;
    Sha256.hash(header_bytes, &hdr_hash, .{});

    var h = Sha256.init(.{});
    h.update(domain.contextTag());
    var meta_buf: [12]u8 = undefined;
    std.mem.writeInt(u32, meta_buf[0..4], version, .little);
    std.mem.writeInt(u32, meta_buf[4..8], security_epoch, .little);
    std.mem.writeInt(u32, meta_buf[8..12], @intCast(@min(header_bytes.len, std.math.maxInt(u32))), .little);
    h.update(&meta_buf);
    h.update(&hdr_hash);
    h.update(&payload_sha256);

    var out: [32]u8 = undefined;
    h.final(&out);
    return out;
}

/// Computes SHA-256 over `data`.
pub fn sha256Bytes(data: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    Sha256.hash(data, &out, .{});
    return out;
}

/// Signs a domain-separated artifact transcript with an Ed25519 key pair.
pub fn signArtifact(
    domain: SigningDomain,
    version: u32,
    security_epoch: u32,
    header_bytes: []const u8,
    payload_sha256: [32]u8,
    kp: Ed25519.KeyPair,
) VerifyError![64]u8 {
    const transcript = computeSigningTranscript(domain, version, security_epoch, header_bytes, payload_sha256);
    const sig = kp.sign(&transcript, null) catch return error.MalformedSignature;
    return sig.toBytes();
}

/// Rejects trivially malformed all-zero signatures before curve verification.
fn isAllZeroSig(sig: [64]u8) bool {
    var acc: u8 = 0;
    for (sig) |b| acc |= b;
    return acc == 0;
}

/// Verified artifact summary returned on successful signature check.
pub const VerificationReceipt = struct {
    domain: SigningDomain,
    key_id: u32,
    version: u32,
    security_epoch: u32,
    payload_sha256: [32]u8,
};

/// Domain-separated Ed25519 + SHA-256 verifier for `.fwapp` bundles and OTA images.
pub const ArtifactVerifier = struct {
    keyring: *const KeyRing,
    revocations: *const RevocationList,
    epochs: ?*keystore.EpochStore = null,

    pub fn init(
        keyring: *const KeyRing,
        revocations: *const RevocationList,
        epochs: ?*keystore.EpochStore,
    ) ArtifactVerifier {
        return .{
            .keyring = keyring,
            .revocations = revocations,
            .epochs = epochs,
        };
    }

    /// Verifies a `.fwapp` bundle (`header_bytes` + `payload_bytes`) under `SigningDomain.fwapp_bundle`.
    pub fn verifyFwapp(
        self: *const ArtifactVerifier,
        key_id: u32,
        version: u32,
        security_epoch: u32,
        header_bytes: []const u8,
        payload_bytes: []const u8,
        signature: [64]u8,
    ) VerifyError!VerificationReceipt {
        const payload_digest = sha256Bytes(payload_bytes);
        return self.verifyDigest(
            .fwapp_bundle,
            key_id,
            version,
            security_epoch,
            header_bytes,
            payload_digest,
            signature,
        );
    }

    /// Verifies an OTA image digest (`ota_cpu0` or `ota_cpu1`) against domain-separated Ed25519.
    pub fn verifyOtaImage(
        self: *const ArtifactVerifier,
        domain: SigningDomain,
        key_id: u32,
        version: u32,
        security_epoch: u32,
        header_bytes: []const u8,
        payload_sha256: [32]u8,
        signature: [64]u8,
    ) VerifyError!VerificationReceipt {
        if (domain != .ota_cpu0 and domain != .ota_cpu1) return error.DomainNotAllowed;
        return self.verifyDigest(
            domain,
            key_id,
            version,
            security_epoch,
            header_bytes,
            payload_sha256,
            signature,
        );
    }

    /// Core domain-separated verifier enforcing revocations, key-ring policy,
    /// anti-rollback epoch floors, and strict Ed25519 signature verification.
    pub fn verifyDigest(
        self: *const ArtifactVerifier,
        domain: SigningDomain,
        key_id: u32,
        version: u32,
        security_epoch: u32,
        header_bytes: []const u8,
        payload_sha256: [32]u8,
        signature: [64]u8,
    ) VerifyError!VerificationReceipt {
        if (isAllZeroSig(signature)) return error.MalformedSignature;
        if (self.revocations.isKeyRevoked(key_id)) return error.KeyRevoked;
        if (self.revocations.isDigestRevoked(payload_sha256)) return error.ArtifactRevoked;

        const key_entry = self.keyring.lookup(key_id) orelse return error.UnknownKey;
        if (!key_entry.active) return error.KeyRetired;
        if ((key_entry.allowed_domains & domain.bit()) == 0) return error.DomainNotAllowed;
        if (security_epoch < key_entry.min_epoch) return error.RollbackVersion;

        if (self.epochs) |ep| {
            ep.checkFloor(domain.defaultEpochSlot(), security_epoch) catch return error.RollbackVersion;
        }

        const transcript = computeSigningTranscript(
            domain,
            version,
            security_epoch,
            header_bytes,
            payload_sha256,
        );
        const pk = Ed25519.PublicKey.fromBytes(key_entry.public_key) catch return error.MalformedSignature;
        const sig = Ed25519.Signature.fromBytes(signature);
        sig.verify(&transcript, pk) catch return error.SignatureInvalid;

        return .{
            .domain = domain,
            .key_id = key_id,
            .version = version,
            .security_epoch = security_epoch,
            .payload_sha256 = payload_sha256,
        };
    }

    /// Advances the anti-rollback floor for `receipt.domain` after verified install.
    pub fn commitVerifiedEpoch(self: *ArtifactVerifier, receipt: VerificationReceipt) VerifyError!void {
        if (self.epochs) |ep| {
            ep.advance(receipt.domain.defaultEpochSlot(), receipt.security_epoch) catch return error.RollbackVersion;
        }
    }
};

/// Context binding `ArtifactVerifier` to any structurally matching `.fwapp` signature verifier vtable.
pub const FwappVerifierBinding = struct {
    verifier: *const ArtifactVerifier,
    key_id: u32,
    version: u32,
    security_epoch: u32,

    /// Returns any structurally matching signature verifier vtable.
    pub fn bind(self: *const FwappVerifierBinding, comptime TargetVerifier: type) TargetVerifier {
        const Bridge = struct {
            fn onVerify(
                raw: *anyopaque,
                header_bytes: []const u8,
                payload_bytes: []const u8,
                signature: *const [64]u8,
            ) bool {
                const b: *const FwappVerifierBinding = @ptrCast(@alignCast(raw));
                _ = b.verifier.verifyFwapp(
                    b.key_id,
                    b.version,
                    b.security_epoch,
                    header_bytes,
                    payload_bytes,
                    signature.*,
                ) catch return false;
                return true;
            }
        };
        return .{
            .ptr = @ptrCast(@constCast(self)),
            .verify = Bridge.onVerify,
        };
    }
};

/// Context binding `ArtifactVerifier` directly to `fw_os.OtaSignatureVerifier`.
pub const OtaVerifierBinding = struct {
    verifier: *const ArtifactVerifier,
    domain: SigningDomain,
    key_id: u32,

    /// Returns any structurally matching `fw_os.OtaSignatureVerifier` vtable.
    pub fn bind(self: *const OtaVerifierBinding, comptime TargetVerifier: type) TargetVerifier {
        const VerifyFnPtr = @FieldType(TargetVerifier, "verify");
        const VerifyFn = @typeInfo(@typeInfo(VerifyFnPtr).pointer.child).@"fn";
        const HeaderPtrT = VerifyFn.param_types[3].?;

        const Bridge = struct {
            fn onVerify(
                raw: *anyopaque,
                sha256: *const [32]u8,
                signature: *const [64]u8,
                header: HeaderPtrT,
            ) bool {
                const b: *const OtaVerifierBinding = @ptrCast(@alignCast(raw));
                const packed_ver: u32 = (@as(u32, header.version.major) << 16) |
                    (@as(u32, header.version.minor) << 8) |
                    @as(u32, @truncate(header.version.patch));
                var hdr_buf: [12]u8 = undefined;
                std.mem.writeInt(u32, hdr_buf[0..4], packed_ver, .little);
                std.mem.writeInt(u32, hdr_buf[4..8], header.security_epoch, .little);
                std.mem.writeInt(u32, hdr_buf[8..12], header.image_size, .little);
                _ = b.verifier.verifyOtaImage(
                    b.domain,
                    b.key_id,
                    packed_ver,
                    header.security_epoch,
                    &hdr_buf,
                    sha256.*,
                    signature.*,
                ) catch return false;
                return true;
            }
        };
        return .{
            .ptr = @ptrCast(@constCast(self)),
            .verify = Bridge.onVerify,
        };
    }
};

test "Ed25519 + SHA-256 verification and strict cross-domain replay rejection" {
    const kp1 = makeKeyPair(0x11);
    var ring = fv.KeyRing.init();
    try ring.addKey(1, kp1.public_key.toBytes(), fv.DomainMask.all, 1);

    var rev = fv.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, &epochs);

    const hdr = "FWAPP_HDR_V1";
    const payload = "ARMV8M_CODE_AND_RODATA_PAYLOAD";
    const digest = fv.sha256Bytes(payload);

    // Valid .fwapp signature succeeds
    const fwapp_sig = try fv.signArtifact(.fwapp_bundle, 10, 2, hdr, digest, kp1);
    const receipt = try verifier.verifyFwapp(1, 10, 2, hdr, payload, fwapp_sig);
    try std.testing.expectEqual(fv.SigningDomain.fwapp_bundle, receipt.domain);
    try std.testing.expectEqual(@as(u32, 2), receipt.security_epoch);

    // Cross-type replay: presenting the exact .fwapp signature as ota_cpu0 MUST fail!
    try std.testing.expectError(
        error.SignatureInvalid,
        verifier.verifyOtaImage(.ota_cpu0, 1, 10, 2, hdr, digest, fwapp_sig),
    );

    // Valid ota_cpu0 signature cannot replay as ota_cpu1!
    const cpu0_sig = try fv.signArtifact(.ota_cpu0, 10, 2, hdr, digest, kp1);
    _ = try verifier.verifyOtaImage(.ota_cpu0, 1, 10, 2, hdr, digest, cpu0_sig);
    try std.testing.expectError(
        error.SignatureInvalid,
        verifier.verifyOtaImage(.ota_cpu1, 1, 10, 2, hdr, digest, cpu0_sig),
    );
}

const sec = @import("root.zig");
const fv = sec.fwapp_verify;

fn makeKeyPair(seed_byte: u8) Ed25519.KeyPair {
    const seed: [32]u8 = @splat(seed_byte);
    return Ed25519.KeyPair.generateDeterministic(seed) catch unreachable;
}

test "key-ring rotation, revocation list, and anti-rollback epoch enforcement" {
    const kp1 = makeKeyPair(0x21);
    const kp2 = makeKeyPair(0x22);

    var ring = fv.KeyRing.init();
    try ring.addKey(1, kp1.public_key.toBytes(), fv.DomainMask.fwapp, 1);
    var rev = fv.RevocationList.init();
    var epochs: sec.EpochStore = .{};
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, &epochs);

    const hdr = "HDR";
    const payload = "PAYLOAD_V2";
    const digest = fv.sha256Bytes(payload);
    const sig1 = try fv.signArtifact(.fwapp_bundle, 1, 3, hdr, digest, kp1);

    // Verify epoch 3 and commit anti-rollback floor -> epoch 2 now rejected!
    const rcpt = try verifier.verifyFwapp(1, 1, 3, hdr, payload, sig1);
    try verifier.commitVerifiedEpoch(rcpt);
    const old_sig = try fv.signArtifact(.fwapp_bundle, 1, 2, hdr, digest, kp1);
    try std.testing.expectError(error.RollbackVersion, verifier.verifyFwapp(1, 1, 2, hdr, payload, old_sig));

    // Rotate primary to key 2 keeping key 1 active for overlap
    try ring.rotatePrimary(2, kp2.public_key.toBytes(), fv.DomainMask.fwapp, 3, false);
    const sig2 = try fv.signArtifact(.fwapp_bundle, 2, 4, hdr, digest, kp2);
    _ = try verifier.verifyFwapp(1, 1, 3, hdr, payload, sig1);
    _ = try verifier.verifyFwapp(2, 2, 4, hdr, payload, sig2);

    // Retiring key 1 rejects sig1 with KeyRetired while key 2 stays valid
    try std.testing.expect(ring.retireKey(1));
    try std.testing.expectError(error.KeyRetired, verifier.verifyFwapp(1, 1, 3, hdr, payload, sig1));
    _ = try verifier.verifyFwapp(2, 2, 4, hdr, payload, sig2);

    // Revoking key 2 rejects sig2 with KeyRevoked
    try rev.revokeKey(2);
    try std.testing.expectError(error.KeyRevoked, verifier.verifyFwapp(2, 2, 4, hdr, payload, sig2));

    // Revoking artifact digest rejects even a newly added active key 3
    const kp3 = makeKeyPair(0x23);
    try ring.addKey(3, kp3.public_key.toBytes(), fv.DomainMask.fwapp, 1);
    const sig3 = try fv.signArtifact(.fwapp_bundle, 3, 5, hdr, digest, kp3);
    try rev.revokeDigest(digest);
    try std.testing.expectError(error.ArtifactRevoked, verifier.verifyFwapp(3, 3, 5, hdr, payload, sig3));
}

test "adversarial malformed signatures, bit-flips, and domain restrictions are rejected" {
    const kp = makeKeyPair(0x33);
    var ring = fv.KeyRing.init();
    // Key 7 is ONLY authorized for fwapp_bundle (NOT ota_cpu0)
    try ring.addKey(7, kp.public_key.toBytes(), fv.DomainMask.fwapp, 1);
    var rev = fv.RevocationList.init();
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, null);

    const hdr = "ADV_HDR";
    const payload = "ADV_PAYLOAD";
    const digest = fv.sha256Bytes(payload);
    const valid_sig = try fv.signArtifact(.fwapp_bundle, 1, 1, hdr, digest, kp);

    // 1. All-zero signature -> MalformedSignature
    const zero_sig: [64]u8 = @splat(0);
    try std.testing.expectError(error.MalformedSignature, verifier.verifyFwapp(7, 1, 1, hdr, payload, zero_sig));

    // 2. All-0xFF non-canonical scalar/point signature -> SignatureInvalid
    const ff_sig: [64]u8 = @splat(0xFF);
    try std.testing.expectError(error.SignatureInvalid, verifier.verifyFwapp(7, 1, 1, hdr, payload, ff_sig));

    // 3. Single-bit flip in signature -> SignatureInvalid
    var flipped_sig = valid_sig;
    flipped_sig[31] ^= 0x01;
    try std.testing.expectError(error.SignatureInvalid, verifier.verifyFwapp(7, 1, 1, hdr, payload, flipped_sig));

    // 4. Single-bit flip in payload -> SignatureInvalid
    try std.testing.expectError(error.SignatureInvalid, verifier.verifyFwapp(7, 1, 1, hdr, "ADV_PAYLOAE", valid_sig));

    // 5. Unknown key ID -> UnknownKey
    try std.testing.expectError(error.UnknownKey, verifier.verifyFwapp(99, 1, 1, hdr, payload, valid_sig));

    // 6. Key restricted to fwapp cannot sign ota_cpu0 -> DomainNotAllowed
    const ota_sig = try fv.signArtifact(.ota_cpu0, 1, 1, hdr, digest, kp);
    try std.testing.expectError(error.DomainNotAllowed, verifier.verifyOtaImage(.ota_cpu0, 7, 1, 1, hdr, digest, ota_sig));
}

test "FwappVerifierBinding and OtaVerifierBinding adapt cleanly to fw_os vtables" {
    const ExternalFwappVerifier = struct {
        ptr: *anyopaque,
        verify: *const fn (*anyopaque, []const u8, []const u8, *const [64]u8) bool,
    };
    const ExternalOtaHeader = struct {
        version: sec.SemVer = .{},
        security_epoch: u32 = 1,
        image_size: u32 = 0,
        expected_sha256: [32]u8 = @splat(0),
        signature: [64]u8 = @splat(0),
    };
    const ExternalOtaVerifier = struct {
        ptr: *anyopaque,
        verify: *const fn (*anyopaque, *const [32]u8, *const [64]u8, *const ExternalOtaHeader) bool,
    };

    const kp = makeKeyPair(0x55);
    var ring = fv.KeyRing.init();
    try ring.addKey(1, kp.public_key.toBytes(), fv.DomainMask.all, 1);
    var rev = fv.RevocationList.init();
    var verifier = fv.ArtifactVerifier.init(&ring, &rev, null);

    // Test .fwapp SignatureVerifier binding
    const hdr = "FWAPP_168B_HDR";
    const pay = "CODE_BYTES";
    const fwapp_sig = try fv.signArtifact(.fwapp_bundle, 1, 2, hdr, fv.sha256Bytes(pay), kp);
    const fb: fv.FwappVerifierBinding = .{ .verifier = &verifier, .key_id = 1, .version = 1, .security_epoch = 2 };
    const ext_fw = fb.bind(ExternalFwappVerifier);
    try std.testing.expect(ext_fw.verify(ext_fw.ptr, hdr, pay, &fwapp_sig));
    try std.testing.expect(!ext_fw.verify(ext_fw.ptr, hdr, "BAD_BYTES!", &fwapp_sig));

    // Test fw_os.OtaSignatureVerifier binding
    const ota_hdr: ExternalOtaHeader = .{
        .version = .{ .major = 2, .minor = 1, .patch = 3 },
        .security_epoch = 4,
        .image_size = 131_072,
    };
    const ota_digest = fv.sha256Bytes("OTA_IMAGE_PAYLOAD");
    var ota_hdr_bytes: [12]u8 = undefined;
    std.mem.writeInt(u32, ota_hdr_bytes[0..4], ota_hdr.version.toPackedU32(), .little);
    std.mem.writeInt(u32, ota_hdr_bytes[4..8], ota_hdr.security_epoch, .little);
    std.mem.writeInt(u32, ota_hdr_bytes[8..12], ota_hdr.image_size, .little);
    const ota_sig = try fv.signArtifact(.ota_cpu0, ota_hdr.version.toPackedU32(), 4, &ota_hdr_bytes, ota_digest, kp);

    const ob: fv.OtaVerifierBinding = .{ .verifier = &verifier, .domain = .ota_cpu0, .key_id = 1 };
    const ext_ota = ob.bind(ExternalOtaVerifier);
    try std.testing.expect(ext_ota.verify(ext_ota.ptr, &ota_digest, &ota_sig, &ota_hdr));
}
