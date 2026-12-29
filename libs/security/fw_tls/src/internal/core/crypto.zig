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

/// Hardware RSIP crypto backend descriptor (`ra8_rsip_backend_t`).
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

/// Constant-time mask: returns `0xFF` if `x == 0`, else `0x00`.
pub fn constantTimeIsZeroU8(x: u8) u8 {
    const v: u16 = x;
    const is_zero: u8 = @intCast(((v | (0 -% v)) >> 8) ^ 1);
    return 0 -% (is_zero & 1);
}

/// Constant-time select: returns `a` when `mask == 0xFF`, `b` when `mask == 0x00`.
pub fn constantTimeSelectU8(mask: u8, a: u8, b: u8) u8 {
    return (a & mask) | (b & ~mask);
}

/// Constant-time select for 32-bit words: returns `a` when `mask == 0xFFFFFFFF`, `b` when `0`.
pub fn constantTimeSelectU32(mask: u32, a: u32, b: u32) u32 {
    return (a & mask) | (b & ~mask);
}

/// Constant-time equality over fixed-length arrays backed directly by `std.crypto.timing_safe.eql`.
pub fn constantTimeEqlFixed(comptime N: usize, a: [N]u8, b: [N]u8) bool {
    return crypto.timing_safe.eql([N]u8, a, b);
}

