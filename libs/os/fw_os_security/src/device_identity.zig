//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap per-unit device identity, Ed25519-signed attestation
//! challenge/response, and irreversible factory-provisioning FSM
//! (`unprovisioned` -> `provisioned` -> `production_locked`, `RA8FW-1977`).
//!
//! Security invariants:
//! - The per-unit Ed25519 identity private key lives exclusively inside a
//!   non-exportable TrustZone `KeyStore` slot (`nsc_callable`); private key
//!   bytes are never exported to produce attestations.
//! - Factory provisioning transitions are strictly one-way (`unprovisioned` ->
//!   `provisioned` -> `production_locked`) and require `.secure` caller context.
//! - Attestation reports bind `(version, provisioning_state, hardware_uid,
//!   hardware_rev, device_pubkey, challenge_nonce, firmware_sha256,
//!   security_epoch, boot_slot, attested_at_ms)` under a domain-separated
//!   Ed25519 signature (`"RA8-ATTEST-V1\x00"`).

const std = @import("std");
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;
const keystore = @import("keystore.zig");

pub const max_serial_len: usize = 32;
pub const challenge_len: usize = 32;
pub const hardware_uid_len: usize = 16;

const attest_domain = "RA8-ATTEST-V1\x00";
const factory_cert_domain = "RA8-FACTORY-CERT-V1\x00";
const device_id_domain = "RA8-DEVICE-ID-V1\x00";

pub const IdentityError = error{
    InvalidStateTransition,
    NotProvisioned,
    AlreadyProvisioned,
    ProductionLocked,
    InvalidSerial,
    InvalidHardwareRev,
    InvalidChallenge,
    AccessDenied,
    CryptoFailed,
    SignatureInvalid,
    DeviceMismatch,
    ChallengeMismatch,
    FirmwareHashMismatch,
    EpochTooOld,
    NotProductionLocked,
    CorruptData,
    BufferTooSmall,
};

/// Irreversible factory-provisioning lifecycle state.
pub const ProvisioningState = enum(u8) {
    unprovisioned = 0,
    provisioned = 1,
    production_locked = 2,
};

/// Non-secret per-unit device identity metadata.
pub const DeviceInfo = struct {
    hardware_uid: [hardware_uid_len]u8 = @splat(0),
    hardware_rev: u16 = 0,
    batch_code: u32 = 0,
    serial_len: u8 = 0,
    serial: [max_serial_len]u8 = @splat(0),
    device_pubkey: [Ed25519.PublicKey.encoded_length]u8 = @splat(0),
    factory_cert_sig: [Ed25519.Signature.encoded_length]u8 = @splat(0),
    has_factory_cert: bool = false,

    pub fn serialSlice(self: *const DeviceInfo) []const u8 {
        return self.serial[0..@min(@as(usize, self.serial_len), max_serial_len)];
    }

    /// Stable domain-separated SHA-256 fingerprint of `(hardware_uid, device_pubkey)`.
    pub fn deviceIdDigest(self: *const DeviceInfo) [32]u8 {
        var h = Sha256.init(.{});
        h.update(device_id_domain);
        h.update(&self.hardware_uid);
        h.update(&self.device_pubkey);
        var out: [32]u8 = undefined;
        h.final(&out);
        return out;
    }

    /// Verifies the optional factory CA signature binding unit identity metadata
    /// and `device_pubkey` under `factory_cert_domain`.
    pub fn verifyFactoryCert(self: *const DeviceInfo, factory_ca_pubkey: [32]u8) bool {
        if (!self.has_factory_cert or self.serial_len == 0 or self.serial_len > max_serial_len) return false;
        var buf: [factory_cert_domain.len + hardware_uid_len + 2 + 4 + 1 + max_serial_len + 32]u8 = undefined;
        const msg = encodeFactoryCertMessage(&buf, self);
        const pk = Ed25519.PublicKey.fromBytes(factory_ca_pubkey) catch return false;
        const sig = Ed25519.Signature.fromBytes(self.factory_cert_sig);
        sig.verify(msg, pk) catch return false;
        return true;
    }
};

/// Verifier-supplied freshness challenge for remote/local device attestation.
pub const AttestationChallenge = struct {
    nonce: [challenge_len]u8,
    requested_at_epoch_s: u64 = 0,
};

