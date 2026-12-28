//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure domain logic for encrypted DFU slot decryption:
//! 148-byte `R8EN` envelope layout and structural validation, image trailer
//! classification (`ROT1` plaintext vs `R8EN` encrypted), overlap guards,
//! RFC 2104 HMAC-SHA256, RFC 5869 HKDF-SHA256, authenticated ECIES-P256 +
//! AES-128-CTR decryption sequencing, and volatile memory zeroization.
//!
//! Crypto primitives (`ecdhP256`, `aes128Ctr`, `sha256`) are injected through a
//! comptime backend contract so the pure logic stays target-agnostic:
//!   - Off-target host builds and unit tests supply `HostCrypto` backed by
//!     real `std.crypto` NIST P-256, AES-128-CTR, and SHA-256.
//!   - Freestanding RA8 targets supply the bootloader's TF-PSA-Crypto
//!     (`p256-m` ECDH + AES-128-CTR) and `ra8_rsip_sha256` callbacks without
//!     pulling Zig's large P-256 / AES tables into the 128 KiB MRAM bank.

const builtin = @import("builtin");
const std = @import("std");
const enc_key = @import("enc_key");

/// Fixed byte lengths matching `ra8_dfu_enc_size_t` in `ra8_rot`.
pub const Size = struct {
    pub const privkey_bytes: u32 = 32;
    pub const pubkey_bytes: u32 = 65;
    pub const reserved_bytes: u32 = 3;
    pub const nonce_random_bytes: u32 = 12;
    pub const nonce_counter_bytes: u32 = 4;
    pub const nonce_iv_bytes: u32 = 16;
    pub const aes_key_bytes: u32 = 16;
    pub const shared_secret_bytes: u32 = 32;
    pub const mac_key_bytes: u32 = 32;
    pub const mac_tag_bytes: u32 = 32;
    pub const sha256_block_bytes: u32 = 64;
    pub const sha256_digest_bytes: u32 = 32;
    pub const hkdf_okm_bytes: u32 = aes_key_bytes + mac_key_bytes; // 48
    pub const envelope_mac_span: u32 = 116;
    pub const envelope_bytes: u32 = 148;
    pub const rot_trailer_bytes: u32 = 116;
};

/// Wire-format constants matching `ra8_dfu_enc_const_t`, `ra8_rot`, and
/// `ra8_dfu`.
pub const Format = struct {
    pub const envelope_magic: u32 = 0x5238_454E; // "R8EN"
    pub const envelope_version: u32 = 1;
    pub const flag_ecies_aes128_ctr: u32 = 0x0000_0001;
    pub const flag_valid_mask: u32 = flag_ecies_aes128_ctr;
    pub const rot_magic: u32 = 0x524F_5431; // "ROT1"
    pub const body_max: u32 = 0x0010_0000; // 1 MiB (k_ra8_rot_body_max)
    pub const slot_img_max: u32 = 0x0006_EFE0; // 444 KiB - 32 B header
    pub const uncompressed_point_tag: u8 = 0x04;
    pub const hkdf_info: []const u8 = "ra8-dfu-ecies-p256-v1";
};

/// Classification of the trailer at `slot_base + body_len`, matching
/// `ra8_dfu_enc_image_kind_t`.
pub const ImageKind = enum(u8) {
    unknown = 0,
    plaintext = 1,
    encrypted = 2,
};

/// 148-byte canonical `R8EN` envelope matching `ra8_dfu_enc_envelope_t`.
pub const Envelope = extern struct {
    magic: u32,
    version: u32,
    flags: u32,
    body_len: u32,
    ephem_pubkey: [Size.pubkey_bytes]u8,
    reserved: [Size.reserved_bytes]u8,
    nonce_iv: [Size.nonce_iv_bytes]u8,
    wrapped_key: [Size.aes_key_bytes]u8,
    mac_tag: [Size.mac_tag_bytes]u8,
};

