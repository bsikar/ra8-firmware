//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal` RSIP-E50D & TRNG hardware acceleration backend hooks + bounded static
//! key vault (`fw_crypto` replacement) + RoT/DFU crypto adapter (`RA8FW-1637`).

const std = @import("std");
const c = @import("crypto.zig");

const CryptoError = c.CryptoError;
const BackendKind = c.BackendKind;
const OpKind = c.OpKind;

/// Status codes matching `libs/hal/ra8_hal/src/internal/rsip.zig` & `fw_core.err`.
pub const RsipErr = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const invalid_size: u16 = 0x105;
    pub const not_supported: u16 = 0x107;
    pub const hw_init_failed: u16 = 0x201;
    pub const hw_timeout: u16 = 0x203;
    pub const hw_error: u16 = 0x204;
    pub const crc_mismatch: u16 = 0x405;
    pub const null_ptr: u16 = 0x504;
};

/// Direction constants matching `ra8_rsip_dir_t`.
pub const RsipDir = struct {
    pub const encrypt: u8 = 0;
    pub const decrypt: u8 = 1;
};

/// Curve selector constants matching `libs/hal/ra8_hal/src/internal/rsip_ecc.zig`.
pub const RsipCurve = struct {
    pub const secp256r1: u8 = 2;
    pub const ed25519: u8 = 8;
};

/// Exact 1048-byte `ra8_rsip_key_handle_t` matching `libs/hal/ra8_hal/src/internal/rsip.zig`.
pub const RsipHandle = extern struct {
    alg: u32 = 0,
    body_words: u32 = 0,
    body: [260]u32 = @splat(0),
};

comptime {
    if (@sizeOf(RsipHandle) != 1048) @compileError("RsipHandle ABI size mismatch");
}

/// Hook table for `libs/hal/ra8_hal` RSIP-E50D hardware crypto drivers.
/// Any null hook cleanly defers to `std.crypto` software (when fallback is allowed).
pub const RsipHooks = struct {
    get_backend: ?*const fn (op: u8) u8 = null,
    trng_read: ?*const fn (buf: ?[*]u8, len: u32) u16 = null,
    sha256: ?*const fn (msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) u16 = null,
    aes128_install_plain: ?*const fn (key: ?[*]const u8, out: ?*RsipHandle) u16 = null,
    aes256_install_plain: ?*const fn (key: ?[*]const u8, out: ?*RsipHandle) u16 = null,
    aes_gcm: ?*const fn (
        key: ?*const RsipHandle,
        dir: u8,
        iv: ?[*]const u8,
        aad: ?[*]const u8,
        aad_len: u32,
        in: ?[*]const u8,
        out: ?[*]u8,
        in_len: u32,
        tag_buf: ?[*]u8,
    ) u16 = null,
    chacha20_install_plain: ?*const fn (key: ?[*]const u8, out: ?*RsipHandle) u16 = null,
    chacha20_poly1305: ?*const fn (
        key: ?*const RsipHandle,
        dir: u8,
        nonce: ?[*]const u8,
        aad: ?[*]const u8,
        aad_len: u32,
        in: ?[*]const u8,
        out: ?[*]u8,
        in_len: u32,
        tag_buf: ?[*]u8,
    ) u16 = null,
    ecdsa_verify_raw: ?*const fn (
        pk_sec1: [*]const u8,
        pk_len: u32,
        digest: [*]const u8,
        digest_len: u32,
        sig64: [*]const u8,
    ) u16 = null,
    ed25519_verify_raw: ?*const fn (
        pk32: [*]const u8,
        msg: [*]const u8,
        msg_len: u32,
        sig64: [*]const u8,
    ) u16 = null,
};

pub const Telemetry = struct {
    hw_trng_calls: u32 = 0,
    hw_sha256_calls: u32 = 0,
    hw_aes_gcm_calls: u32 = 0,
    hw_chacha_calls: u32 = 0,
    hw_ecdsa_calls: u32 = 0,
    hw_ed25519_calls: u32 = 0,
    sw_fallbacks: u32 = 0,
};