/// Ed25519-signed attestation proving genuine device + active firmware hash + epoch.
pub const AttestationReport = struct {
    pub const format_version: u16 = 1;

    version: u16 = format_version,
    state: ProvisioningState = .unprovisioned,
    boot_slot: u8 = 0,
    hardware_rev: u16 = 0,
    security_epoch: u32 = 0,
    attested_at_ms: u64 = 0,
    hardware_uid: [hardware_uid_len]u8 = @splat(0),
    device_pubkey: [Ed25519.PublicKey.encoded_length]u8 = @splat(0),
    challenge_nonce: [challenge_len]u8 = @splat(0),
    firmware_sha256: [32]u8 = @splat(0),
    signature: [Ed25519.Signature.encoded_length]u8 = @splat(0),

    /// Verifies the report signature, challenge nonce, optional expected device
    /// public key, optional expected firmware digest, minimum anti-rollback
    /// epoch, and optional production-lock policy.
    pub fn verify(
        self: *const AttestationReport,
        expected_challenge: [challenge_len]u8,
        expected_pubkey: ?[32]u8,
        expected_firmware_sha256: ?[32]u8,
        min_epoch: u32,
        require_production_locked: bool,
    ) IdentityError!void {
        if (self.version != format_version) return error.CorruptData;
        if (isAllZero(&expected_challenge)) return error.InvalidChallenge;
        if (!std.crypto.timing_safe.eql([challenge_len]u8, self.challenge_nonce, expected_challenge)) {
            return error.ChallengeMismatch;
        }
        if (expected_pubkey) |pk| {
            if (!std.crypto.timing_safe.eql([32]u8, self.device_pubkey, pk)) {
                return error.DeviceMismatch;
            }
        }
        if (expected_firmware_sha256) |fw_hash| {
            if (!std.crypto.timing_safe.eql([32]u8, self.firmware_sha256, fw_hash)) {
                return error.FirmwareHashMismatch;
            }
        }
        if (self.security_epoch < min_epoch) return error.EpochTooOld;
        if (require_production_locked and self.state != .production_locked) {
            return error.NotProductionLocked;
        }

        var msg_buf: [attest_message_len]u8 = undefined;
        const msg = encodeAttestationMessage(&msg_buf, self);
        const pk = Ed25519.PublicKey.fromBytes(self.device_pubkey) catch return error.SignatureInvalid;
        const sig = Ed25519.Signature.fromBytes(self.signature);
        sig.verify(msg, pk) catch return error.SignatureInvalid;
    }

    /// Verifies that this attestation report matches a factory-certified `DeviceInfo`.
    pub fn verifyWithFactoryCert(
        self: *const AttestationReport,
        info: *const DeviceInfo,
        factory_ca_pubkey: [32]u8,
        expected_challenge: [challenge_len]u8,
        expected_firmware_sha256: ?[32]u8,
        min_epoch: u32,
        require_production_locked: bool,
    ) IdentityError!void {
        if (!info.verifyFactoryCert(factory_ca_pubkey)) return error.SignatureInvalid;
        if (!std.crypto.timing_safe.eql([hardware_uid_len]u8, self.hardware_uid, info.hardware_uid)) {
            return error.DeviceMismatch;
        }
        if (self.hardware_rev != info.hardware_rev) return error.DeviceMismatch;
        try self.verify(
            expected_challenge,
            info.device_pubkey,
            expected_firmware_sha256,
            min_epoch,
            require_production_locked,
        );
    }
};

/// Signs factory-certificate metadata for unit provisioning tests / factory tools.
pub fn signFactoryCert(
    factory_ca_seed: [Ed25519.KeyPair.seed_length]u8,
    info: *const DeviceInfo,
) IdentityError![Ed25519.Signature.encoded_length]u8 {
    if (info.serial_len == 0 or info.serial_len > max_serial_len) return error.InvalidSerial;
    const kp = Ed25519.KeyPair.generateDeterministic(factory_ca_seed) catch return error.CryptoFailed;
    var buf: [factory_cert_domain.len + hardware_uid_len + 2 + 4 + 1 + max_serial_len + 32]u8 = undefined;
    const msg = encodeFactoryCertMessage(&buf, info);
    const sig = kp.sign(msg, null) catch return error.CryptoFailed;
    return sig.toBytes();
}