comptime {
    if (builtin.cpu.arch.endian() != .little) @compileError("R8EN wire layout assumes little-endian CPU");

    if (@sizeOf(ImageKind) != 1) @compileError("ra8_dfu_enc_image_kind_t width");
    if (@backingInt(ImageKind.unknown) != 0) @compileError("img_kind_unknown value");
    if (@backingInt(ImageKind.plaintext) != 1) @compileError("img_kind_plaintext value");
    if (@backingInt(ImageKind.encrypted) != 2) @compileError("img_kind_encrypted value");

    if (@sizeOf(Envelope) != Size.envelope_bytes) @compileError("ra8_dfu_enc_envelope_t size must be 148");
    if (@alignOf(Envelope) != 4) @compileError("ra8_dfu_enc_envelope_t alignment must be 4");
    if (@offsetOf(Envelope, "magic") != 0) @compileError("envelope.magic offset");
    if (@offsetOf(Envelope, "version") != 4) @compileError("envelope.version offset");
    if (@offsetOf(Envelope, "flags") != 8) @compileError("envelope.flags offset");
    if (@offsetOf(Envelope, "body_len") != 12) @compileError("envelope.body_len offset");
    if (@offsetOf(Envelope, "ephem_pubkey") != 16) @compileError("envelope.ephem_pubkey offset");
    if (@offsetOf(Envelope, "reserved") != 81) @compileError("envelope.reserved offset");
    if (@offsetOf(Envelope, "nonce_iv") != 84) @compileError("envelope.nonce_iv offset");
    if (@offsetOf(Envelope, "wrapped_key") != 100) @compileError("envelope.wrapped_key offset");
    if (@offsetOf(Envelope, "mac_tag") != 116) @compileError("envelope.mac_tag offset");
}

/// Structural validation verdict for a 148-byte `R8EN` envelope.
pub const EnvelopeVerdict = enum {
    ok,
    bad_body_len,
    malformed,
};

/// Outcome of the core ECIES-P256 + AES-128-CTR decryption pipeline.
pub const DecryptError = error{
    BadBodyLen,
    MalformedEnvelope,
    InvalidScalar,
    InvalidPeerPoint,
    MacMismatch,
    CryptoFault,
};

/// Volatile byte scrub that the optimizer cannot eliminate as a dead store.
const zeroizeBytes = enc_key.zeroizeBytes;

/// Return true iff every byte in `bytes` equals `value` (constant-length fold).
const allEqualByte = enc_key.allEqualByte;

/// NIST P-256 group order `n` in big-endian byte order (FIPS 186-4).
const p256_order_be = enc_key.p256_order_be;

/// Return true iff `scalar` is a valid NIST P-256 private scalar in `[1, n - 1]`.
const isValidP256Scalar = enc_key.isValidP256Scalar;

/// Constant-time byte comparison; rejects empty or mismatched lengths.
pub fn equalConstantTime(a: []const u8, b: []const u8) bool {
    if (a.len == 0 or a.len != b.len) return false;
    switch (a.len) {
        16 => return std.crypto.timing_safe.eql([16]u8, a[0..16].*, b[0..16].*),
        32 => return std.crypto.timing_safe.eql([32]u8, a[0..32].*, b[0..32].*),
        48 => return std.crypto.timing_safe.eql([48]u8, a[0..48].*, b[0..48].*),
        64 => return std.crypto.timing_safe.eql([64]u8, a[0..64].*, b[0..64].*),
        else => {},
    }
    var diff: u8 = 0;
    for (a, b) |lhs, rhs| diff |= lhs ^ rhs;
    std.mem.doNotOptimizeAway(&diff);
    return diff == 0;
}

/// Classify a 4-byte little-endian magic word at `slot_base + body_len`.
pub fn classifyMagic(magic: u32) ImageKind {
    if (magic == Format.rot_magic) return .plaintext;
    if (magic == Format.envelope_magic) return .encrypted;
    return .unknown;
}

/// Return true iff `[ciphertext][R8EN][ROT1]` fits inside one 444 KiB DFU slot
/// strictly below the 32-byte slot header at `k_ra8_dfu_hdr_offset`.
fn slotFitsEncrypted(body_len: u32) bool {
    const overhead: u32 = Size.envelope_bytes + Size.rot_trailer_bytes;
    return body_len > 0 and body_len <= (Format.slot_img_max - overhead);
}