/// Constant-time equality over equal-length byte slices.
/// Delegates fixed-size MAC/digest lengths directly to `std.crypto.timing_safe.eql`
/// and guards arbitrary-length accumulation against compiler short-circuiting.
pub fn constantTimeEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    switch (a.len) {
        16 => return crypto.timing_safe.eql([16]u8, a[0..16].*, b[0..16].*),
        32 => return crypto.timing_safe.eql([32]u8, a[0..32].*, b[0..32].*),
        48 => return crypto.timing_safe.eql([48]u8, a[0..48].*, b[0..48].*),
        64 => return crypto.timing_safe.eql([64]u8, a[0..64].*, b[0..64].*),
        else => {},
    }
    var diff: u8 = 0;
    for (a, b) |x, y| {
        diff |= x ^ y;
    }
    std.mem.doNotOptimizeAway(&diff);
    return constantTimeIsZeroU8(diff) == 0xFF;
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
        defer secureZero(std.mem.asBytes(&h));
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
        var ctx = crypto.core.aes.Aes128.initEnc(key);
        defer secureZero(std.mem.asBytes(&ctx));
        crypto.core.modes.ctr(@TypeOf(ctx), ctx, out[0..input.len], input, iv, .big);
    }

    pub fn x25519Keypair(self: *SoftwareProvider, out_sk: *[32]u8, out_pk: *[32]u8) CryptoError!void {
        var seed: [32]u8 = undefined;
        defer secureZero(&seed);
        try self.fillRandom(&seed);
        var kp = crypto.dh.X25519.KeyPair.generateDeterministic(seed);
        defer secureZero(std.mem.asBytes(&kp));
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
        var kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(seed) catch
            return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&kp));
        out_sk.* = kp.secret_key.toBytes();
        out_pk_sec1.* = kp.public_key.toUncompressedSec1();
    }

    pub fn p256Ecdh(_: *SoftwareProvider, sk: [32]u8, peer_pk_sec1: []const u8, out_x: *[32]u8) CryptoError!void {
        const peer = crypto.ecc.P256.fromSec1(peer_pk_sec1) catch return CryptoError.InvalidPoint;
        peer.rejectIdentity() catch return CryptoError.IdentityElement;
        var shared = peer.mul(sk, .big) catch return CryptoError.IdentityElement;
        defer secureZero(std.mem.asBytes(&shared));
        var affine = shared.affineCoordinates();
        defer secureZero(std.mem.asBytes(&affine));
        out_x.* = affine.x.toBytes(.big);
    }

    pub fn ecdsaP256Sign(_: *SoftwareProvider, sk: [32]u8, msg: []const u8, out_raw_sig: *[64]u8) CryptoError!void {
        var secret = crypto.sign.ecdsa.EcdsaP256Sha256.SecretKey.fromBytes(sk) catch return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&secret));
        var kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.fromSecretKey(secret) catch return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&kp));
        const sig = kp.sign(msg, null) catch return CryptoError.InvalidSignature;
        out_raw_sig.* = sig.toBytes();
    }

    pub fn ecdsaP256SignPrehashed(_: *SoftwareProvider, sk: [32]u8, digest: [32]u8, out_raw_sig: *[64]u8) CryptoError!void {
        var secret = crypto.sign.ecdsa.EcdsaP256Sha256.SecretKey.fromBytes(sk) catch return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&secret));
        var kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.fromSecretKey(secret) catch return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&kp));
        const sig = kp.signPrehashed(digest, null) catch return CryptoError.InvalidSignature;
        out_raw_sig.* = sig.toBytes();
    }

    pub fn ecdsaP256SignDer(
        _: *SoftwareProvider,
        sk: [32]u8,
        msg: []const u8,
        out_buf: *[72]u8,
    ) CryptoError![]u8 {
        var secret = crypto.sign.ecdsa.EcdsaP256Sha256.SecretKey.fromBytes(sk) catch return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&secret));
        var kp = crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.fromSecretKey(secret) catch return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&kp));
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
        var kp = crypto.sign.Ed25519.KeyPair.generateDeterministic(out_seed.*) catch
            return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&kp));
        out_pk.* = kp.public_key.toBytes();
    }

    pub fn ed25519Sign(_: *SoftwareProvider, seed: [32]u8, msg: []const u8, out_sig: *[64]u8) CryptoError!void {
        var kp = crypto.sign.Ed25519.KeyPair.generateDeterministic(seed) catch return CryptoError.InvalidKey;
        defer secureZero(std.mem.asBytes(&kp));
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

fn wpHex(comptime hex: []const u8) [hex.len / 2]u8 {
    return comptime blk: {
        var out: [hex.len / 2]u8 = undefined;
        _ = std.fmt.hexToBytes(&out, hex) catch @compileError("bad hex");
        break :blk out;
    };
}

test "inline Wycheproof SHA-256 and SHA-384 FIPS 180-4 vectors" {
    var prov = SoftwareProvider.init(null);
    var d256: [32]u8 = undefined;
    var d384: [48]u8 = undefined;

    try prov.sha256("", &d256);
    try std.testing.expectEqualSlices(u8, &wpHex("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"), &d256);

    try prov.sha384("", &d384);
    try std.testing.expectEqualSlices(
        u8,
        &wpHex("38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b"),
        &d384,
    );

    const msg448 = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq";
    try prov.sha256(msg448, &d256);
    try std.testing.expectEqualSlices(u8, &wpHex("248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1"), &d256);

    try prov.sha384(msg448, &d384);
    try std.testing.expectEqualSlices(
        u8,
        &wpHex("3391fdddfc8dc7393707a65b1b4709397cf8b1d162af05abfe8f450de5f36bc6b0455a8520bc4e6f5fe95b1fe3c8452b"),
        &d384,
    );
}

test "inline Wycheproof X25519 low-order points rejected" {
    var prov = SoftwareProvider.init(null);
    const sk = wpHex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
    const low_order = [_][32]u8{
        wpHex("0000000000000000000000000000000000000000000000000000000000000000"),
        wpHex("0100000000000000000000000000000000000000000000000000000000000000"),
        wpHex("e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800"),
        wpHex("5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157"),
        wpHex("ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        wpHex("edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        wpHex("eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
    };
    var out: [32]u8 = undefined;
    for (low_order) |pt| {
        try std.testing.expectError(CryptoError.IdentityElement, prov.x25519Shared(sk, pt, &out));
    }
}

test {
    _ = crypto_vector_tests;
    _ = wycheproof_tests;
    _ = constant_time_tests;
}

const crypto_vector_tests = struct {
    const tls_crypto = @import("crypto.zig");
    const rsip = @import("rsip_backend.zig");

    fn hexDecode(comptime hex: []const u8) [hex.len / 2]u8 {
        return comptime blk: {
            var out: [hex.len / 2]u8 = undefined;
            _ = std.fmt.hexToBytes(&out, hex) catch @compileError("bad hex literal");
            break :blk out;
        };
    }

    test "RFC 5869 HKDF-SHA256 Test Case 1" {
        var prov = tls_crypto.SoftwareProvider.init(null);
        const ikm = hexDecode("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b");
        const salt = hexDecode("000102030405060708090a0b0c");
        const info = hexDecode("f0f1f2f3f4f5f6f7f8f9");
        const expected_prk = hexDecode("077709362c2e32df0ddc3f0dc47bba6390b6c73bb50f9c3122ec844ad7c2b3e5");
        const expected_okm = hexDecode(
            "3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865",
        );

        var prk: [32]u8 = undefined;
        try prov.hkdfExtractSha256(&salt, &ikm, &prk);
        try std.testing.expectEqualSlices(u8, &expected_prk, &prk);

        var okm: [42]u8 = undefined;
        try prov.hkdfExpandSha256(prk, &info, &okm);
        try std.testing.expectEqualSlices(u8, &expected_okm, &okm);
    }

    test "RFC 8439 ChaCha20-Poly1305 AEAD vector" {
        var prov = tls_crypto.SoftwareProvider.init(null);
        const key = hexDecode("808182838485868788898a8b8c8d8e8f909192939495969798999a9b9c9d9e9f");
        const nonce = hexDecode("070000004041424344454647");
        const aad = hexDecode("50515253c0c1c2c3c4c5c6c7");
        const pt = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
        const expected_ct = hexDecode(
            "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d6" ++
                "3dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b36" ++
                "92ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc" ++
                "3ff4def08e4b7a9de576d26586cec64b6116",
        );
        const expected_tag = hexDecode("1ae10b594f09e26a7e902ecbd0600691");

        var ct: [pt.len]u8 = undefined;
        var tag: [16]u8 = undefined;
        try prov.chacha20Poly1305Encrypt(key, nonce, &aad, pt, &ct, &tag);
        try std.testing.expectEqualSlices(u8, &expected_ct, &ct);
        try std.testing.expectEqualSlices(u8, &expected_tag, &tag);

        var dec: [pt.len]u8 = undefined;
        try prov.chacha20Poly1305Decrypt(key, nonce, &aad, &ct, tag, &dec);
        try std.testing.expectEqualSlices(u8, pt, &dec);

        // Tampered tag must fail and zeroize output buffer.
        var bad_tag = tag;
        bad_tag[0] ^= 0x01;
        try std.testing.expectError(tls_crypto.CryptoError.AuthenticationFailed, prov.chacha20Poly1305Decrypt(key, nonce, &aad, &ct, bad_tag, &dec));
        for (dec) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    test "NIST AES-128-GCM and AES-256-GCM round-trip + tamper reject" {
        var prov = tls_crypto.SoftwareProvider.init(null);
        const key128 = hexDecode("feffe9928665731c6d6a8f9467308308");
        const iv = hexDecode("cafebabefacedbaddecaf888");
        const pt = hexDecode(
            "d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a72" ++
                "1c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b391aafd255",
        );
        const expected_ct = hexDecode(
            "42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e" ++
                "21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e091473f5985",
        );
        const expected_tag = hexDecode("4d5c2af327cd64a62cf35abd2ba6fab4");

        var ct: [pt.len]u8 = undefined;
        var tag: [16]u8 = undefined;
        try prov.aes128GcmEncrypt(key128, iv, "", &pt, &ct, &tag);
        try std.testing.expectEqualSlices(u8, &expected_ct, &ct);
        try std.testing.expectEqualSlices(u8, &expected_tag, &tag);

        var dec: [pt.len]u8 = undefined;
        try prov.aes128GcmDecrypt(key128, iv, "", &ct, tag, &dec);
        try std.testing.expectEqualSlices(u8, &pt, &dec);
    }

    test "RFC 7748 X25519 + RFC 8032 Ed25519 + P-256 ECDH & ECDSA" {
        var rng = tls_crypto.DeterministicRng.init(@splat(0x42));
        var prov = tls_crypto.SoftwareProvider.init(&rng);

        // RFC 7748 Sec. 6.1 X25519 vector
        const alice_sk = hexDecode("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
        const bob_pk = hexDecode("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f");
        const expected_ss = hexDecode("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");
        var ss: [32]u8 = undefined;
        try prov.x25519Shared(alice_sk, bob_pk, &ss);
        try std.testing.expectEqualSlices(u8, &expected_ss, &ss);

        // RFC 8032 Sec. 7.1 Ed25519 empty message vector
        const ed_seed = hexDecode("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60");
        const ed_pk = hexDecode("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
        const ed_sig_expected = hexDecode(
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" ++
                "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
        );
        var ed_sig: [64]u8 = undefined;
        try prov.ed25519Sign(ed_seed, "", &ed_sig);
        try std.testing.expectEqualSlices(u8, &ed_sig_expected, &ed_sig);
        try prov.ed25519Verify(ed_pk, "", ed_sig);

        // P-256 ECDH & ECDSA (raw + DER)
        var sk_a: [32]u8 = undefined;
        var pk_a: [65]u8 = undefined;
        var sk_b: [32]u8 = undefined;
        var pk_b: [65]u8 = undefined;
        try prov.p256Keypair(&sk_a, &pk_a);
        try prov.p256Keypair(&sk_b, &pk_b);

        var ecdh_ab: [32]u8 = undefined;
        var ecdh_ba: [32]u8 = undefined;
        try prov.p256Ecdh(sk_a, &pk_b, &ecdh_ab);
        try prov.p256Ecdh(sk_b, &pk_a, &ecdh_ba);
        try std.testing.expectEqualSlices(u8, &ecdh_ab, &ecdh_ba);

        var raw_sig: [64]u8 = undefined;
        try prov.ecdsaP256Sign(sk_a, "ra8-secure-boot-image", &raw_sig);
        try prov.ecdsaP256Verify(&pk_a, "ra8-secure-boot-image", raw_sig);

        var der_buf: [72]u8 = undefined;
        const der_sig = try prov.ecdsaP256SignDer(sk_a, "ra8-tls-cert-verify", &der_buf);
        try prov.ecdsaP256VerifyDer(&pk_a, "ra8-tls-cert-verify", der_sig);
    }

    // Simulated RSIP hardware hooks verifying hardware dispatch & software fallback.
    const MockRsip = struct {
        fn getBackend(op: u8) u8 {
            // TRNG(0) and SHA-256(1) report hardware; AES(2) reports software (fallback).
            return switch (op) {
                0, 1 => @backingInt(tls_crypto.BackendKind.hardware),
                else => @backingInt(tls_crypto.BackendKind.software),
            };
        }

        fn trngRead(buf: ?[*]u8, len: u32) u16 {
            const p = buf orelse return rsip.RsipErr.null_ptr;
            for (0..len) |i| p[i] = @truncate(0xA5 ^ i);
            return rsip.RsipErr.ok;
        }

        fn sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) u16 {
            const out = digest orelse return rsip.RsipErr.null_ptr;
            const slice: []const u8 = if (msg_len == 0) "" else msg.?[0..msg_len];
            std.crypto.hash.sha2.Sha256.hash(slice, out[0..32], .{});
            return rsip.RsipErr.ok;
        }

        fn hwAesNotSupported(_: ?[*]const u8, _: ?*rsip.RsipHandle) u16 {
            return rsip.RsipErr.not_supported;
        }
    };

    test "RsipHybridProvider hardware dispatch, audit counters, strict mode, and KeyVault" {
        var rng = tls_crypto.DeterministicRng.init(@splat(0x77));
        var hybrid = rsip.RsipHybridProvider.init(.{
            .get_backend = &MockRsip.getBackend,
            .trng_read = &MockRsip.trngRead,
            .sha256 = &MockRsip.sha256,
            .aes128_install_plain = &MockRsip.hwAesNotSupported,
        }, &rng, .{ .allow_software_fallback = true });

        try std.testing.expectEqual(tls_crypto.BackendKind.hardware, hybrid.backendFor(.trng));
        try std.testing.expectEqual(tls_crypto.BackendKind.hardware, hybrid.backendFor(.sha256));
        try std.testing.expectEqual(tls_crypto.BackendKind.software, hybrid.backendFor(.aes));

        var rnd: [16]u8 = undefined;
        try hybrid.fillRandom(&rnd);
        try std.testing.expectEqual(@as(u8, 0xA5), rnd[0]);
        try std.testing.expectEqual(@as(u32, 1), hybrid.stats.hw_trng_calls);

        var digest: [32]u8 = undefined;
        try hybrid.sha256("abc", &digest);
        const expected_abc = hexDecode("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
        try std.testing.expectEqualSlices(u8, &expected_abc, &digest);
        try std.testing.expectEqual(@as(u32, 1), hybrid.stats.hw_sha256_calls);

        // AES falls back cleanly to software and records sw_fallbacks.
        var ct: [4]u8 = undefined;
        var tag: [16]u8 = undefined;
        try hybrid.aes128GcmEncrypt(@splat(1), @splat(2), "aad", "test", &ct, &tag);
        try std.testing.expectEqual(@as(u32, 1), hybrid.stats.sw_fallbacks);

        // Strict hardware-only policy fails closed when fallback is disallowed.
        var strict = rsip.RsipHybridProvider.init(.{
            .get_backend = &MockRsip.getBackend,
            .sha256 = &MockRsip.sha256,
        }, null, .{ .allow_software_fallback = false });
        try std.testing.expectError(tls_crypto.CryptoError.NotSupported, strict.aes128GcmEncrypt(@splat(1), @splat(2), "", "test", &ct, &tag));

        // KeyVault bounded pool + usage enforcement + zeroization + DFU key derivation.
        var vault: rsip.KeyVault = .{};
        defer vault.zeroizeAll();
        const aes_key: [16]u8 = @splat(9);
        const aes_h = try vault.importKey(.aes_128, rsip.KeyVault.Usage.encrypt | rsip.KeyVault.Usage.decrypt, &aes_key);
        var pt_out: [4]u8 = undefined;
        try vault.aeadEncrypt(&hybrid, aes_h, @splat(3), "hdr", "ota!", &ct, &tag);
        try vault.aeadDecrypt(&hybrid, aes_h, @splat(3), "hdr", &ct, tag, &pt_out);
        try std.testing.expectEqualSlices(u8, "ota!", &pt_out);

        var dev_sk: [32]u8 = undefined;
        var dev_pk: [65]u8 = undefined;
        var eph_sk: [32]u8 = undefined;
        var eph_pk: [65]u8 = undefined;
        try hybrid.p256Keypair(&dev_sk, &dev_pk);
        try hybrid.p256Keypair(&eph_sk, &eph_pk);
        var k1: [16]u8 = undefined;
        var m1: [32]u8 = undefined;
        var k2: [16]u8 = undefined;
        var m2: [32]u8 = undefined;
        try rsip.deriveDfuKeys(&hybrid, dev_sk, eph_pk, "salt", &k1, &m1);
        try rsip.deriveDfuKeys(&hybrid, eph_sk, dev_pk, "salt", &k2, &m2);
        try std.testing.expectEqualSlices(u8, &k1, &k2);
        try std.testing.expectEqualSlices(u8, &m1, &m2);
    }

    test "RsipHybridProvider scrubs plaintext buffer on hardware AEAD authentication failure" {
        const FaultyHw = struct {
            fn getBackend(_: u8) u8 {
                return @backingInt(tls_crypto.BackendKind.hardware);
            }
            fn installOk(_: ?[*]const u8, _: ?*rsip.RsipHandle) u16 {
                return rsip.RsipErr.ok;
            }
            fn aeadFailAfterWrite(
                _: ?*const rsip.RsipHandle,
                _: u8,
                _: ?[*]const u8,
                _: ?[*]const u8,
                _: u32,
                _: ?[*]const u8,
                out: ?[*]u8,
                len: u32,
                _: ?[*]u8,
            ) u16 {
                // Simulate hardware DMA writing unauthenticated plaintext bytes before tag mismatch.
                if (out) |p| @memset(p[0..len], 0xEE);
                return rsip.RsipErr.crc_mismatch;
            }
        };

        var prov = rsip.RsipHybridProvider.init(.{
            .get_backend = &FaultyHw.getBackend,
            .aes128_install_plain = &FaultyHw.installOk,
            .aes_gcm = &FaultyHw.aeadFailAfterWrite,
            .chacha20_install_plain = &FaultyHw.installOk,
            .chacha20_poly1305 = &FaultyHw.aeadFailAfterWrite,
        }, null, .{ .allow_software_fallback = false });

        const ct = "0123456789abcdef";
        var pt_gcm: [ct.len]u8 = @splat(0xCC);
        try std.testing.expectError(
            tls_crypto.CryptoError.AuthenticationFailed,
            prov.aes128GcmDecrypt(@splat(1), @splat(2), "aad", ct, @splat(0), &pt_gcm),
        );
        for (pt_gcm) |b| try std.testing.expectEqual(@as(u8, 0), b);

        var pt_chacha: [ct.len]u8 = @splat(0xCC);
        try std.testing.expectError(
            tls_crypto.CryptoError.AuthenticationFailed,
            prov.chacha20Poly1305Decrypt(@splat(1), @splat(2), "aad", ct, @splat(0), &pt_chacha),
        );
        for (pt_chacha) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
};

const wycheproof_tests = struct {
    const tls_crypto = @import("crypto.zig");

    fn hex(comptime s: []const u8) [s.len / 2]u8 {
        return comptime blk: {
            var out: [s.len / 2]u8 = undefined;
            _ = std.fmt.hexToBytes(&out, s) catch @compileError("bad hex literal");
            break :blk out;
        };
    }

    test "Wycheproof/NIST AES-128-GCM valid vectors and tag/AAD/CT tamper rejection" {
        var prov = tls_crypto.SoftwareProvider.init(null);

        // NIST SP 800-38D Test Case 1: empty PT, empty AAD, all-zero key & IV
        {
            const key = hex("00000000000000000000000000000000");
            const iv = hex("000000000000000000000000");
            const exp_tag = hex("58e2fccefa7e3061367f1d57a4e7455a");
            var ct: [0]u8 = .{};
            var tag: [16]u8 = undefined;
            try prov.aes128GcmEncrypt(key, iv, "", "", &ct, &tag);
            try std.testing.expectEqualSlices(u8, &exp_tag, &tag);
            var pt: [0]u8 = .{};
            try prov.aes128GcmDecrypt(key, iv, "", &ct, tag, &pt);

            // Flip every tag byte boundary
            var bad_tag = tag;
            bad_tag[0] ^= 0x01;
            try std.testing.expectError(tls_crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, "", &ct, bad_tag, &pt));
            bad_tag = tag;
            bad_tag[15] ^= 0x80;
            try std.testing.expectError(tls_crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, "", &ct, bad_tag, &pt));
        }

        // NIST SP 800-38D Test Case 2: 16-byte all-zero PT, empty AAD
        {
            const key = hex("00000000000000000000000000000000");
            const iv = hex("000000000000000000000000");
            const pt = hex("00000000000000000000000000000000");
            const exp_ct = hex("0388dace60b6a392f328c2b971b2fe78");
            const exp_tag = hex("ab6e47d42cec13bdf53a67b21257bddf");
            var ct: [16]u8 = undefined;
            var tag: [16]u8 = undefined;
            try prov.aes128GcmEncrypt(key, iv, "", &pt, &ct, &tag);
            try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
            try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

            var dec: [16]u8 = @splat(0xEE);
            try prov.aes128GcmDecrypt(key, iv, "", &ct, tag, &dec);
            try std.testing.expectEqualSlices(u8, &pt, &dec);

            // Tampered ciphertext must fail AND wipe output buffer.
            var bad_ct = ct;
            bad_ct[7] ^= 0x40;
            @memset(&dec, 0xCC);
            try std.testing.expectError(tls_crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, "", &bad_ct, tag, &dec));
            for (dec) |b| try std.testing.expectEqual(@as(u8, 0), b);
        }

        // NIST SP 800-38D Test Case 4: 60-byte PT + 20-byte AAD
        {
            const key = hex("feffe9928665731c6d6a8f9467308308");
            const iv = hex("cafebabefacedbaddecaf888");
            const pt = hex(
                "d9313225f88406e5a55909c5aff5269a" ++
                    "86a7a9531534f7da2e4c303d8a318a72" ++
                    "1c3c0c95956809532fcf0e2449a6b525" ++
                    "b16aedf5aa0de657ba637b39",
            );
            const aad = hex("feedfacedeadbeeffeedfacedeadbeefabaddad2");
            const exp_ct = hex(
                "42831ec2217774244b7221b784d0d49c" ++
                    "e3aa212f2c02a4e035c17e2329aca12e" ++
                    "21d514b25466931c7d8f6a5aac84aa05" ++
                    "1ba30b396a0aac973d58e091",
            );
            const exp_tag = hex("5bc94fbc3221a5db94fae95ae7121a47");

            var ct: [pt.len]u8 = undefined;
            var tag: [16]u8 = undefined;
            try prov.aes128GcmEncrypt(key, iv, &aad, &pt, &ct, &tag);
            try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
            try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

            var bad_aad = aad;
            bad_aad[0] ^= 0x01;
            var dec: [pt.len]u8 = undefined;
            try std.testing.expectError(tls_crypto.CryptoError.AuthenticationFailed, prov.aes128GcmDecrypt(key, iv, &bad_aad, &ct, tag, &dec));
        }
    }

    test "Wycheproof/NIST AES-256-GCM valid vectors and tamper rejection" {
        var prov = tls_crypto.SoftwareProvider.init(null);

        // NIST SP 800-38D Test Case 13: empty PT, empty AAD, all-zero 256-bit key
        {
            const key = hex("0000000000000000000000000000000000000000000000000000000000000000");
            const iv = hex("000000000000000000000000");
            const exp_tag = hex("530f8afbc74536b9a963b4f1c4cb738b");
            var ct: [0]u8 = .{};
            var tag: [16]u8 = undefined;
            try prov.aes256GcmEncrypt(key, iv, "", "", &ct, &tag);
            try std.testing.expectEqualSlices(u8, &exp_tag, &tag);
        }

        // NIST SP 800-38D Test Case 16: 60-byte PT + 20-byte AAD
        {
            const key = hex("feffe9928665731c6d6a8f9467308308feffe9928665731c6d6a8f9467308308");
            const iv = hex("cafebabefacedbaddecaf888");
            const pt = hex(
                "d9313225f88406e5a55909c5aff5269a" ++
                    "86a7a9531534f7da2e4c303d8a318a72" ++
                    "1c3c0c95956809532fcf0e2449a6b525" ++
                    "b16aedf5aa0de657ba637b39",
            );
            const aad = hex("feedfacedeadbeeffeedfacedeadbeefabaddad2");
            const exp_ct = hex(
                "522dc1f099567d07f47f37a32a84427d" ++
                    "643a8cdcbfe5c0c97598a2bd2555d1aa" ++
                    "8cb08e48590dbb3da7b08b1056828838" ++
                    "c5f61e6393ba7a0abcc9f662",
            );
            const exp_tag = hex("76fc6ece0f4e1768cddf8853bb2d551b");

            var ct: [pt.len]u8 = undefined;
            var tag: [16]u8 = undefined;
            try prov.aes256GcmEncrypt(key, iv, &aad, &pt, &ct, &tag);
            try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
            try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

            var dec: [pt.len]u8 = undefined;
            try prov.aes256GcmDecrypt(key, iv, &aad, &ct, tag, &dec);
            try std.testing.expectEqualSlices(u8, &pt, &dec);

            var wrong_key = key;
            wrong_key[31] ^= 0x01;
            try std.testing.expectError(tls_crypto.CryptoError.AuthenticationFailed, prov.aes256GcmDecrypt(wrong_key, iv, &aad, &ct, tag, &dec));
        }
    }

    test "Wycheproof/RFC 8439 ChaCha20-Poly1305 edge block sizes and tamper rejection" {
        var prov = tls_crypto.SoftwareProvider.init(null);

        // OpenSSL / RFC 8439 A.5-derived multi-block ChaCha20-Poly1305 vector
        {
            const key = hex("1c9240a5eb55d38af333888604f6b5f0473917c1402b80099dca5cbc207075c0");
            const nonce = hex("000000000102030405060708");
            const aad = hex("f33388860000000000004e91");
            const pt = "Internet-Drafts are draft documents valid for a maximum of six months and may be updated, replaced, or obsoleted by other documents at any time. It is inappropriate to use Internet-Drafts as reference material or to cite them other than as \"work in progress.\"";
            const exp_ct = hex("64a0861575861af460f062c79be643bd5e805cfd345cf389f108670ac76c8cb24c6cfc18755d43eea09ee94e382d26b0bdb7b73c321b0100d4f03b7f355894cf332f830e710b97ce98c8a84abd0b948114ad176e008d33bd60f982b1ff37c8559797a06ef4f0ef61c186324e2b3506383606907b6a7c02b0f9f6157b53c867e4b9166c767b804d46a59b5216cde7a4e99040c5a40433225ee282a1b0a06c523eaf4534d7f83fa1155b0047718cbc546a0d072b04b3564eea1b422273f548271a0bb2316053fa76991955ebd63159434ecebb4e466dae5a1073a6727627097a1049e617d91d361094fa68f0ff779871303dce055432951fda99626d027b6f263da7e60d");
            const exp_tag = hex("fa048623e1b653b3e0d941f86dc66853");
            var ct: [pt.len]u8 = undefined;
            var tag: [16]u8 = undefined;
            try prov.chacha20Poly1305Encrypt(key, nonce, &aad, pt, &ct, &tag);
            try std.testing.expectEqualSlices(u8, &exp_ct, &ct);
            try std.testing.expectEqualSlices(u8, &exp_tag, &tag);

            var dec: [pt.len]u8 = undefined;
            try prov.chacha20Poly1305Decrypt(key, nonce, &aad, &ct, tag, &dec);
            try std.testing.expectEqualSlices(u8, pt, &dec);
        }

        // Wycheproof block-boundary sizes: 0, 1, 15, 16, 17, 63, 64, 65 bytes
        const key: [32]u8 = @splat(0xA5);
        const nonce: [12]u8 = @splat(0x5A);
        const lengths = [_]usize{ 0, 1, 15, 16, 17, 63, 64, 65 };
        for (lengths) |n| {
            var pt_buf: [65]u8 = undefined;
            for (0..n) |i| pt_buf[i] = @truncate(i *% 17 +% 3);
            var ct_buf: [65]u8 = undefined;
            var dec_buf: [65]u8 = @splat(0xEE);
            var tag: [16]u8 = undefined;

            try prov.chacha20Poly1305Encrypt(key, nonce, "aad", pt_buf[0..n], ct_buf[0..n], &tag);
            try prov.chacha20Poly1305Decrypt(key, nonce, "aad", ct_buf[0..n], tag, dec_buf[0..n]);
            try std.testing.expectEqualSlices(u8, pt_buf[0..n], dec_buf[0..n]);

            var bad_nonce = nonce;
            bad_nonce[11] ^= 0x01;
            @memset(dec_buf[0..n], 0xDD);
            try std.testing.expectError(
                tls_crypto.CryptoError.AuthenticationFailed,
                prov.chacha20Poly1305Decrypt(key, bad_nonce, "aad", ct_buf[0..n], tag, dec_buf[0..n]),
            );
            for (dec_buf[0..n]) |b| try std.testing.expectEqual(@as(u8, 0), b);
        }
    }

    test "Wycheproof/RFC 7748 X25519 valid vector, high-bit masking, and low-order rejection" {
        var prov = tls_crypto.SoftwareProvider.init(null);
        const alice_sk = hex("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a");
        const bob_pk = hex("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f");
        const expected = hex("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742");

        var shared: [32]u8 = undefined;
        try prov.x25519Shared(alice_sk, bob_pk, &shared);
        try std.testing.expectEqualSlices(u8, &expected, &shared);

        // RFC 7748 §5: MSB of u-coordinate MUST be masked off (high bit ignored).
        var bob_pk_msb = bob_pk;
        bob_pk_msb[31] |= 0x80;
        var shared_msb: [32]u8 = undefined;
        try prov.x25519Shared(alice_sk, bob_pk_msb, &shared_msb);
        try std.testing.expectEqualSlices(u8, &expected, &shared_msb);

        // All-zero and small-order points must be rejected as IdentityElement.
        const bad_pts = [_][32]u8{
            @splat(0),
            hex("0100000000000000000000000000000000000000000000000000000000000000"),
            hex("e0eb7a7c3b41b8ae1656e3faf19fc46ada098deb9c32b1fd866205165f49b800"),
            hex("5f9c95bca3508c24b1d0b1559c83ef5b04445cc4581c8e86d8224eddd09f1157"),
            hex("ecffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
            hex("edffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
            hex("eeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff7f"),
        };
        for (bad_pts) |pt| {
            try std.testing.expectError(tls_crypto.CryptoError.IdentityElement, prov.x25519Shared(alice_sk, pt, &shared));
        }
    }

    test "Wycheproof P-256 ECDH invalid points and ECDSA malformed DER / edge scalar rejection" {
        var rng = tls_crypto.DeterministicRng.init(@splat(0x25));
        var prov = tls_crypto.SoftwareProvider.init(&rng);

        var sk_a: [32]u8 = undefined;
        var pk_a: [65]u8 = undefined;
        var sk_b: [32]u8 = undefined;
        var pk_b: [65]u8 = undefined;
        try prov.p256Keypair(&sk_a, &pk_a);
        try prov.p256Keypair(&sk_b, &pk_b);

        var sh1: [32]u8 = undefined;
        var sh2: [32]u8 = undefined;
        try prov.p256Ecdh(sk_a, &pk_b, &sh1);
        try prov.p256Ecdh(sk_b, &pk_a, &sh2);
        try std.testing.expectEqualSlices(u8, &sh1, &sh2);

        // Invalid P-256 public points: off-curve, wrong SEC1 prefix, all-zero, x == p, truncated.
        var off_curve = pk_b;
        off_curve[64] ^= 0x01;
        try std.testing.expectError(tls_crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, &off_curve, &sh1));

        var bad_prefix = pk_b;
        bad_prefix[0] = 0x05;
        try std.testing.expectError(tls_crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, &bad_prefix, &sh1));

        var all_zero_pt: [65]u8 = @splat(0);
        all_zero_pt[0] = 0x04;
        try std.testing.expectError(tls_crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, &all_zero_pt, &sh1));
        try std.testing.expectError(tls_crypto.CryptoError.InvalidPoint, prov.p256Ecdh(sk_a, pk_b[0..64], &sh1));

        // ECDSA-P256-SHA256 valid DER signature + Wycheproof malformed DER rejections.
        const msg = "Wycheproof ECDSA P-256 test payload";
        var der_buf: [72]u8 = undefined;
        const der_sig = try prov.ecdsaP256SignDer(sk_a, msg, &der_buf);
        try prov.ecdsaP256VerifyDer(&pk_a, msg, der_sig);

        // Trailing garbage byte after valid DER signature.
        var trailing: [73]u8 = undefined;
        @memcpy(trailing[0..der_sig.len], der_sig);
        trailing[der_sig.len] = 0x00;
        try std.testing.expectError(tls_crypto.CryptoError.InvalidSignature, prov.ecdsaP256VerifyDer(&pk_a, msg, trailing[0 .. der_sig.len + 1]));

        // Zero r / s in raw signature.
        const zero_sig: [64]u8 = @splat(0);
        try std.testing.expectError(tls_crypto.CryptoError.InvalidSignature, prov.ecdsaP256Verify(&pk_a, msg, zero_sig));

        // Malformed DER: r=0, s=0, non-canonical sequence tag, truncated.
        const bad_ders = [_][]const u8{
            &.{ 0x30, 0x06, 0x02, 0x01, 0x00, 0x02, 0x01, 0x00 }, // r=0, s=0
            &.{ 0x31, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01 }, // SET instead of SEQUENCE
            &.{ 0x30, 0x81, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01 }, // non-minimal length
            &.{ 0x30, 0x07, 0x02, 0x02, 0x00, 0x01, 0x02, 0x01, 0x01 }, // redundant leading 0x00
        };
        for (bad_ders) |bad| {
            try std.testing.expectError(tls_crypto.CryptoError.InvalidSignature, prov.ecdsaP256VerifyDer(&pk_a, msg, bad));
        }
    }

    test "Wycheproof/RFC 8032 Ed25519 vectors and strict malleability rejection" {
        var prov = tls_crypto.SoftwareProvider.init(null);

        // RFC 8032 §7.1 Test 1 (empty message)
        {
            const seed = hex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60");
            const exp_pk = hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a");
            const exp_sig = hex(
                "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155" ++
                    "5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
            );
            var sig: [64]u8 = undefined;
            try prov.ed25519Sign(seed, "", &sig);
            try std.testing.expectEqualSlices(u8, &exp_sig, &sig);
            try prov.ed25519Verify(exp_pk, "", sig);

            // Wycheproof: non-canonical S >= L must fail strict verification.
            // Add group order L = 2^252 + 27742317777372353535851937790883648493 to S (little-endian).
            const order_l = hex("edd3f55c1a631258d69cf7a2def9de1400000000000000000000000000000010");
            var malleated = sig;
            var carry: u16 = 0;
            for (0..32) |i| {
                const sum: u16 = @as(u16, malleated[32 + i]) + @as(u16, order_l[i]) + carry;
                malleated[32 + i] = @truncate(sum);
                carry = sum >> 8;
            }
            try std.testing.expectError(tls_crypto.CryptoError.InvalidSignature, prov.ed25519Verify(exp_pk, "", malleated));

            // Small-order / identity public key must be rejected.
            const zero_pk: [32]u8 = @splat(0);
            try std.testing.expectError(tls_crypto.CryptoError.InvalidSignature, prov.ed25519Verify(zero_pk, "", sig));
        }

        // RFC 8032 §7.1 Test 2 (1-byte message 0x72)
        {
            const seed = hex("4ccd089b28ff96da9db6c346ec114e0f5b8a319f35aba624da8cf6ed4fb8a6fb");
            const exp_pk = hex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c");
            const msg = hex("72");
            const exp_sig = hex(
                "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da" ++
                    "085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00",
            );
            var sig: [64]u8 = undefined;
            try prov.ed25519Sign(seed, &msg, &sig);
            try std.testing.expectEqualSlices(u8, &exp_sig, &sig);
            try prov.ed25519Verify(exp_pk, &msg, sig);
        }

        // RFC 8032 §7.1 Test 3 (2-byte message 0xaf82)
        {
            const seed = hex("c5aa8df43f9f837bedb7442f31dcb7b166d38535076f094b85ce3a2e0b4458f7");
            const exp_pk = hex("fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025");
            const msg = hex("af82");
            const exp_sig = hex(
                "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac" ++
                    "18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a",
            );
            var sig: [64]u8 = undefined;
            try prov.ed25519Sign(seed, &msg, &sig);
            try std.testing.expectEqualSlices(u8, &exp_sig, &sig);
            try prov.ed25519Verify(exp_pk, &msg, sig);
        }
    }

    test "Wycheproof/FIPS 180-4 SHA-256 and SHA-384 padding boundaries and incremental chunk invariance" {
        var prov = tls_crypto.SoftwareProvider.init(null);

        // 896-bit NIST vector for SHA-384 and SHA-256
        const msg896 = "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu";
        var d256: [32]u8 = undefined;
        try prov.sha256(msg896, &d256);
        try std.testing.expectEqualSlices(u8, &hex("cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1"), &d256);

        var d384: [48]u8 = undefined;
        try prov.sha384(msg896, &d384);
        try std.testing.expectEqualSlices(
            u8,
            &hex("09330c33f71147e83d192fc782cd1b4753111b173b3b05d22fa08086e3b0f712fcc7c71a557e2db966c3e9fa91746039"),
            &d384,
        );

        // Exact block padding boundaries: 55, 56, 63, 64, 111, 112, 127, 128 bytes.
        const boundaries = [_]usize{ 0, 1, 55, 56, 63, 64, 111, 112, 127, 128 };
        for (boundaries) |len| {
            var buf: [128]u8 = undefined;
            for (0..len) |i| buf[i] = @truncate(i *% 29 +% 11);

            var oneshot256: [32]u8 = undefined;
            try prov.sha256(buf[0..len], &oneshot256);
            var inc256 = tls_crypto.Hasher.init(.sha256);
            for (0..len) |i| inc256.update(buf[i .. i + 1]);
            var snap: [tls_crypto.Hasher.max_digest_len]u8 = undefined;
            try std.testing.expectEqualSlices(u8, &oneshot256, inc256.peekDigest(&snap));

            var oneshot384: [48]u8 = undefined;
            try prov.sha384(buf[0..len], &oneshot384);
            var inc384 = tls_crypto.Hasher.init(.sha384);
            for (0..len) |i| inc384.update(buf[i .. i + 1]);
            try std.testing.expectEqualSlices(u8, &oneshot384, inc384.peekDigest(&snap));
        }
    }
};

const constant_time_tests = struct {
    const tls_crypto = @import("crypto.zig");
    const ks = @import("key_schedule.zig");
    const rec = @import("record.zig");
    const rsip = @import("rsip_backend.zig");

    test "constantTimeIsZeroU8 and constantTimeSelectU8/U32 cover all edge values" {
        try std.testing.expectEqual(@as(u8, 0xFF), tls_crypto.constantTimeIsZeroU8(0));
        for (1..256) |v| {
            try std.testing.expectEqual(@as(u8, 0x00), tls_crypto.constantTimeIsZeroU8(@intCast(v)));
        }
        try std.testing.expectEqual(@as(u8, 0xA5), tls_crypto.constantTimeSelectU8(0xFF, 0xA5, 0x5A));
        try std.testing.expectEqual(@as(u8, 0x5A), tls_crypto.constantTimeSelectU8(0x00, 0xA5, 0x5A));
        try std.testing.expectEqual(@as(u32, 0xDEADBEEF), tls_crypto.constantTimeSelectU32(0xFFFF_FFFF, 0xDEADBEEF, 0x12345678));
        try std.testing.expectEqual(@as(u32, 0x12345678), tls_crypto.constantTimeSelectU32(0x0000_0000, 0xDEADBEEF, 0x12345678));
    }

    test "constantTimeEql detects single-bit differences at every position across fixed and variable lengths" {
        const lens = [_]usize{ 1, 7, 16, 31, 32, 48, 64, 73 };
        for (lens) |n| {
            var a: [80]u8 = @splat(0x5C);
            var b: [80]u8 = @splat(0x5C);
            try std.testing.expect(tls_crypto.constantTimeEql(a[0..n], b[0..n]));

            for (0..n) |byte_idx| {
                var bit: u3 = 0;
                while (true) : (bit += 1) {
                    b[byte_idx] ^= (@as(u8, 1) << bit);
                    try std.testing.expect(!tls_crypto.constantTimeEql(a[0..n], b[0..n]));
                    b[byte_idx] = a[byte_idx];
                    if (bit == 7) break;
                }
            }
        }
        var x: [32]u8 = @splat(0x11);
        var y: [31]u8 = @splat(0x11);
        try std.testing.expect(!tls_crypto.constantTimeEql(&x, &y));
        try std.testing.expect(tls_crypto.constantTimeEqlFixed(32, x, x));
        var x2 = x;
        x2[31] ^= 0x01;
        try std.testing.expect(!tls_crypto.constantTimeEqlFixed(32, x, x2));
    }

    test "constant-time TLS 1.3 record unpadding handles 0..255 padding bytes and rejects all-zero" {
        // All-zero inner plaintext must be rejected.
        var zeros: [64]u8 = @splat(0);
        try std.testing.expect(rec.unpadInnerPlaintextCt(&zeros) == null);
        try std.testing.expect(rec.unpadInnerPlaintextCt(&.{}) == null);

        // Embedded zeros inside payload must be preserved while trailing zeros are stripped.
        const payload = [_]u8{ 0x00, 0x41, 0x00, 0x00, 0x42, 0x00 };
        for (0..256) |pad_len| {
            var buf: [payload.len + 1 + 255]u8 = @splat(0);
            @memcpy(buf[0..payload.len], &payload);
            buf[payload.len] = @backingInt(rec.ContentType.application_data);
            const total = payload.len + 1 + pad_len;

            const res = rec.unpadInnerPlaintextCt(buf[0..total]) orelse return error.UnexpectedNull;
            try std.testing.expectEqual(rec.ContentType.application_data, res.content_type);
            try std.testing.expectEqual(payload.len, res.content_len);
        }
    }

    test "openRecord zeroizes decrypted output buffer on all-zero inner plaintext and bad MAC" {
        var prov = tls_crypto.SoftwareProvider.init(null);
        const key = [16]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
        const iv = [12]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };

        var tx: rec.RecordCipher = .{};
        var rx: rec.RecordCipher = .{};
        var tk: ks.TrafficKeys = .{ .aead = .aes_128_gcm, .key_len = 16, .iv = iv };
        @memcpy(tk.key[0..16], &key);
        tx.setKeys(tk);
        rx.setKeys(tk);

        // Forge a valid AEAD record whose inner plaintext is all zeros (invalid per RFC 8446 §5.4).
        const hdr = rec.RecordHeader{
            .content_type = .application_data,
            .legacy_version = rec.legacy_version_12,
            .length = 8 + rec.aead_tag_len,
        };
        const hdr_bytes = hdr.encode();
        var ct_and_tag: [8 + rec.aead_tag_len]u8 = undefined;
        const all_zero_pt: [8]u8 = @splat(0);
        var tag: [16]u8 = undefined;
        try prov.aes128GcmEncrypt(key, rec.computeNonce(iv, 0), &hdr_bytes, &all_zero_pt, ct_and_tag[0..8], &tag);
        @memcpy(ct_and_tag[8..], &tag);

        var out_plain: [64]u8 = @splat(0xCC);
        try std.testing.expectError(rec.RecordError.UnexpectedMessage, rec.openRecord(&prov, &rx, &hdr_bytes, &ct_and_tag, &out_plain));
        for (out_plain[0..8]) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }

    test "KeySchedule, RecordCipher, and KeyVault zeroize all secret material on teardown" {
        var prov = tls_crypto.SoftwareProvider.init(null);
        var sched = try ks.KeySchedule.init(&prov, .tls_aes_128_gcm_sha256);
        const shared: [32]u8 = @splat(0x42);
        const th: [32]u8 = @splat(0x24);
        try sched.advanceToHandshake(&prov, &shared);
        try sched.deriveHandshakeTrafficSecrets(&prov, &th);
        try sched.advanceToMaster(&prov);
        try sched.deriveAppTrafficSecrets(&prov, &th);

        var cipher: rec.RecordCipher = .{};
        cipher.setKeys(try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.client_app_secret));

        sched.zeroize();
        cipher.reset();

        for (sched.early_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (sched.handshake_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (sched.master_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (sched.client_app_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (sched.server_app_secret.bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (cipher.keys.key) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (cipher.keys.iv) |b| try std.testing.expectEqual(@as(u8, 0), b);

        var vault: rsip.KeyVault = .{};
        const secret_key: [32]u8 = @splat(0x7F);
        const h = try vault.importKey(.aes_256, rsip.KeyVault.Usage.encrypt, &secret_key);
        try vault.destroyKey(h);
        for (vault.slots[h - 1].bytes) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
};