/// Zero-heap per-unit device identity manager and irreversible factory FSM.
pub const DeviceIdentity = struct {
    const persist_magic: [4]u8 = .{ 'R', 'A', '8', 'I' };
    const persist_version: u16 = 1;
    // magic(4) + ver(2) + state(1) + has_cert(1) + hw_rev(2) + serial_len(1) + pad(1)
    // + batch_code(4) + uid(16) + serial(32) + pubkey(32) + factory_sig(64) + crc32(4) = 164 bytes
    pub const serialized_bytes: usize = 164;

    state: ProvisioningState = .unprovisioned,
    info: DeviceInfo = .{},
    identity_key: ?keystore.KeyHandle = null,
    attestation_count: u32 = 0,

    pub fn init(hardware_uid: [hardware_uid_len]u8) DeviceIdentity {
        return .{
            .state = .unprovisioned,
            .info = .{ .hardware_uid = hardware_uid },
            .identity_key = null,
            .attestation_count = 0,
        };
    }

    pub fn isProvisioned(self: *const DeviceIdentity) bool {
        return self.state == .provisioned or self.state == .production_locked;
    }

    pub fn isProductionLocked(self: *const DeviceIdentity) bool {
        return self.state == .production_locked;
    }

    /// Transitions `unprovisioned` -> `provisioned`, importing the device's
    /// Ed25519 identity seed into a non-exportable `nsc_callable` TrustZone
    /// `KeyStore` slot. Requires `.secure` caller context.
    pub fn provision(
        self: *DeviceIdentity,
        ks: *keystore.KeyStore,
        caller: keystore.CallerContext,
        identity_seed: [Ed25519.KeyPair.seed_length]u8,
        hardware_rev: u16,
        batch_code: u32,
        serial: []const u8,
    ) IdentityError!keystore.KeyHandle {
        if (caller != .secure) return error.AccessDenied;
        switch (self.state) {
            .unprovisioned => {},
            .provisioned => return error.AlreadyProvisioned,
            .production_locked => return error.ProductionLocked,
        }
        if (hardware_rev == 0) return error.InvalidHardwareRev;
        if (serial.len == 0 or serial.len > max_serial_len) return error.InvalidSerial;
        for (serial) |c| {
            if (c < 0x20 or c > 0x7E) return error.InvalidSerial;
        }

        const handle = ks.importEd25519Seed(.secure, .nsc_callable, identity_seed) catch |err| switch (err) {
            error.AccessDenied => return error.AccessDenied,
            else => return error.CryptoFailed,
        };
        const pubkey = ks.publicKeyEd25519(.secure, handle) catch return error.CryptoFailed;

        self.info.hardware_rev = hardware_rev;
        self.info.batch_code = batch_code;
        self.info.serial_len = @intCast(serial.len);
        @memset(&self.info.serial, 0);
        @memcpy(self.info.serial[0..serial.len], serial);
        self.info.device_pubkey = pubkey;
        @memset(&self.info.factory_cert_sig, 0);
        self.info.has_factory_cert = false;
        self.identity_key = handle;
        self.state = .provisioned;
        return handle;
    }

    /// Verifies and binds a factory CA Ed25519 certificate onto a provisioned
    /// (not yet locked) device. Requires `.secure` caller context.
    pub fn installFactoryCertificate(
        self: *DeviceIdentity,
        caller: keystore.CallerContext,
        factory_ca_pubkey: [32]u8,
        cert_sig: [Ed25519.Signature.encoded_length]u8,
    ) IdentityError!void {
        if (caller != .secure) return error.AccessDenied;
        switch (self.state) {
            .unprovisioned => return error.NotProvisioned,
            .provisioned => {},
            .production_locked => return error.ProductionLocked,
        }

        var candidate = self.info;
        candidate.factory_cert_sig = cert_sig;
        candidate.has_factory_cert = true;
        if (!candidate.verifyFactoryCert(factory_ca_pubkey)) {
            return error.SignatureInvalid;
        }
        self.info = candidate;
    }

    /// Irreversibly locks the unit (`provisioned` -> `production_locked`).
    /// After locking, provisioning and certificate edits are permanently refused.
    pub fn lockProduction(
        self: *DeviceIdentity,
        caller: keystore.CallerContext,
    ) IdentityError!void {
        if (caller != .secure) return error.AccessDenied;
        switch (self.state) {
            .unprovisioned => return error.NotProvisioned,
            .provisioned => self.state = .production_locked,
            .production_locked => return error.ProductionLocked,
        }
    }

    /// Explicit FSM transition validator enforcing strict one-way progression.
    /// Rejects backward transitions, self-transitions, and skipping `.provisioned`.
    pub fn canTransition(from: ProvisioningState, to: ProvisioningState) bool {
        return (from == .unprovisioned and to == .provisioned) or
            (from == .provisioned and to == .production_locked);
    }

    /// Produces a domain-separated Ed25519 attestation report binding the unit's
    /// identity, provisioning state, active firmware SHA-256, anti-rollback
    /// epoch, and verifier challenge nonce without ever exporting private keys.
    pub fn attest(
        self: *DeviceIdentity,
        ks: *keystore.KeyStore,
        caller: keystore.CallerContext,
        challenge: AttestationChallenge,
        firmware_sha256: [32]u8,
        security_epoch: u32,
        boot_slot: u8,
        attested_at_ms: u64,
    ) IdentityError!AttestationReport {
        if (!self.isProvisioned()) return error.NotProvisioned;
        const handle = self.identity_key orelse return error.NotProvisioned;
        if (isAllZero(&challenge.nonce)) return error.InvalidChallenge;

        var report: AttestationReport = .{
            .version = AttestationReport.format_version,
            .state = self.state,
            .boot_slot = boot_slot,
            .hardware_rev = self.info.hardware_rev,
            .security_epoch = security_epoch,
            .attested_at_ms = attested_at_ms,
            .hardware_uid = self.info.hardware_uid,
            .device_pubkey = self.info.device_pubkey,
            .challenge_nonce = challenge.nonce,
            .firmware_sha256 = firmware_sha256,
            .signature = @splat(0),
        };

        var msg_buf: [attest_message_len]u8 = undefined;
        const msg = encodeAttestationMessage(&msg_buf, &report);

        report.signature = ks.signEd25519(caller, handle, msg) catch |err| switch (err) {
            error.AccessDenied, error.PurposeNotAllowed, error.InvalidHandle => return error.AccessDenied,
            else => return error.CryptoFailed,
        };
        self.attestation_count +|= 1;
        return report;
    }

    /// Serializes public device identity and provisioning state with CRC-32.
    /// Private key material is never present in the serialized bytes.
    pub fn serializePublic(self: *const DeviceIdentity, out: []u8) IdentityError![]const u8 {
        if (out.len < serialized_bytes) return error.BufferTooSmall;
        @memcpy(out[0..4], &persist_magic);
        std.mem.writeInt(u16, out[4..6], persist_version, .little);
        out[6] = @backingInt(self.state);
        out[7] = if (self.info.has_factory_cert) 1 else 0;
        std.mem.writeInt(u16, out[8..10], self.info.hardware_rev, .little);
        out[10] = self.info.serial_len;
        out[11] = 0;
        std.mem.writeInt(u32, out[12..16], self.info.batch_code, .little);
        @memcpy(out[16..32], &self.info.hardware_uid);
        @memcpy(out[32..64], &self.info.serial);
        @memcpy(out[64..96], &self.info.device_pubkey);
        @memcpy(out[96..160], &self.info.factory_cert_sig);

        const crc = std.hash.Crc32.hash(out[0..160]);
        std.mem.writeInt(u32, out[160..164], crc, .little);
        return out[0..serialized_bytes];
    }

    /// Loads public identity metadata from NVM, verifying CRC-32 and refusing
    /// any downgrade of `ProvisioningState` (e.g. `production_locked` -> `provisioned`).
    pub fn loadPublicMonotonic(
        self: *DeviceIdentity,
        data: []const u8,
        identity_key_handle: ?keystore.KeyHandle,
    ) IdentityError!void {
        if (data.len != serialized_bytes) return error.CorruptData;
        if (!std.mem.eql(u8, data[0..4], &persist_magic)) return error.CorruptData;
        if (std.mem.readInt(u16, data[4..6], .little) != persist_version) return error.CorruptData;

        const expected_crc = std.mem.readInt(u32, data[160..164], .little);
        if (expected_crc != std.hash.Crc32.hash(data[0..160])) return error.CorruptData;

        const next_state: ProvisioningState = switch (data[6]) {
            0 => .unprovisioned,
            1 => .provisioned,
            2 => .production_locked,
            else => return error.CorruptData,
        };
        if (@backingInt(next_state) < @backingInt(self.state)) {
            return error.InvalidStateTransition;
        }
        const serial_len = data[10];
        if (serial_len > max_serial_len) return error.CorruptData;
        if (next_state != .unprovisioned and serial_len == 0) return error.CorruptData;

        var next_info: DeviceInfo = .{
            .hardware_rev = std.mem.readInt(u16, data[8..10], .little),
            .batch_code = std.mem.readInt(u32, data[12..16], .little),
            .serial_len = serial_len,
            .has_factory_cert = data[7] != 0,
        };
        @memcpy(&next_info.hardware_uid, data[16..32]);
        @memcpy(&next_info.serial, data[32..64]);
        @memcpy(&next_info.device_pubkey, data[64..96]);
        @memcpy(&next_info.factory_cert_sig, data[96..160]);

        self.state = next_state;
        self.info = next_info;
        self.identity_key = identity_key_handle;
    }
};

