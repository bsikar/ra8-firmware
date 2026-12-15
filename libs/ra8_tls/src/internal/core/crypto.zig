//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified freestanding crypto provider trait and `std.crypto` software backend.
//! Zero heap allocation, constant-time comparisons, and volatile key zeroization.

const std = @import("std");
const crypto = std.crypto;

pub const CryptoError = error{
    AuthenticationFailed,
    InvalidKey,
    InvalidSignature,
    InvalidPoint,
    IdentityElement,
    OutputTooSmall,
    HardwareError,
    NotSupported,
    EntropyUnavailable,
};

/// Mirrors `ra8_rsip_backend_t` in `libs/ra8_hal/inc/ra8_rsip_core.h`.
pub const BackendKind = enum(u8) {
    unsupported = 0,
    software = 1,
    hardware = 2,
};

/// Operation classes aligned with `ra8_rsip_op_t` plus TLS/RoT extensions.
pub const OpKind = enum(u8) {
    trng = 0,
    sha256 = 1,
    aes = 2,
    ecdsa = 3,
    chacha20_poly1305 = 4,
    ed25519 = 5,
    hkdf = 6,
    sha384 = 7,
    x25519 = 8,
};

pub const HashAlg = enum(u8) {
    sha256 = 0,
    sha384 = 1,

    pub fn digestLen(self: HashAlg) usize {
        return switch (self) {
            .sha256 => 32,
            .sha384 => 48,
        };
    }
};

pub const AeadAlg = enum(u8) {
    aes_128_gcm = 0,
    aes_256_gcm = 1,
    chacha20_poly1305 = 2,

    pub fn keyLen(self: AeadAlg) usize {
        return switch (self) {
            .aes_128_gcm => 16,
            .aes_256_gcm => 32,
            .chacha20_poly1305 => 32,
        };
    }

    pub const iv_len: usize = 12;
    pub const tag_len: usize = 16;
};

/// Volatile zeroization preventing dead-store elimination on secret buffers.
pub fn secureZero(buf: []u8) void {
    crypto.secureZero(u8, buf);
}

/// Constant-time equality over equal-length byte slices.
pub fn constantTimeEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var diff: u8 = 0;
    for (a, b) |x, y| {
        diff |= x ^ y;
    }
    return diff == 0;
}

/// Freestanding deterministic CSPRNG backed by ChaCha20-IETF keystream.
/// Used for reproducible unit/handshake tests and as a TRNG-seeded DRBG.
pub const DeterministicRng = struct {
    key: [32]u8,
    counter: u64 = 0,

    pub fn init(seed: [32]u8) DeterministicRng {
        return .{ .key = seed, .counter = 0 };
    }

    pub fn reseed(self: *DeterministicRng, entropy: []const u8) void {
        var h = crypto.hash.sha2.Sha256.init(.{});
        h.update(&self.key);
        h.update(entropy);
        h.final(&self.key);
        self.counter = 0;
    }

    pub fn fill(self: *DeterministicRng, out: []u8) void {
        var nonce: [12]u8 = @splat(0);
        std.mem.writeInt(u64, nonce[4..12], self.counter, .little);
        self.counter +%= 1;
        @memset(out, 0);
        crypto.stream.chacha.ChaCha20IETF.xor(out, out, 0, self.key, nonce);
    }

    pub fn deinit(self: *DeterministicRng) void {
        secureZero(&self.key);
        self.counter = 0;
    }
};

/// Incremental hash state supporting both SHA-256 and SHA-384 without heap allocation.
pub const Hasher = union(HashAlg) {
    sha256: crypto.hash.sha2.Sha256,
    sha384: crypto.hash.sha2.Sha384,

    pub const max_digest_len: usize = 48;

    pub fn init(alg: HashAlg) Hasher {
        return switch (alg) {
            .sha256 => .{ .sha256 = crypto.hash.sha2.Sha256.init(.{}) },
            .sha384 => .{ .sha384 = crypto.hash.sha2.Sha384.init(.{}) },
        };
    }

    pub fn update(self: *Hasher, data: []const u8) void {
        switch (self.*) {
            .sha256 => |*h| h.update(data),
            .sha384 => |*h| h.update(data),
        }
    }

    /// Snapshot current digest without mutating the running transcript state.
    pub fn peekDigest(self: *const Hasher, out: *[max_digest_len]u8) []u8 {
        switch (self.*) {
            .sha256 => |h| {
                var copy = h;
                copy.final(out[0..32]);
                return out[0..32];
            },
            .sha384 => |h| {
                var copy = h;
                copy.final(out[0..48]);
                return out[0..48];
            },
        }
    }

    pub fn digestLen(self: Hasher) usize {
        return switch (self) {
            .sha256 => 32,
            .sha384 => 48,
        };
    }
};

