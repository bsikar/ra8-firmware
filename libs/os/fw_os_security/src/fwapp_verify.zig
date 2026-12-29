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