const attest_message_len: usize = attest_domain.len + 2 + 1 + 1 + 2 + 4 + 8 + hardware_uid_len + 32 + challenge_len + 32;

fn encodeAttestationMessage(buf: *[attest_message_len]u8, r: *const AttestationReport) []const u8 {
    var p: usize = 0;
    @memcpy(buf[p..][0..attest_domain.len], attest_domain);
    p += attest_domain.len;
    std.mem.writeInt(u16, buf[p..][0..2], r.version, .little);
    p += 2;
    buf[p] = @backingInt(r.state);
    p += 1;
    buf[p] = r.boot_slot;
    p += 1;
    std.mem.writeInt(u16, buf[p..][0..2], r.hardware_rev, .little);
    p += 2;
    std.mem.writeInt(u32, buf[p..][0..4], r.security_epoch, .little);
    p += 4;
    std.mem.writeInt(u64, buf[p..][0..8], r.attested_at_ms, .little);
    p += 8;
    @memcpy(buf[p..][0..hardware_uid_len], &r.hardware_uid);
    p += hardware_uid_len;
    @memcpy(buf[p..][0..32], &r.device_pubkey);
    p += 32;
    @memcpy(buf[p..][0..challenge_len], &r.challenge_nonce);
    p += challenge_len;
    @memcpy(buf[p..][0..32], &r.firmware_sha256);
    p += 32;
    std.debug.assert(p == attest_message_len);
    return buf[0..p];
}