/// Return true iff two half-open byte intervals `[a, a + a_len)` and
/// `[b, b + b_len)` overlap (overflow-safe).
pub fn rangesOverlap(a_addr: usize, a_len: usize, b_addr: usize, b_len: usize) bool {
    if (a_len == 0 or b_len == 0) return false;
    const a_end = std.math.add(usize, a_addr, a_len) catch return true;
    const b_end = std.math.add(usize, b_addr, b_len) catch return true;
    return a_addr < b_end and b_addr < a_end;
}

/// Validate all structural fields of a 148-byte `R8EN` envelope before any
/// cryptographic operation begins.
pub fn validateEnvelope(env: *const Envelope, expected_body_len: u32) EnvelopeVerdict {
    if (env.magic != Format.envelope_magic or env.version != Format.envelope_version) {
        return .malformed;
    }
    if ((env.flags & ~Format.flag_valid_mask) != 0 or (env.flags & Format.flag_ecies_aes128_ctr) == 0) {
        return .malformed;
    }
    if (expected_body_len == 0 or expected_body_len > Format.body_max or env.body_len != expected_body_len) {
        return .bad_body_len;
    }
    if (env.ephem_pubkey[0] != Format.uncompressed_point_tag) {
        return .malformed;
    }
    if (!allEqualByte(&env.reserved, 0x00)) {
        return .malformed;
    }
    const counter_slice = env.nonce_iv[Size.nonce_random_bytes..Size.nonce_iv_bytes];
    if (!allEqualByte(counter_slice, 0x00)) {
        return .malformed;
    }
    return .ok;
}

/// RFC 2104 HMAC-SHA256 over a single message slice using an injected one-shot
/// SHA-256 function (`fn (data: []const u8, out: *[32]u8) bool`).
///
/// Uses a single fixed 180-byte stack buffer (`64 + envelope_mac_span`) so all
/// HKDF and envelope MAC call sites share one compiled body instead of
/// monomorphizing per message length.
pub fn hmacSha256(
    comptime sha256Fn: fn (data: []const u8, out: *[Size.sha256_digest_bytes]u8) bool,
    key: []const u8,
    msg: []const u8,
    out_mac: *[Size.mac_tag_bytes]u8,
) bool {
    if (msg.len > Size.envelope_mac_span) return false;

    var key_block: [Size.sha256_block_bytes]u8 = @splat(0);
    defer zeroizeBytes(&key_block);

    if (key.len > Size.sha256_block_bytes) {
        var key_hash: [Size.sha256_digest_bytes]u8 = undefined;
        defer zeroizeBytes(&key_hash);
        if (!sha256Fn(key, &key_hash)) return false;
        @memcpy(key_block[0..Size.sha256_digest_bytes], &key_hash);
    } else {
        @memcpy(key_block[0..key.len], key);
    }

    var inner_buf: [Size.sha256_block_bytes + Size.envelope_mac_span]u8 = undefined;
    defer zeroizeBytes(&inner_buf);
    for (0..Size.sha256_block_bytes) |i| {
        inner_buf[i] = key_block[i] ^ 0x36;
    }
    @memcpy(inner_buf[Size.sha256_block_bytes .. Size.sha256_block_bytes + msg.len], msg);

    var inner_digest: [Size.sha256_digest_bytes]u8 = undefined;
    defer zeroizeBytes(&inner_digest);
    if (!sha256Fn(inner_buf[0 .. Size.sha256_block_bytes + msg.len], &inner_digest)) return false;

    var outer_buf: [Size.sha256_block_bytes + Size.sha256_digest_bytes]u8 = undefined;
    defer zeroizeBytes(&outer_buf);
    for (0..Size.sha256_block_bytes) |i| {
        outer_buf[i] = key_block[i] ^ 0x5C;
    }
    @memcpy(outer_buf[Size.sha256_block_bytes..], &inner_digest);

    return sha256Fn(&outer_buf, out_mac);
}