pub const Policy = struct {
    /// If true, fallback to `std.crypto` when a hook is absent or returns `not_supported`.
    /// Security failures (bad tag / invalid signature) NEVER fall back.
    allow_software_fallback: bool = true,
};

/// Hybrid CryptoProvider routing supported operations through RSIP hardware hooks
/// with transparent, auditable fallback to `std.crypto` software primitives.
pub const RsipHybridProvider = struct {
    hooks: RsipHooks,
    sw: c.SoftwareProvider,
    policy: Policy = .{},
    stats: Telemetry = .{},
    scratch_handle: RsipHandle = .{},

    pub fn initInPlace(self: *RsipHybridProvider, hooks: RsipHooks, rng: ?*c.DeterministicRng, policy: Policy) void {
        self.hooks = hooks;
        self.sw = c.SoftwareProvider.init(rng);
        self.policy = policy;
        self.stats = .{};
        self.scratch_handle.alg = 0;
        self.scratch_handle.body_words = 0;
        @memset(&self.scratch_handle.body, 0);
    }

    pub fn init(hooks: RsipHooks, rng: ?*c.DeterministicRng, policy: Policy) RsipHybridProvider {
        var self: RsipHybridProvider = undefined;
        self.initInPlace(hooks, rng, policy);
        return self;
    }

    pub fn backendFor(self: *const RsipHybridProvider, op: OpKind) BackendKind {
        const hw_op: ?u8 = switch (op) {
            .trng => 0,
            .sha256 => 1,
            .aes => 2,
            .ecdsa => 3,
            .chacha20_poly1305 => 2,
            .ed25519 => 3,
            else => null,
        };
        if (hw_op) |code| {
            if (self.hooks.get_backend) |gb| {
                const b = gb(code);
                if (b == @backingInt(BackendKind.hardware)) return .hardware;
            }
        }
        return if (self.policy.allow_software_fallback) .software else .unsupported;
    }

    fn wantHardware(self: *const RsipHybridProvider, op: OpKind) bool {
        if (self.hooks.get_backend) |gb| {
            const code: u8 = switch (op) {
                .trng => 0,
                .sha256 => 1,
                .aes, .chacha20_poly1305 => 2,
                .ecdsa, .ed25519 => 3,
                else => return false,
            };
            return gb(code) == @backingInt(BackendKind.hardware);
        }
        return true;
    }

    pub fn fillRandom(self: *RsipHybridProvider, out: []u8) CryptoError!void {
        if (out.len == 0) return;
        if (self.wantHardware(.trng)) {
            if (self.hooks.trng_read) |trng| {
                if (out.len > std.math.maxInt(u32)) return CryptoError.OutputTooSmall;
                const rc = trng(out.ptr, @intCast(out.len));
                if (rc == RsipErr.ok) {
                    self.stats.hw_trng_calls += 1;
                    return;
                }
                if (rc != RsipErr.not_supported) return CryptoError.HardwareError;
            }
        }
        if (!self.policy.allow_software_fallback) return CryptoError.EntropyUnavailable;
        self.stats.sw_fallbacks += 1;
        return self.sw.fillRandom(out);
    }

    pub fn sha256(self: *RsipHybridProvider, data: []const u8, out: *[32]u8) CryptoError!void {
        if (self.wantHardware(.sha256)) {
            if (self.hooks.sha256) |hw_sha| {
                if (data.len > std.math.maxInt(u32)) return CryptoError.OutputTooSmall;
                const empty_sentinel: [1]u8 = .{0};
                const ptr: [*]const u8 = if (data.len == 0) &empty_sentinel else data.ptr;
                const rc = hw_sha(ptr, @intCast(data.len), out);
                if (rc == RsipErr.ok) {
                    self.stats.hw_sha256_calls += 1;
                    return;
                }
                if (rc != RsipErr.not_supported) return CryptoError.HardwareError;
            }
        }
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.sha256(data, out);
    }

    pub fn sha384(self: *RsipHybridProvider, data: []const u8, out: *[48]u8) CryptoError!void {
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        return self.sw.sha384(data, out);
    }

    pub fn hmacSha256(self: *RsipHybridProvider, key: []const u8, data: []const u8, out: *[32]u8) CryptoError!void {
        return self.sw.hmacSha256(key, data, out);
    }

    pub fn hmacSha384(self: *RsipHybridProvider, key: []const u8, data: []const u8, out: *[48]u8) CryptoError!void {
        return self.sw.hmacSha384(key, data, out);
    }

    pub fn hkdfExtractSha256(self: *RsipHybridProvider, salt: []const u8, ikm: []const u8, out: *[32]u8) CryptoError!void {
        return self.sw.hkdfExtractSha256(salt, ikm, out);
    }

    pub fn hkdfExpandSha256(self: *RsipHybridProvider, prk: [32]u8, info: []const u8, out: []u8) CryptoError!void {
        return self.sw.hkdfExpandSha256(prk, info, out);
    }

    pub fn hkdfExtractSha384(self: *RsipHybridProvider, salt: []const u8, ikm: []const u8, out: *[48]u8) CryptoError!void {
        return self.sw.hkdfExtractSha384(salt, ikm, out);
    }

    pub fn hkdfExpandSha384(self: *RsipHybridProvider, prk: [48]u8, info: []const u8, out: []u8) CryptoError!void {
        return self.sw.hkdfExpandSha384(prk, info, out);
    }

    fn runHwAesGcm(
        self: *RsipHybridProvider,
        key: []const u8,
        dir: u8,
        nonce: [12]u8,
        aad: []const u8,
        in: []const u8,
        out: []u8,
        tag_buf: *[16]u8,
    ) CryptoError!bool {
        if (!self.wantHardware(.aes)) return false;
        const gcm = self.hooks.aes_gcm orelse return false;
        self.scratch_handle = .{};
        defer c.secureZero(std.mem.asBytes(&self.scratch_handle));

        const rc_inst = if (key.len == 16) blk: {
            const inst = self.hooks.aes128_install_plain orelse return false;
            break :blk inst(key.ptr, &self.scratch_handle);
        } else blk: {
            const inst = self.hooks.aes256_install_plain orelse return false;
            break :blk inst(key.ptr, &self.scratch_handle);
        };
        if (rc_inst == RsipErr.not_supported) return false;
        if (rc_inst != RsipErr.ok) return CryptoError.HardwareError;

        if (aad.len > std.math.maxInt(u32) or in.len > std.math.maxInt(u32)) {
            return CryptoError.OutputTooSmall;
        }
        const aad_ptr: ?[*]const u8 = if (aad.len == 0) null else aad.ptr;
        const in_ptr: ?[*]const u8 = if (in.len == 0) null else in.ptr;
        const out_ptr: ?[*]u8 = if (in.len == 0) null else out.ptr;
        const rc = gcm(&self.scratch_handle, dir, &nonce, aad_ptr, @intCast(aad.len), in_ptr, out_ptr, @intCast(in.len), tag_buf);
        if (rc == RsipErr.ok) {
            self.stats.hw_aes_gcm_calls += 1;
            return true;
        }
        if (dir == RsipDir.decrypt and in.len > 0) c.secureZero(out[0..in.len]);
        if (rc == RsipErr.not_supported) return false;
        if (rc == RsipErr.crc_mismatch) return CryptoError.AuthenticationFailed;
        return CryptoError.HardwareError;
    }

    pub fn aes128GcmEncrypt(
        self: *RsipHybridProvider,
        key: [16]u8,
        nonce: [12]u8,
        aad: []const u8,
        pt: []const u8,
        ct: []u8,
        tag: *[16]u8,
    ) CryptoError!void {
        if (ct.len < pt.len) return CryptoError.OutputTooSmall;
        if (try self.runHwAesGcm(&key, RsipDir.encrypt, nonce, aad, pt, ct, tag)) return;
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.aes128GcmEncrypt(key, nonce, aad, pt, ct, tag);
    }

    pub fn aes128GcmDecrypt(
        self: *RsipHybridProvider,
        key: [16]u8,
        nonce: [12]u8,
        aad: []const u8,
        ct: []const u8,
        tag: [16]u8,
        pt: []u8,
    ) CryptoError!void {
        if (pt.len < ct.len) return CryptoError.OutputTooSmall;
        var tag_copy = tag;
        if (try self.runHwAesGcm(&key, RsipDir.decrypt, nonce, aad, ct, pt, &tag_copy)) return;
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.aes128GcmDecrypt(key, nonce, aad, ct, tag, pt);
    }

    pub fn aes256GcmEncrypt(
        self: *RsipHybridProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        pt: []const u8,
        ct: []u8,
        tag: *[16]u8,
    ) CryptoError!void {
        if (ct.len < pt.len) return CryptoError.OutputTooSmall;
        if (try self.runHwAesGcm(&key, RsipDir.encrypt, nonce, aad, pt, ct, tag)) return;
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.aes256GcmEncrypt(key, nonce, aad, pt, ct, tag);
    }

    pub fn aes256GcmDecrypt(
        self: *RsipHybridProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        ct: []const u8,
        tag: [16]u8,
        pt: []u8,
    ) CryptoError!void {
        if (pt.len < ct.len) return CryptoError.OutputTooSmall;
        var tag_copy = tag;
        if (try self.runHwAesGcm(&key, RsipDir.decrypt, nonce, aad, ct, pt, &tag_copy)) return;
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.aes256GcmDecrypt(key, nonce, aad, ct, tag, pt);
    }

    fn runHwChaCha(
        self: *RsipHybridProvider,
        key: [32]u8,
        dir: u8,
        nonce: [12]u8,
        aad: []const u8,
        in: []const u8,
        out: []u8,
        tag_buf: *[16]u8,
    ) CryptoError!bool {
        if (!self.wantHardware(.chacha20_poly1305)) return false;
        const inst = self.hooks.chacha20_install_plain orelse return false;
        const aead = self.hooks.chacha20_poly1305 orelse return false;
        self.scratch_handle = .{};
        defer c.secureZero(std.mem.asBytes(&self.scratch_handle));

        const rc_inst = inst(&key, &self.scratch_handle);
        if (rc_inst == RsipErr.not_supported) return false;
        if (rc_inst != RsipErr.ok) return CryptoError.HardwareError;

        if (aad.len > std.math.maxInt(u32) or in.len > std.math.maxInt(u32)) {
            return CryptoError.OutputTooSmall;
        }
        const aad_ptr: ?[*]const u8 = if (aad.len == 0) null else aad.ptr;
        const in_ptr: ?[*]const u8 = if (in.len == 0) null else in.ptr;
        const out_ptr: ?[*]u8 = if (in.len == 0) null else out.ptr;
        const rc = aead(&self.scratch_handle, dir, &nonce, aad_ptr, @intCast(aad.len), in_ptr, out_ptr, @intCast(in.len), tag_buf);
        if (rc == RsipErr.ok) {
            self.stats.hw_chacha_calls += 1;
            return true;
        }
        if (dir == RsipDir.decrypt and in.len > 0) c.secureZero(out[0..in.len]);
        if (rc == RsipErr.not_supported) return false;
        if (rc == RsipErr.crc_mismatch) return CryptoError.AuthenticationFailed;
        return CryptoError.HardwareError;
    }

    pub fn chacha20Poly1305Encrypt(
        self: *RsipHybridProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        pt: []const u8,
        ct: []u8,
        tag: *[16]u8,
    ) CryptoError!void {
        if (ct.len < pt.len) return CryptoError.OutputTooSmall;
        if (try self.runHwChaCha(key, RsipDir.encrypt, nonce, aad, pt, ct, tag)) return;
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.chacha20Poly1305Encrypt(key, nonce, aad, pt, ct, tag);
    }

    pub fn chacha20Poly1305Decrypt(
        self: *RsipHybridProvider,
        key: [32]u8,
        nonce: [12]u8,
        aad: []const u8,
        ct: []const u8,
        tag: [16]u8,
        pt: []u8,
    ) CryptoError!void {
        if (pt.len < ct.len) return CryptoError.OutputTooSmall;
        var tag_copy = tag;
        if (try self.runHwChaCha(key, RsipDir.decrypt, nonce, aad, ct, pt, &tag_copy)) return;
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.chacha20Poly1305Decrypt(key, nonce, aad, ct, tag, pt);
    }

    pub fn aes128Ctr(
        self: *RsipHybridProvider,
        key: [16]u8,
        iv: [16]u8,
        input: []const u8,
        out: []u8,
    ) CryptoError!void {
        return self.sw.aes128Ctr(key, iv, input, out);
    }

    pub fn x25519Keypair(self: *RsipHybridProvider, out_sk: *[32]u8, out_pk: *[32]u8) CryptoError!void {
        var seed: [32]u8 = undefined;
        defer c.secureZero(&seed);
        try self.fillRandom(&seed);
        var kp = std.crypto.dh.X25519.KeyPair.generateDeterministic(seed);
        defer c.secureZero(std.mem.asBytes(&kp));
        out_sk.* = kp.secret_key;
        out_pk.* = kp.public_key;
    }

    pub fn x25519Shared(self: *RsipHybridProvider, sk: [32]u8, peer_pk: [32]u8, out: *[32]u8) CryptoError!void {
        return self.sw.x25519Shared(sk, peer_pk, out);
    }

    pub fn p256Keypair(self: *RsipHybridProvider, out_sk: *[32]u8, out_pk_sec1: *[65]u8) CryptoError!void {
        var seed: [32]u8 = undefined;
        defer c.secureZero(&seed);
        try self.fillRandom(&seed);
        var kp = std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(seed) catch
            return CryptoError.InvalidKey;
        defer c.secureZero(std.mem.asBytes(&kp));
        out_sk.* = kp.secret_key.toBytes();
        out_pk_sec1.* = kp.public_key.toUncompressedSec1();
    }

    pub fn p256Ecdh(self: *RsipHybridProvider, sk: [32]u8, peer_pk_sec1: []const u8, out_x: *[32]u8) CryptoError!void {
        return self.sw.p256Ecdh(sk, peer_pk_sec1, out_x);
    }

    pub fn ecdsaP256Sign(self: *RsipHybridProvider, sk: [32]u8, msg: []const u8, out_raw_sig: *[64]u8) CryptoError!void {
        return self.sw.ecdsaP256Sign(sk, msg, out_raw_sig);
    }

    pub fn ecdsaP256SignDer(self: *RsipHybridProvider, sk: [32]u8, msg: []const u8, out_buf: *[72]u8) CryptoError![]u8 {
        return self.sw.ecdsaP256SignDer(sk, msg, out_buf);
    }

    pub fn ecdsaP256VerifyPrehashed(
        self: *RsipHybridProvider,
        pk_sec1: []const u8,
        digest: [32]u8,
        raw_sig: [64]u8,
    ) CryptoError!void {
        if (self.wantHardware(.ecdsa)) {
            if (self.hooks.ecdsa_verify_raw) |hw_v| {
                if (pk_sec1.len > std.math.maxInt(u32)) return CryptoError.InvalidKey;
                const rc = hw_v(pk_sec1.ptr, @intCast(pk_sec1.len), &digest, 32, &raw_sig);
                if (rc == RsipErr.ok) {
                    self.stats.hw_ecdsa_calls += 1;
                    return;
                }
                if (rc != RsipErr.not_supported) return CryptoError.InvalidSignature;
            }
        }
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.ecdsaP256VerifyPrehashed(pk_sec1, digest, raw_sig);
    }

    pub fn ecdsaP256Verify(
        self: *RsipHybridProvider,
        pk_sec1: []const u8,
        msg: []const u8,
        raw_sig: [64]u8,
    ) CryptoError!void {
        var digest: [32]u8 = undefined;
        try self.sha256(msg, &digest);
        return self.ecdsaP256VerifyPrehashed(pk_sec1, digest, raw_sig);
    }

    pub fn ecdsaP256VerifyDer(
        self: *RsipHybridProvider,
        pk_sec1: []const u8,
        msg: []const u8,
        der_sig: []const u8,
    ) CryptoError!void {
        const sig = std.crypto.sign.ecdsa.EcdsaP256Sha256.Signature.fromDer(der_sig) catch
            return CryptoError.InvalidSignature;
        return self.ecdsaP256Verify(pk_sec1, msg, sig.toBytes());
    }

    pub fn ed25519Keypair(self: *RsipHybridProvider, out_seed: *[32]u8, out_pk: *[32]u8) CryptoError!void {
        try self.fillRandom(out_seed);
        var kp = std.crypto.sign.Ed25519.KeyPair.generateDeterministic(out_seed.*) catch
            return CryptoError.InvalidKey;
        defer c.secureZero(std.mem.asBytes(&kp));
        out_pk.* = kp.public_key.toBytes();
    }

    pub fn ed25519Sign(self: *RsipHybridProvider, seed: [32]u8, msg: []const u8, out_sig: *[64]u8) CryptoError!void {
        return self.sw.ed25519Sign(seed, msg, out_sig);
    }

    pub fn ed25519Verify(self: *RsipHybridProvider, pk_bytes: [32]u8, msg: []const u8, sig_bytes: [64]u8) CryptoError!void {
        if (self.wantHardware(.ed25519)) {
            if (self.hooks.ed25519_verify_raw) |hw_v| {
                if (msg.len > std.math.maxInt(u32)) return CryptoError.OutputTooSmall;
                const empty_sentinel: [1]u8 = .{0};
                const ptr: [*]const u8 = if (msg.len == 0) &empty_sentinel else msg.ptr;
                const rc = hw_v(&pk_bytes, ptr, @intCast(msg.len), &sig_bytes);
                if (rc == RsipErr.ok) {
                    self.stats.hw_ed25519_calls += 1;
                    return;
                }
                if (rc != RsipErr.not_supported) return CryptoError.InvalidSignature;
            }
        }
        if (!self.policy.allow_software_fallback) return CryptoError.NotSupported;
        self.stats.sw_fallbacks += 1;
        return self.sw.ed25519Verify(pk_bytes, msg, sig_bytes);
    }
};