fn encodeFactoryCertMessage(
    buf: *[factory_cert_domain.len + hardware_uid_len + 2 + 4 + 1 + max_serial_len + 32]u8,
    info: *const DeviceInfo,
) []const u8 {
    const slen = @min(@as(usize, info.serial_len), max_serial_len);
    var p: usize = 0;
    @memcpy(buf[p..][0..factory_cert_domain.len], factory_cert_domain);
    p += factory_cert_domain.len;
    @memcpy(buf[p..][0..hardware_uid_len], &info.hardware_uid);
    p += hardware_uid_len;
    std.mem.writeInt(u16, buf[p..][0..2], info.hardware_rev, .little);
    p += 2;
    std.mem.writeInt(u32, buf[p..][0..4], info.batch_code, .little);
    p += 4;
    buf[p] = @intCast(slen);
    p += 1;
    @memcpy(buf[p..][0..slen], info.serial[0..slen]);
    p += slen;
    @memcpy(buf[p..][0..32], &info.device_pubkey);
    p += 32;
    return buf[0..p];
}

fn isAllZero(bytes: []const u8) bool {
    var acc: u8 = 0;
    for (bytes) |b| acc |= b;
    return acc == 0;
}

test "device_identity irreversible provisioning FSM and TrustZone non-exportable key isolation" {
    var ks = sec.KeyStore.init();
    const uid: [16]u8 = .{ 0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB, 0xDC, 0xED, 0xFE, 0x0F };
    var dev = sec.DeviceIdentity.init(uid);

    try std.testing.expectEqual(sec.ProvisioningState.unprovisioned, dev.state);
    try std.testing.expect(!dev.isProvisioned());
    try std.testing.expect(!dev.isProductionLocked());

    // FSM transition table strictly forward-only.
    try std.testing.expect(sec.DeviceIdentity.canTransition(.unprovisioned, .provisioned));
    try std.testing.expect(sec.DeviceIdentity.canTransition(.provisioned, .production_locked));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.unprovisioned, .production_locked));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.provisioned, .unprovisioned));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.production_locked, .provisioned));
    try std.testing.expect(!sec.DeviceIdentity.canTransition(.production_locked, .unprovisioned));

    const dev_seed = makeHash(0x33);
    // Non-secure callers cannot provision or lock the device.
    try std.testing.expectError(
        error.AccessDenied,
        dev.provision(&ks, .non_secure, dev_seed, 3, 202601, "RA8E-000042"),
    );
    // Cannot lock before provisioning.
    try std.testing.expectError(error.NotProvisioned, dev.lockProduction(.secure));

    // Provision in secure world.
    const handle = try dev.provision(&ks, .secure, dev_seed, 3, 202601, "RA8E-000042");
    try std.testing.expectEqual(sec.ProvisioningState.provisioned, dev.state);
    try std.testing.expect(dev.isProvisioned());
    try std.testing.expectEqualStrings("RA8E-000042", dev.info.serialSlice());

    // Private key MUST NOT be exportable from either secure or non-secure world.
    var leak_buf: [64]u8 = undefined;
    try std.testing.expectError(error.NonExportable, ks.exportKey(.secure, handle, &leak_buf));
    try std.testing.expectError(error.AccessDenied, ks.exportKey(.non_secure, handle, &leak_buf));

    // Re-provisioning is refused.
    try std.testing.expectError(
        error.AlreadyProvisioned,
        dev.provision(&ks, .secure, makeHash(0x44), 3, 202601, "RA8E-000099"),
    );

    // Bind factory CA certificate while in `.provisioned`.
    const factory_seed = makeHash(0x88);
    const factory_kp = try Ed25519.KeyPair.generateDeterministic(factory_seed);
    const factory_pub = factory_kp.public_key.toBytes();
    const cert_sig = try sec.device_identity.signFactoryCert(factory_seed, &dev.info);

    // Bad cert signature rejected before mutating state.
    var bad_sig = cert_sig;
    bad_sig[0] ^= 0x01;
    try std.testing.expectError(
        error.SignatureInvalid,
        dev.installFactoryCertificate(.secure, factory_pub, bad_sig),
    );
    try std.testing.expect(!dev.info.has_factory_cert);

    // Valid cert signature accepted.
    try dev.installFactoryCertificate(.secure, factory_pub, cert_sig);
    try std.testing.expect(dev.info.has_factory_cert);
    try std.testing.expect(dev.info.verifyFactoryCert(factory_pub));

    // Lock production irreversibly.
    try std.testing.expectError(error.AccessDenied, dev.lockProduction(.non_secure));
    try dev.lockProduction(.secure);
    try std.testing.expectEqual(sec.ProvisioningState.production_locked, dev.state);
    try std.testing.expect(dev.isProductionLocked());

    // Further provisioning, cert edits, or re-locking are permanently blocked.
    try std.testing.expectError(error.ProductionLocked, dev.lockProduction(.secure));
    try std.testing.expectError(
        error.ProductionLocked,
        dev.installFactoryCertificate(.secure, factory_pub, cert_sig),
    );
    try std.testing.expectError(
        error.ProductionLocked,
        dev.provision(&ks, .secure, makeHash(0x55), 4, 202602, "RA8E-BAD"),
    );
}