/// RFC 5869 HKDF-SHA256 deriving 48 bytes (`K_enc (16 B) || K_mac (32 B)`)
/// with empty salt (`0x00^32` per RFC 5869 Sec 2.2) and `Format.hkdf_info`.
fn deriveEciesKeys(
    comptime sha256Fn: fn (data: []const u8, out: *[Size.sha256_digest_bytes]u8) bool,
    shared_z: *const [Size.shared_secret_bytes]u8,
    out_okm: *[Size.hkdf_okm_bytes]u8,
) bool {
    const zero_salt: [Size.sha256_digest_bytes]u8 = @splat(0);
    var prk: [Size.sha256_digest_bytes]u8 = undefined;
    defer zeroizeBytes(&prk);

    if (!hmacSha256(sha256Fn, &zero_salt, shared_z, &prk)) {
        return false;
    }

    // T(1) = HMAC-SHA256(PRK, info || 0x01)
    const info = Format.hkdf_info;
    var t1_in: [info.len + 1]u8 = undefined;
    defer zeroizeBytes(&t1_in);
    @memcpy(t1_in[0..info.len], info);
    t1_in[info.len] = 0x01;

    var t1: [Size.sha256_digest_bytes]u8 = undefined;
    defer zeroizeBytes(&t1);
    if (!hmacSha256(sha256Fn, &prk, &t1_in, &t1)) {
        return false;
    }

    // T(2) = HMAC-SHA256(PRK, T(1) || info || 0x02)
    var t2_in: [Size.sha256_digest_bytes + info.len + 1]u8 = undefined;
    defer zeroizeBytes(&t2_in);
    @memcpy(t2_in[0..Size.sha256_digest_bytes], &t1);
    @memcpy(t2_in[Size.sha256_digest_bytes .. Size.sha256_digest_bytes + info.len], info);
    t2_in[Size.sha256_digest_bytes + info.len] = 0x02;

    var t2: [Size.sha256_digest_bytes]u8 = undefined;
    defer zeroizeBytes(&t2);
    if (!hmacSha256(sha256Fn, &prk, &t2_in, &t2)) {
        return false;
    }

    // OKM = T(1) (32 B) || T(2)[0..16] (16 B) = 48 B -> K_enc (16 B) || K_mac (32 B).
    @memcpy(out_okm[0..Size.sha256_digest_bytes], &t1);
    @memcpy(out_okm[Size.sha256_digest_bytes..Size.hkdf_okm_bytes], t2[0 .. Size.hkdf_okm_bytes - Size.sha256_digest_bytes]);
    return true;
}