/// Freestanding `std.crypto` software provider.
pub const SoftwareProvider = struct {
    rng: ?*DeterministicRng = null,

    pub fn init(rng: ?*DeterministicRng) SoftwareProvider {
        return .{ .rng = rng };
    }

    pub fn backendFor(_: *const SoftwareProvider, _: OpKind) BackendKind {
        return .software;
    }

    pub fn fillRandom(self: *SoftwareProvider, out: []u8) CryptoError!void {
        const r = self.rng orelse return CryptoError.EntropyUnavailable;
        r.fill(out);
    }

    pub fn sha256(_: *SoftwareProvider, data: []const u8, out: *[32]u8) CryptoError!void {
        crypto.hash.sha2.Sha256.hash(data, out, .{});
    }

    pub fn sha384(_: *SoftwareProvider, data: []const u8, out: *[48]u8) CryptoError!void {
        crypto.hash.sha2.Sha384.hash(data, out, .{});
    }

    pub fn hmacSha256(_: *SoftwareProvider, key: []const u8, data: []const u8, out: *[32]u8) CryptoError!void {
        crypto.auth.hmac.sha2.HmacSha256.create(out, data, key);
    }

    pub fn hmacSha384(_: *SoftwareProvider, key: []const u8, data: []const u8, out: *[48]u8) CryptoError!void {
        crypto.auth.hmac.sha2.HmacSha384.create(out, data, key);
    }

    pub fn hkdfExtractSha256(_: *SoftwareProvider, salt: []const u8, ikm: []const u8, out: *[32]u8) CryptoError!void {
        out.* = crypto.kdf.hkdf.HkdfSha256.extract(salt, ikm);
    }

    pub fn hkdfExpandSha256(_: *SoftwareProvider, prk: [32]u8, info: []const u8, out: []u8) CryptoError!void {
        if (out.len > 255 * 32) return CryptoError.OutputTooSmall;
        crypto.kdf.hkdf.HkdfSha256.expand(out, info, prk);
    }

    const HkdfSha384 = crypto.kdf.hkdf.Hkdf(crypto.auth.hmac.sha2.HmacSha384);

    pub fn hkdfExtractSha384(_: *SoftwareProvider, salt: []const u8, ikm: []const u8, out: *[48]u8) CryptoError!void {
        out.* = HkdfSha384.extract(salt, ikm);
    }

    pub fn hkdfExpandSha384(_: *SoftwareProvider, prk: [48]u8, info: []const u8, out: []u8) CryptoError!void {
        if (out.len > 255 * 48) return CryptoError.OutputTooSmall;
        HkdfSha384.expand(out, info, prk);
    }

    pub fn aes128GcmEncrypt(
        _: *SoftwareProvider,
        key: [16]u8,
        nonce: [12]u8,
        aad: []const u8,
        pt: []const u8,
        ct: []u8,
        tag: *[16]u8,
    ) CryptoError!void {
        if (ct.len < pt.len) return CryptoError.OutputTooSmall;
        crypto.aead.aes_gcm.Aes128Gcm.encrypt(ct[0..pt.len], tag, pt, aad, nonce, key);
    }

    pub fn aes128GcmDecrypt(
        _: *SoftwareProvider,
        key: [16]u8,
        nonce: [12]u8,
        aad: []const u8,
        ct: []const u8,
        tag: [16]u8,
        pt: []u8,
    ) CryptoError!void {
        if (pt.len < ct.len) return CryptoError.OutputTooSmall;
        crypto.aead.aes_gcm.Aes128Gcm.decrypt(pt[0..ct.len], ct, tag, aad, nonce, key) catch {
            secureZero(pt[0..ct.len]);
            return CryptoError.AuthenticationFailed;
        };
    }

    pub fn aes256GcmEncrypt(
        _: *SoftwareProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        pt: []const u8,
        ct: []u8,
        tag: *[16]u8,
    ) CryptoError!void {
        if (ct.len < pt.len) return CryptoError.OutputTooSmall;
        crypto.aead.aes_gcm.Aes256Gcm.encrypt(ct[0..pt.len], tag, pt, aad, nonce, key);
    }

    pub fn aes256GcmDecrypt(
        _: *SoftwareProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        ct: []const u8,
        tag: [16]u8,
        pt: []u8,
    ) CryptoError!void {
        if (pt.len < ct.len) return CryptoError.OutputTooSmall;
        crypto.aead.aes_gcm.Aes256Gcm.decrypt(pt[0..ct.len], ct, tag, aad, nonce, key) catch {
            secureZero(pt[0..ct.len]);
            return CryptoError.AuthenticationFailed;
        };
    }

    pub fn chacha20Poly1305Encrypt(
        _: *SoftwareProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        pt: []const u8,
        ct: []u8,
        tag: *[16]u8,
    ) CryptoError!void {
        if (ct.len < pt.len) return CryptoError.OutputTooSmall;
        crypto.aead.chacha_poly.ChaCha20Poly1305.encrypt(ct[0..pt.len], tag, pt, aad, nonce, key);
    }

    pub fn chacha20Poly1305Decrypt(
        _: *SoftwareProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        ct: []const u8,
        tag: [16]u8,
        pt: []u8,
    ) CryptoError!void {
        if (pt.len < ct.len) return CryptoError.OutputTooSmall;
        crypto.aead.chacha_poly.ChaCha20Poly1305.decrypt(pt[0..ct.len], ct, tag, aad, nonce, key) catch {
            secureZero(pt[0..ct.len]);
            return CryptoError.AuthenticationFailed;
        };
    }

    /// AES-128-CTR (big-endian counter, used by RA8 encrypted DFU envelopes).
    pub fn aes128Ctr(
        _: *SoftwareProvider,
        key: [16]u8,
        iv: [16]u8,
        input: []const u8,
        out: []u8,
    ) CryptoError!void {
        if (out.len < input.len) return CryptoError.OutputTooSmall;
        const ctx = crypto.core.aes.Aes128.initEnc(key);
        crypto.core.modes.ctr(@TypeOf(ctx), ctx, out[0..input.len], input, iv, .big);
    }

    pub fn x25519Keypair(self: *SoftwareProvider, out_sk: *[32]u8, out_pk: *[32]u8) CryptoError!void {
        var seed: [32]u8 = undefined;
        defer secureZero(&seed);
        try self.fillRandom(&seed);
        const kp = crypto.dh.X25519.KeyPair.generateDeterministic(seed);
        out_sk.* = kp.secret_key;
        out_pk.* = kp.public_key;
    }

    pub fn x25519Shared(_: *SoftwareProvider, sk: [32]u8, peer_pk: [32]u8, out: *[32]u8) CryptoError!void {
        out.* = crypto.dh.X25519.scalarmult(sk, peer_pk) catch return CryptoError.IdentityElement;
    }

    pub fn p256Keypair(self: *SoftwareProvider, out_sk: *[32]u8, out_pk_sec1: *[65]u8) CryptoError!void {
        var seed: [32]u8 = undefined;
        defer secureZero(&seed);
        try self.fillRandom(&seed);
        const kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(seed) catch
            return CryptoError.InvalidKey;
        out_sk.* = kp.secret_key.toBytes();
        out_pk_sec1.* = kp.public_key.toUncompressedSec1();
    }

    pub fn p256Ecdh(_: *SoftwareProvider, sk: [32]u8, peer_pk_sec1: []const u8, out_x: *[32]u8) CryptoError!void {
        const peer = crypto.ecc.P256.fromSec1(peer_pk_sec1) catch return CryptoError.InvalidPoint;
        peer.rejectIdentity() catch return CryptoError.IdentityElement;
        const shared = peer.mul(sk, .big) catch return CryptoError.IdentityElement;
        out_x.* = shared.affineCoordinates().x.toBytes(.big);
    }

    pub fn ecdsaP256Sign(_: *SoftwareProvider, sk: [32]u8, msg: []const u8, out_raw_sig: *[64]u8) CryptoError!void {
        const secret = crypto.sign.ecdsa.EcdsaP256Sha256.SecretKey.fromBytes(sk) catch return CryptoError.InvalidKey;
        const kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.fromSecretKey(secret) catch return CryptoError.InvalidKey;
        const sig = kp.sign(msg, null) catch return CryptoError.InvalidSignature;
        out_raw_sig.* = sig.toBytes();
    }

    pub fn ecdsaP256SignPrehashed(_: *SoftwareProvider, sk: [32]u8, digest: [32]u8, out_raw_sig: *[64]u8) CryptoError!void {
        const secret = crypto.sign.ecdsa.EcdsaP256Sha256.SecretKey.fromBytes(sk) catch return CryptoError.InvalidKey;
        const kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.fromSecretKey(secret) catch return CryptoError.InvalidKey;
        const sig = kp.signPrehashed(digest, null) catch return CryptoError.InvalidSignature;
        out_raw_sig.* = sig.toBytes();
    }

    pub fn ecdsaP256SignDer(
        _: *SoftwareProvider,
        sk: [32]u8,
        msg: []const u8,
        out_buf: *[72]u8,
    ) CryptoError![]u8 {
        const secret = crypto.sign.ecdsa.EcdsaP256Sha256.SecretKey.fromBytes(sk) catch return CryptoError.InvalidKey;
        const kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.fromSecretKey(secret) catch return CryptoError.InvalidKey;
        const sig = kp.sign(msg, null) catch return CryptoError.InvalidSignature;
        return sig.toDer(out_buf);
    }

    pub fn ecdsaP256Verify(
        _: *SoftwareProvider,
        pk_sec1: []const u8,
        msg: []const u8,
        raw_sig: [64]u8,
    ) CryptoError!void {
        const pk = crypto.sign.ecdsa.EcdsaP256Sha256.PublicKey.fromSec1(pk_sec1) catch return CryptoError.InvalidKey;
        const sig = crypto.sign.ecdsa.EcdsaP256Sha256.Signature.fromBytes(raw_sig);
        sig.verify(msg, pk) catch return CryptoError.InvalidSignature;
    }

    pub fn ecdsaP256VerifyPrehashed(
        _: *SoftwareProvider,
        pk_sec1: []const u8,
        digest: [32]u8,
        raw_sig: [64]u8,
    ) CryptoError!void {
        const pk = crypto.sign.ecdsa.EcdsaP256Sha256.PublicKey.fromSec1(pk_sec1) catch return CryptoError.InvalidKey;
        const sig = crypto.sign.ecdsa.EcdsaP256Sha256.Signature.fromBytes(raw_sig);
        sig.verifyPrehashed(digest, pk) catch return CryptoError.InvalidSignature;
    }

    pub fn ecdsaP256VerifyDer(
        _: *SoftwareProvider,
        pk_sec1: []const u8,
        msg: []const u8,
        der_sig: []const u8,
    ) CryptoError!void {
        const pk = crypto.sign.ecdsa.EcdsaP256Sha256.PublicKey.fromSec1(pk_sec1) catch return CryptoError.InvalidKey;
        const sig = crypto.sign.ecdsa.EcdsaP256Sha256.Signature.fromDer(der_sig) catch return CryptoError.InvalidSignature;
        sig.verify(msg, pk) catch return CryptoError.InvalidSignature;
    }

    pub fn ed25519Keypair(self: *SoftwareProvider, out_seed: *[32]u8, out_pk: *[32]u8) CryptoError!void {
        try self.fillRandom(out_seed);
        const kp = crypto.sign.Ed25519.KeyPair.generateDeterministic(out_seed.*) catch
            return CryptoError.InvalidKey;
        out_pk.* = kp.public_key.toBytes();
    }

    pub fn ed25519Sign(_: *SoftwareProvider, seed: [32]u8, msg: []const u8, out_sig: *[64]u8) CryptoError!void {
        const kp = crypto.sign.Ed25519.KeyPair.generateDeterministic(seed) catch return CryptoError.InvalidKey;
        const sig = kp.sign(msg, null) catch return CryptoError.InvalidSignature;
        out_sig.* = sig.toBytes();
    }

    pub fn ed25519Verify(_: *SoftwareProvider, pk_bytes: [32]u8, msg: []const u8, sig_bytes: [64]u8) CryptoError!void {
        const pk = crypto.sign.Ed25519.PublicKey.fromBytes(pk_bytes) catch return CryptoError.InvalidKey;
        const sig = crypto.sign.Ed25519.Signature.fromBytes(sig_bytes);
        sig.verifyStrict(msg, pk) catch return CryptoError.InvalidSignature;
    }
};