comptime {
    c.assertCryptoProvider(RsipHybridProvider);
}

/// Bounded static key vault replacing `fw_crypto` TF-PSA-Crypto slots
/// for secure boot, vault, OTA, and DFU (NASA Power of 10 Rule 3).
pub const KeyVault = struct {
    pub const max_keys: usize = 16;
    pub const max_key_bytes: usize = 96;

    pub const KeyKind = enum(u8) {
        empty = 0,
        aes_128 = 1,
        aes_256 = 2,
        ecdsa_p256_priv = 3,
        ecdsa_p256_pub = 4,
        ed25519_seed = 5,
        ed25519_pub = 6,
    };

    pub const Usage = struct {
        pub const sign: u32 = 0x01;
        pub const verify: u32 = 0x02;
        pub const encrypt: u32 = 0x04;
        pub const decrypt: u32 = 0x08;
        pub const derive: u32 = 0x10;
    };

    const Slot = struct {
        kind: KeyKind = .empty,
        usage: u32 = 0,
        len: u8 = 0,
        bytes: [max_key_bytes]u8 = @splat(0),
    };

    slots: [max_keys]Slot = @splat(.{}),

    pub fn importKey(self: *KeyVault, kind: KeyKind, usage: u32, material: []const u8) CryptoError!u8 {
        if (kind == .empty) return CryptoError.InvalidKey;
        const expected: usize = switch (kind) {
            .aes_128 => 16,
            .aes_256, .ecdsa_p256_priv, .ed25519_seed, .ed25519_pub => 32,
            .ecdsa_p256_pub => 65,
            .empty => 0,
        };
        if (material.len != expected) return CryptoError.InvalidKey;

        for (&self.slots, 0..) |*slot, idx| {
            if (slot.kind == .empty) {
                slot.kind = kind;
                slot.usage = usage;
                slot.len = @intCast(material.len);
                @memcpy(slot.bytes[0..material.len], material);
                return @intCast(idx + 1);
            }
        }
        return CryptoError.OutputTooSmall;
    }

    pub fn destroyKey(self: *KeyVault, handle: u8) CryptoError!void {
        const slot = self.getSlotMut(handle) orelse return CryptoError.InvalidKey;
        c.secureZero(&slot.bytes);
        slot.kind = .empty;
        slot.usage = 0;
        slot.len = 0;
    }

    pub fn zeroizeAll(self: *KeyVault) void {
        for (&self.slots) |*slot| {
            c.secureZero(&slot.bytes);
            slot.kind = .empty;
            slot.usage = 0;
            slot.len = 0;
        }
    }

    pub fn verifyDigestP256(
        self: *const KeyVault,
        provider: anytype,
        handle: u8,
        digest: [32]u8,
        sig64: [64]u8,
    ) CryptoError!void {
        const slot = self.getSlot(handle) orelse return CryptoError.InvalidKey;
        if (slot.kind != .ecdsa_p256_pub or (slot.usage & Usage.verify) == 0) return CryptoError.InvalidKey;
        return provider.ecdsaP256VerifyPrehashed(slot.bytes[0..65], digest, sig64);
    }

    pub fn signMessageP256(
        self: *const KeyVault,
        provider: anytype,
        handle: u8,
        msg: []const u8,
        sig_out: *[64]u8,
    ) CryptoError!void {
        const slot = self.getSlot(handle) orelse return CryptoError.InvalidKey;
        if (slot.kind != .ecdsa_p256_priv or (slot.usage & Usage.sign) == 0) return CryptoError.InvalidKey;
        return provider.ecdsaP256Sign(slot.bytes[0..32].*, msg, sig_out);
    }

    pub fn signMessageP256Der(
        self: *const KeyVault,
        provider: anytype,
        handle: u8,
        msg: []const u8,
        out_buf: *[72]u8,
    ) CryptoError![]u8 {
        const slot = self.getSlot(handle) orelse return CryptoError.InvalidKey;
        if (slot.kind != .ecdsa_p256_priv or (slot.usage & Usage.sign) == 0) return CryptoError.InvalidKey;
        return provider.ecdsaP256SignDer(slot.bytes[0..32].*, msg, out_buf);
    }

    pub fn signMessageEd25519(
        self: *const KeyVault,
        provider: anytype,
        handle: u8,
        msg: []const u8,
        sig_out: *[64]u8,
    ) CryptoError!void {
        const slot = self.getSlot(handle) orelse return CryptoError.InvalidKey;
        if (slot.kind != .ed25519_seed or (slot.usage & Usage.sign) == 0) return CryptoError.InvalidKey;
        return provider.ed25519Sign(slot.bytes[0..32].*, msg, sig_out);
    }

    pub fn aeadEncrypt(
        self: *const KeyVault,
        provider: anytype,
        handle: u8,
        nonce: [12]u8,
        aad: []const u8,
        pt: []const u8,
        ct: []u8,
        tag: *[16]u8,
    ) CryptoError!void {
        const slot = self.getSlot(handle) orelse return CryptoError.InvalidKey;
        if ((slot.usage & Usage.encrypt) == 0) return CryptoError.InvalidKey;
        return switch (slot.kind) {
            .aes_128 => provider.aes128GcmEncrypt(slot.bytes[0..16].*, nonce, aad, pt, ct, tag),
            .aes_256 => provider.aes256GcmEncrypt(slot.bytes[0..32].*, nonce, aad, pt, ct, tag),
            else => CryptoError.InvalidKey,
        };
    }

    pub fn aeadDecrypt(
        self: *const KeyVault,
        provider: anytype,
        handle: u8,
        nonce: [12]u8,
        aad: []const u8,
        ct: []const u8,
        tag: [16]u8,
        pt: []u8,
    ) CryptoError!void {
        const slot = self.getSlot(handle) orelse return CryptoError.InvalidKey;
        if ((slot.usage & Usage.decrypt) == 0) return CryptoError.InvalidKey;
        return switch (slot.kind) {
            .aes_128 => provider.aes128GcmDecrypt(slot.bytes[0..16].*, nonce, aad, ct, tag, pt),
            .aes_256 => provider.aes256GcmDecrypt(slot.bytes[0..32].*, nonce, aad, ct, tag, pt),
            else => CryptoError.InvalidKey,
        };
    }

    fn getSlot(self: *const KeyVault, handle: u8) ?*const Slot {
        if (handle == 0 or handle > max_keys) return null;
        const slot = &self.slots[handle - 1];
        if (slot.kind == .empty) return null;
        return slot;
    }

    fn getSlotMut(self: *KeyVault, handle: u8) ?*Slot {
        if (handle == 0 or handle > max_keys) return null;
        const slot = &self.slots[handle - 1];
        if (slot.kind == .empty) return null;
        return slot;
    }
};