/// Core authenticated ECIES-P256 + AES-128-CTR decryption pipeline.
///
/// `Backend` must expose:
///   - `fn ecdhP256(secret_scalar: *const [32]u8, peer_pubkey: *const [65]u8, out_shared: *[32]u8) enum { ok, invalid_point, fault }`
///   - `fn aes128Ctr(key: *const [16]u8, iv: *const [16]u8, input: []const u8, output: []u8) bool`
///   - `fn sha256(data: []const u8, out: *[32]u8) bool`
///
/// Guarantees:
///   - Rejects malformed envelope / bad scalar before calling ECDH.
///   - Verifies envelope HMAC-SHA256 in constant time BEFORE calling AES-128-CTR
///     or writing a single byte of `out_plaintext`.
///   - Zeroizes every derived secret (`Z`, `K_enc`, `K_mac`, `K_img`, `expected_mac`)
///     on every exit path.
///   - Zeroizes `out_plaintext` on any AES-CTR fault.
pub fn decryptBody(
    comptime Backend: type,
    ciphertext: []const u8,
    envelope: *const Envelope,
    device_secret_scalar: *const [Size.privkey_bytes]u8,
    out_plaintext: []u8,
) DecryptError!void {
    if (ciphertext.len == 0 or ciphertext.len > Format.body_max or out_plaintext.len != ciphertext.len) {
        return error.BadBodyLen;
    }
    const body_len: u32 = @intCast(ciphertext.len);
    switch (validateEnvelope(envelope, body_len)) {
        .ok => {},
        .bad_body_len => return error.BadBodyLen,
        .malformed => return error.MalformedEnvelope,
    }
    if (!isValidP256Scalar(device_secret_scalar)) {
        return error.InvalidScalar;
    }

    // 1. ECDH shared secret Z = ECDH(d_dev, Q_e) (also validates Q_e on P-256).
    var shared_z: [Size.shared_secret_bytes]u8 = undefined;
    defer zeroizeBytes(&shared_z);
    switch (Backend.ecdhP256(device_secret_scalar, &envelope.ephem_pubkey, &shared_z)) {
        .ok => {},
        .invalid_point => return error.InvalidPeerPoint,
        .fault => return error.CryptoFault,
    }
    if (allEqualByte(&shared_z, 0x00)) {
        return error.InvalidPeerPoint;
    }

    // 2. HKDF-SHA256 -> K_enc (16 B) || K_mac (32 B).
    var okm: [Size.hkdf_okm_bytes]u8 = undefined;
    defer zeroizeBytes(&okm);
    if (!deriveEciesKeys(Backend.sha256, &shared_z, &okm)) {
        return error.CryptoFault;
    }
    const k_enc: *const [Size.aes_key_bytes]u8 = okm[0..Size.aes_key_bytes];
    const k_mac: []const u8 = okm[Size.aes_key_bytes..Size.hkdf_okm_bytes];

    // 3. Constant-time HMAC-SHA256 over envelope[0..116) BEFORE key unwrap / SRAM write.
    const env_bytes: *const [Size.envelope_bytes]u8 = @ptrCast(envelope);
    var expected_mac: [Size.mac_tag_bytes]u8 = undefined;
    defer zeroizeBytes(&expected_mac);
    if (!hmacSha256(Backend.sha256, k_mac, env_bytes[0..Size.envelope_mac_span], &expected_mac)) {
        return error.CryptoFault;
    }
    if (!equalConstantTime(&expected_mac, &envelope.mac_tag)) {
        return error.MacMismatch;
    }

    // 4. Unwrap K_img = AES-128-CTR(K_enc, iv = 0^16, wrapped_key).
    const zero_iv: [Size.nonce_iv_bytes]u8 = @splat(0);
    var k_img: [Size.aes_key_bytes]u8 = undefined;
    defer zeroizeBytes(&k_img);
    if (!Backend.aes128Ctr(k_enc, &zero_iv, &envelope.wrapped_key, &k_img)) {
        return error.CryptoFault;
    }

    // 5. Decrypt ciphertext directly into out_plaintext (SRAM run window).
    if (!Backend.aes128Ctr(&k_img, &envelope.nonce_iv, ciphertext, out_plaintext)) {
        zeroizeBytes(out_plaintext);
        return error.CryptoFault;
    }
}

/// Real host-side crypto backend backed by Zig `std.crypto` (NIST P-256,
/// AES-128-CTR with 128-bit big-endian counter carry, and SHA-256).
/// Compiled only on non-freestanding targets so freestanding ARM images never
/// link Zig's P-256 / AES lookup tables.
pub const HostCrypto = struct {
    pub const EcdhStatus = enum { ok, invalid_point, fault };

    pub fn ecdhP256(
        secret_scalar: *const [Size.privkey_bytes]u8,
        peer_pubkey: *const [Size.pubkey_bytes]u8,
        out_shared: *[Size.shared_secret_bytes]u8,
    ) EcdhStatus {
        const P256 = std.crypto.ecc.P256;
        const point = P256.fromSec1(peer_pubkey) catch return .invalid_point;
        point.rejectIdentity() catch return .invalid_point;
        var shared_point = point.mul(secret_scalar.*, .big) catch return .invalid_point;
        defer zeroizeBytes(std.mem.asBytes(&shared_point));
        var affine = shared_point.affineCoordinates();
        defer zeroizeBytes(std.mem.asBytes(&affine));
        out_shared.* = affine.x.toBytes(.big);
        return .ok;
    }

    pub fn aes128Ctr(
        key: *const [Size.aes_key_bytes]u8,
        iv: *const [Size.nonce_iv_bytes]u8,
        input: []const u8,
        output: []u8,
    ) bool {
        if (input.len != output.len) return false;
        var enc = std.crypto.core.aes.Aes128.initEnc(key.*);
        defer std.crypto.secureZero(u8, std.mem.asBytes(&enc));

        var counter: [Size.nonce_iv_bytes]u8 = iv.*;
        defer zeroizeBytes(&counter);

        var keystream: [Size.nonce_iv_bytes]u8 = undefined;
        defer zeroizeBytes(&keystream);

        var off: usize = 0;
        while (off < input.len) : (off += Size.nonce_iv_bytes) {
            enc.encrypt(&keystream, &counter);
            const chunk_len = @min(Size.nonce_iv_bytes, input.len - off);
            for (0..chunk_len) |i| {
                output[off + i] = input[off + i] ^ keystream[i];
            }
            // NIST SP 800-38A / OpenSSL big-endian 128-bit counter increment.
            var idx: usize = Size.nonce_iv_bytes;
            while (idx > 0) {
                idx -= 1;
                const next = @addWithOverflow(counter[idx], 1);
                counter[idx] = next[0];
                if (next[1] == 0) break;
            }
        }
        return true;
    }

    pub fn sha256(data: []const u8, out: *[Size.sha256_digest_bytes]u8) bool {
        std.crypto.hash.sha2.Sha256.hash(data, out, .{});
        return true;
    }
};