const sec = @import("root.zig");

fn makeHash(seed: u8) [32]u8 {
    var out: [32]u8 = undefined;
    for (&out, 0..) |*b, i| b.* = seed ^ @as(u8, @truncate((i * 37) + 11));
    return out;
}

test "device_identity Ed25519 attestation challenge/response verifies genuine device, firmware hash, and epoch" {
    var ks = sec.KeyStore.init();
    const uid: [16]u8 = .{ 0xAA, 0xBB, 0xCC, 0xDD, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 };
    var dev = sec.DeviceIdentity.init(uid);

    const dev_seed = makeHash(0x21);
    const factory_seed = makeHash(0x71);
    const factory_pub = (try Ed25519.KeyPair.generateDeterministic(factory_seed)).public_key.toBytes();

    // Unprovisioned device cannot attest.
    const challenge: sec.AttestationChallenge = .{ .nonce = makeHash(0xA1), .requested_at_epoch_s = 1_760_000_000 };
    const fw_hash = makeHash(0xF0);
    try std.testing.expectError(
        error.NotProvisioned,
        dev.attest(&ks, .non_secure, challenge, fw_hash, 5, 0, 12_345),
    );

    _ = try dev.provision(&ks, .secure, dev_seed, 2, 202603, "RA8E-100001");
    const cert_sig = try sec.device_identity.signFactoryCert(factory_seed, &dev.info);
    try dev.installFactoryCertificate(.secure, factory_pub, cert_sig);
    try dev.lockProduction(.secure);

    // Zero challenge nonce is rejected.
    try std.testing.expectError(
        error.InvalidChallenge,
        dev.attest(&ks, .non_secure, .{ .nonce = @splat(0) }, fw_hash, 5, 0, 12_345),
    );

    // Non-secure caller triggers NSC Ed25519 attestation without ever seeing private key bytes.
    const report = try dev.attest(&ks, .non_secure, challenge, fw_hash, 5, 1, 98_765);
    try std.testing.expectEqual(@as(u32, 1), dev.attestation_count);

    // Full verification including factory CA certificate chain.
    try report.verifyWithFactoryCert(&dev.info, factory_pub, challenge.nonce, fw_hash, 5, true);
    const zero_digest: [32]u8 = @splat(0);
    try std.testing.expect(!std.mem.eql(u8, &dev.info.deviceIdDigest(), &zero_digest));

    // Adversarial checks: wrong challenge, tampered firmware hash, stale epoch, tampered signature, wrong CA.
    try std.testing.expectError(
        error.ChallengeMismatch,
        report.verify(makeHash(0xA2), dev.info.device_pubkey, fw_hash, 5, true),
    );
    try std.testing.expectError(
        error.FirmwareHashMismatch,
        report.verify(challenge.nonce, dev.info.device_pubkey, makeHash(0xF1), 5, true),
    );
    try std.testing.expectError(
        error.EpochTooOld,
        report.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 6, true),
    );
    var tampered = report;
    tampered.security_epoch = 99;
    try std.testing.expectError(
        error.SignatureInvalid,
        tampered.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 5, true),
    );
    const wrong_ca_pub = (try Ed25519.KeyPair.generateDeterministic(makeHash(0x99))).public_key.toBytes();
    try std.testing.expectError(
        error.SignatureInvalid,
        report.verifyWithFactoryCert(&dev.info, wrong_ca_pub, challenge.nonce, fw_hash, 5, true),
    );
}