/// Secure-boot / OTA / DFU convenience helper matching `libs/security/ra8_rot` contracts.
pub fn deriveDfuKeys(
    provider: anytype,
    device_sk: [32]u8,
    ephem_pk_sec1: [65]u8,
    salt: []const u8,
    out_aes_key: *[16]u8,
    out_mac_key: *[32]u8,
) CryptoError!void {
    var shared: [32]u8 = undefined;
    defer c.secureZero(&shared);
    try provider.p256Ecdh(device_sk, &ephem_pk_sec1, &shared);

    var prk: [32]u8 = undefined;
    defer c.secureZero(&prk);
    try provider.hkdfExtractSha256(salt, &shared, &prk);

    var okm: [48]u8 = undefined;
    defer c.secureZero(&okm);
    try provider.hkdfExpandSha256(prk, "ra8-dfu-ecies-p256-v1", &okm);
    out_aes_key.* = okm[0..16].*;
    out_mac_key.* = okm[16..48].*;
}

test "RsipHybridProvider.initInPlace initializes provider without stack return copy" {
    var rng = c.DeterministicRng.init(@splat(0x5a));
    var prov: RsipHybridProvider = undefined;
    prov.initInPlace(.{}, &rng, .{ .allow_software_fallback = true });
    try std.testing.expectEqual(BackendKind.software, prov.backendFor(.sha256));
    try std.testing.expectEqual(@as(u32, 0), prov.scratch_handle.alg);
    try std.testing.expectEqual(@as(u32, 0), prov.scratch_handle.body[259]);
    var digest: [32]u8 = undefined;
    try prov.sha256("abc", &digest);
    try std.testing.expectEqual(@as(u32, 1), prov.stats.sw_fallbacks);
}