const dec = @This();

fn hexToBytes(comptime N: usize, comptime hex: []const u8) [N]u8 {
    comptime {
        if (hex.len != N * 2) @compileError("hex string length mismatch");
    }
    var out: [N]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, hex) catch unreachable;
    return out;
}

// Golden interop vector pinned identically in scripts/secrets/test_dfu_image_encrypt.py.
const golden_d_dev = hexToBytes(32, "3b1142557a8901ce44229910abcdef01123456789abcdef0fedcba9876543210");
const golden_q_e = hexToBytes(
    65,
    "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f" ++
        "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299",
);
const golden_shared_z = hexToBytes(32, "3c9dc8ac863f54a9d2bdd3caef588ee9b485f22d9e59ebf95b6e7b40ba4e2e7b");
const golden_k_enc = hexToBytes(16, "16bf772ce4647324d1c2aed3ba91c5be");
const golden_k_mac = hexToBytes(32, "50a26ef2a2a0ca6e7cdcf6396cbc3a66464aa67f04c483793794479999295fab");
const golden_k_img = hexToBytes(16, "00112233445566778899aabbccddeeff");
const golden_nonce_iv = hexToBytes(16, "a0a1a2a3a4a5a6a7a8a9aaab00000000");
const golden_wrapped_key = hexToBytes(16, "a6208134896b18293178fe3b635df400");
const golden_mac_tag = hexToBytes(32, "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8");
const golden_envelope_raw = hexToBytes(
    148,
    "4e453852010000000100000040000000" ++
        "0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29f" ++
        "b67903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299" ++
        "000000" ++
        "a0a1a2a3a4a5a6a7a8a9aaab00000000" ++
        "a6208134896b18293178fe3b635df400" ++
        "6705d12405b31a7c8d5d3f7d9dc96189c189e93b0cf43f13e0d34fe637dbfef8",
);
const golden_plaintext = hexToBytes(
    64,
    "05101b26313c47525d68737e89949faab5c0cbd6e1ecf7020d18232e39444f5a" ++
        "65707b86919ca7b2bdc8d3dee9f4ff0a15202b36414c57626d78838e99a4afba",
);
const golden_ciphertext = hexToBytes(
    64,
    "9df8ea74231a7f6e3c3a6258a0012502f7ce43571593a842eb71789501689724" ++
        "667cfe711ef37062b6a41bc17e97c9b4c41361c74fb80453325ea7b13718b234",
);

fn goldenEnvelope() dec.Envelope {
    var env: dec.Envelope = undefined;
    @memcpy(std.mem.asBytes(&env), &golden_envelope_raw);
    return env;
}