/// Unified AEAD dispatch over any conforming CryptoProvider.
pub fn aeadEncrypt(
    provider: anytype,
    alg: AeadAlg,
    key: []const u8,
    nonce: [12]u8,
    aad: []const u8,
    pt: []const u8,
    ct: []u8,
    tag: *[16]u8,
) CryptoError!void {
    switch (alg) {
        .aes_128_gcm => {
            if (key.len != 16) return CryptoError.InvalidKey;
            try provider.aes128GcmEncrypt(key[0..16].*, nonce, aad, pt, ct, tag);
        },
        .aes_256_gcm => {
            if (key.len != 32) return CryptoError.InvalidKey;
            try provider.aes256GcmEncrypt(key[0..32].*, nonce, aad, pt, ct, tag);
        },
        .chacha20_poly1305 => {
            if (key.len != 32) return CryptoError.InvalidKey;
            try provider.chacha20Poly1305Encrypt(key[0..32].*, nonce, aad, pt, ct, tag);
        },
    }
}

pub fn aeadDecrypt(
    provider: anytype,
    alg: AeadAlg,
    key: []const u8,
    nonce: [12]u8,
    aad: []const u8,
    ct: []const u8,
    tag: [16]u8,
    pt: []u8,
) CryptoError!void {
    switch (alg) {
        .aes_128_gcm => {
            if (key.len != 16) return CryptoError.InvalidKey;
            try provider.aes128GcmDecrypt(key[0..16].*, nonce, aad, ct, tag, pt);
        },
        .aes_256_gcm => {
            if (key.len != 32) return CryptoError.InvalidKey;
            try provider.aes256GcmDecrypt(key[0..32].*, nonce, aad, ct, tag, pt);
        },
        .chacha20_poly1305 => {
            if (key.len != 32) return CryptoError.InvalidKey;
            try provider.chacha20Poly1305Decrypt(key[0..32].*, nonce, aad, ct, tag, pt);
        },
    }
}