test "device_identity public serialization enforces CRC-32 and blocks provisioning state downgrade" {
    var ks = sec.KeyStore.init();
    const uid: [16]u8 = @splat(0x4E);
    var dev = sec.DeviceIdentity.init(uid);
    const handle = try dev.provision(&ks, .secure, makeHash(0x12), 1, 202604, "RA8E-PERSIST-1");

    var prov_blob: [sec.DeviceIdentity.serialized_bytes]u8 = undefined;
    const prov_bytes = try dev.serializePublic(&prov_blob);

    try dev.lockProduction(.secure);
    var lock_blob: [sec.DeviceIdentity.serialized_bytes]u8 = undefined;
    const lock_bytes = try dev.serializePublic(&lock_blob);

    // Fresh instance restores production_locked cleanly.
    var restored = sec.DeviceIdentity.init(uid);
    try restored.loadPublicMonotonic(lock_bytes, handle);
    try std.testing.expect(restored.isProductionLocked());
    try std.testing.expectEqualStrings("RA8E-PERSIST-1", restored.info.serialSlice());

    // Downgrading production_locked back to provisioned via older NVM blob is refused.
    try std.testing.expectError(
        error.InvalidStateTransition,
        restored.loadPublicMonotonic(prov_bytes, handle),
    );

    // Corrupted CRC rejected.
    var bad_blob = lock_blob;
    bad_blob[50] ^= 0x80;
    var fresh = sec.DeviceIdentity.init(uid);
    try std.testing.expectError(error.CorruptData, fresh.loadPublicMonotonic(&bad_blob, handle));
}

test "device_identity rejects non-production-locked report when require_production_locked is true" {
    var ks = sec.KeyStore.init();
    var dev = sec.DeviceIdentity.init(@splat(0x7A));
    _ = try dev.provision(&ks, .secure, makeHash(0x61), 1, 202605, "RA8E-UNL-1");

    const challenge: sec.AttestationChallenge = .{ .nonce = makeHash(0x62) };
    const fw_hash = makeHash(0x63);
    const report = try dev.attest(&ks, .non_secure, challenge, fw_hash, 2, 0, 500);

    // Passes when production lock is not required, fails when required.
    try report.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 2, false);
    try std.testing.expectError(
        error.NotProductionLocked,
        report.verify(challenge.nonce, dev.info.device_pubkey, fw_hash, 2, true),
    );
}