test "golden ECIES-P256 + HKDF-SHA256 + HMAC-SHA256 + AES-128-CTR vector matches bit-for-bit" {
    const env = goldenEnvelope();
    try std.testing.expectEqual(dec.EnvelopeVerdict.ok, dec.validateEnvelope(&env, 64));
    try std.testing.expectEqualSlices(u8, &golden_q_e, &env.ephem_pubkey);
    try std.testing.expectEqualSlices(u8, &golden_nonce_iv, &env.nonce_iv);
    try std.testing.expectEqualSlices(u8, &golden_wrapped_key, &env.wrapped_key);
    try std.testing.expectEqualSlices(u8, &golden_mac_tag, &env.mac_tag);

    // Step-by-step intermediate parity with scripts/secrets/test_dfu_image_encrypt.py.
    var z: [32]u8 = undefined;
    try std.testing.expectEqual(
        dec.HostCrypto.EcdhStatus.ok,
        dec.HostCrypto.ecdhP256(&golden_d_dev, &golden_q_e, &z),
    );
    try std.testing.expectEqualSlices(u8, &golden_shared_z, &z);

    var okm: [48]u8 = undefined;
    try std.testing.expect(dec.deriveEciesKeys(dec.HostCrypto.sha256, &z, &okm));
    try std.testing.expectEqualSlices(u8, &golden_k_enc, okm[0..16]);
    try std.testing.expectEqualSlices(u8, &golden_k_mac, okm[16..48]);

    var mac: [32]u8 = undefined;
    try std.testing.expect(dec.hmacSha256(
        dec.HostCrypto.sha256,
        okm[16..48],
        golden_envelope_raw[0..dec.Size.envelope_mac_span],
        &mac,
    ));
    try std.testing.expectEqualSlices(u8, &golden_mac_tag, &mac);

    var k_img: [16]u8 = undefined;
    const zero_iv: [16]u8 = @splat(0);
    try std.testing.expect(dec.HostCrypto.aes128Ctr(okm[0..16], &zero_iv, &golden_wrapped_key, &k_img));
    try std.testing.expectEqualSlices(u8, &golden_k_img, &k_img);

    // Full decryptBody pipeline recovery.
    var plaintext: [64]u8 = @splat(0xCC);
    try dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &plaintext);
    try std.testing.expectEqualSlices(u8, &golden_plaintext, &plaintext);
}

test "wrong device key fails fast on HMAC without invoking AES-CTR or writing plaintext" {
    const CountingCrypto = struct {
        var aes_calls: u32 = 0;

        pub fn ecdhP256(
            secret_scalar: *const [32]u8,
            peer_pubkey: *const [65]u8,
            out_shared: *[32]u8,
        ) dec.HostCrypto.EcdhStatus {
            return dec.HostCrypto.ecdhP256(secret_scalar, peer_pubkey, out_shared);
        }

        pub fn aes128Ctr(key: *const [16]u8, iv: *const [16]u8, input: []const u8, output: []u8) bool {
            aes_calls += 1;
            return dec.HostCrypto.aes128Ctr(key, iv, input, output);
        }

        pub fn sha256(data: []const u8, out: *[32]u8) bool {
            return dec.HostCrypto.sha256(data, out);
        }
    };

    CountingCrypto.aes_calls = 0;
    const env = goldenEnvelope();
    var wrong_key = golden_d_dev;
    wrong_key[31] ^= 0x01;

    var out: [64]u8 = @splat(0xA5);
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(CountingCrypto, &golden_ciphertext, &env, &wrong_key, &out),
    );
    try std.testing.expectEqual(@as(u32, 0), CountingCrypto.aes_calls);
    try std.testing.expect(dec.allEqualByte(&out, 0xA5));
}

test "envelope structural validation rejects bad magic, version, flags, body_len, prefix, reserved, and counter" {
    const good = goldenEnvelope();
    try std.testing.expectEqual(dec.EnvelopeVerdict.ok, dec.validateEnvelope(&good, 64));

    var bad = good;
    bad.magic ^= 1;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.version = 2;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.flags = 0;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.flags = dec.Format.flag_ecies_aes128_ctr | 0x02;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.body_len = 32;
    try std.testing.expectEqual(dec.EnvelopeVerdict.bad_body_len, dec.validateEnvelope(&bad, 64));
    try std.testing.expectEqual(dec.EnvelopeVerdict.bad_body_len, dec.validateEnvelope(&good, 0));
    try std.testing.expectEqual(dec.EnvelopeVerdict.bad_body_len, dec.validateEnvelope(&good, dec.Format.body_max + 1));

    bad = good;
    bad.ephem_pubkey[0] = 0x02;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.reserved[1] = 0xFF;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));

    bad = good;
    bad.nonce_iv[15] = 0x01;
    try std.testing.expectEqual(dec.EnvelopeVerdict.malformed, dec.validateEnvelope(&bad, 64));
}