/// Compile-time check that `Provider` satisfies the unified crypto provider trait.
pub fn assertCryptoProvider(comptime Provider: type) void {
    const required = [_][]const u8{
        "backendFor",
        "fillRandom",
        "sha256",
        "sha384",
        "hmacSha256",
        "hmacSha384",
        "hkdfExtractSha256",
        "hkdfExpandSha256",
        "hkdfExtractSha384",
        "hkdfExpandSha384",
        "aes128GcmEncrypt",
        "aes128GcmDecrypt",
        "aes256GcmEncrypt",
        "aes256GcmDecrypt",
        "chacha20Poly1305Encrypt",
        "chacha20Poly1305Decrypt",
        "x25519Keypair",
        "x25519Shared",
        "p256Keypair",
        "p256Ecdh",
        "ecdsaP256Sign",
        "ecdsaP256SignDer",
        "ecdsaP256Verify",
        "ecdsaP256VerifyPrehashed",
        "ecdsaP256VerifyDer",
        "ed25519Keypair",
        "ed25519Sign",
        "ed25519Verify",
    };
    inline for (required) |name| {
        if (!@hasDecl(Provider, name)) {
            @compileError("CryptoProvider missing required method: " ++ name);
        }
    }
}

comptime {
    assertCryptoProvider(SoftwareProvider);
}