test "off-curve ephemeral pubkey and tampered envelope metadata fail closed" {
    var env = goldenEnvelope();
    var out: [64]u8 = @splat(0x55);

    // Off-curve point (valid 0x04 prefix, flipped Y LSB).
    env.ephem_pubkey[64] ^= 0x01;
    try std.testing.expectError(
        error.InvalidPeerPoint,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Tampered wrapped_key fails HMAC check.
    env = goldenEnvelope();
    env.wrapped_key[0] ^= 0x80;
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Tampered mac_tag fails HMAC check.
    env = goldenEnvelope();
    env.mac_tag[31] ^= 0x01;
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Tampered nonce fails HMAC check.
    env = goldenEnvelope();
    env.nonce_iv[0] ^= 0x01;
    try std.testing.expectError(
        error.MacMismatch,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &golden_d_dev, &out),
    );

    // Invalid device scalar (0 or >= n) fails before ECDH.
    env = goldenEnvelope();
    const zero_scalar: [32]u8 = @splat(0);
    try std.testing.expectError(
        error.InvalidScalar,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &zero_scalar, &out),
    );
    try std.testing.expectError(
        error.InvalidScalar,
        dec.decryptBody(dec.HostCrypto, &golden_ciphertext, &env, &dec.p256_order_be, &out),
    );
}

test "AES-CTR multi-block and non-16-byte-multiple round-trip and counter carry" {
    var pt: [533]u8 = undefined;
    for (&pt, 0..) |*b, i| b.* = @truncate(i *% 37 +% 11);

    var ct: [533]u8 = undefined;
    var recovered: [533]u8 = undefined;

    // Exercise carry across low counter byte (0xFF -> 0x00, next byte +1).
    const iv = [16]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 0, 0, 0, 0xFE };
    try std.testing.expect(dec.HostCrypto.aes128Ctr(&golden_k_img, &iv, &pt, &ct));
    try std.testing.expect(!std.mem.eql(u8, &pt, &ct));
    try std.testing.expect(dec.HostCrypto.aes128Ctr(&golden_k_img, &iv, &ct, &recovered));
    try std.testing.expectEqualSlices(u8, &pt, &recovered);
}

test "classifyMagic, slotFitsEncrypted, rangesOverlap, and zeroizeBytes" {
    try std.testing.expectEqual(dec.ImageKind.plaintext, dec.classifyMagic(dec.Format.rot_magic));
    try std.testing.expectEqual(dec.ImageKind.encrypted, dec.classifyMagic(dec.Format.envelope_magic));
    try std.testing.expectEqual(dec.ImageKind.unknown, dec.classifyMagic(0xDEAD_BEEF));

    const max_enc_body = dec.Format.slot_img_max - dec.Size.envelope_bytes - dec.Size.rot_trailer_bytes;
    try std.testing.expect(!dec.slotFitsEncrypted(0));
    try std.testing.expect(dec.slotFitsEncrypted(32));
    try std.testing.expect(dec.slotFitsEncrypted(max_enc_body));
    try std.testing.expect(!dec.slotFitsEncrypted(max_enc_body + 1));

    try std.testing.expect(!dec.rangesOverlap(0x1000, 64, 0x1040, 64));
    try std.testing.expect(!dec.rangesOverlap(0x1040, 64, 0x1000, 64));
    try std.testing.expect(dec.rangesOverlap(0x1000, 64, 0x103F, 64));
    try std.testing.expect(dec.rangesOverlap(0x1000, 64, 0x1000, 64));

    var scratch: [32]u8 = @splat(0xEE);
    dec.zeroizeBytes(&scratch);
    try std.testing.expect(dec.allEqualByte(&scratch, 0x00));
}
