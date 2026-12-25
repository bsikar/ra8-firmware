//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig ECIES-P256 + HKDF-SHA256 + HMAC-SHA256 + AES-128-CTR R8EN
//! encryptor/decryptor matching scripts/secrets/dfu_image_encrypt.py byte-for-bit.

const std = @import("std");
const rot_sign = @import("rot_sign.zig");

pub const envelope_magic: u32 = 0x5238454E; // "R8EN"
pub const envelope_version: u32 = 1;
pub const flag_ecies_aes128_ctr: u32 = 0x00000001;
pub const envelope_mac_span: usize = 116;
pub const envelope_bytes: usize = 148;
pub const hkdf_info = "ra8-dfu-ecies-p256-v1";
pub const max_seed_attempts: usize = 256;

pub const MaterialOverride = struct {
    k_img: ?[16]u8 = null,
    nonce12: ?[12]u8 = null,
    ephem_scalar: ?[32]u8 = null,
};

pub fn parseHex(comptime N: usize, hex: []const u8) ![N]u8 {
    const clean = if (std.mem.startsWith(u8, hex, "0x") or std.mem.startsWith(u8, hex, "0X")) hex[2..] else hex;
    if (clean.len != N * 2) return error.InvalidHexLen;
    var out: [N]u8 = undefined;
    _ = try std.fmt.hexToBytes(&out, clean);
    return out;
}

pub fn aes128Ctr(key: [16]u8, iv: [16]u8, input: []const u8, output: []u8) void {
    var ctx = std.crypto.core.aes.Aes128.initEnc(key);
    defer std.crypto.secureZero(u8, std.mem.asBytes(&ctx));
    var ctr: [16]u8 = iv;
    defer std.crypto.secureZero(u8, &ctr);
    var ks: [16]u8 = undefined;
    defer std.crypto.secureZero(u8, &ks);
    var off: usize = 0;
    while (off < input.len) : (off += 16) {
        ctx.encrypt(&ks, &ctr);
        const n = @min(16, input.len - off);
        for (0..n) |i| output[off + i] = input[off + i] ^ ks[i];
        var idx: usize = 16;
        while (idx > 0) {
            idx -= 1;
            const res = @addWithOverflow(ctr[idx], 1);
            ctr[idx] = res[0];
            if (res[1] == 0) break;
        }
    }
}

fn hkdfSha256Derive(shared_z: [32]u8) [48]u8 {
    const zero_salt: [32]u8 = @splat(0);
    const prk = std.crypto.kdf.hkdf.HkdfSha256.extract(&zero_salt, &shared_z);
    var okm: [48]u8 = undefined;
    std.crypto.kdf.hkdf.HkdfSha256.expand(&okm, hkdf_info, prk);
    return okm;
}

fn deriveSeededScalar(seed: []const u8) ![32]u8 {
    const Hmac = std.crypto.auth.hmac.sha2.HmacSha256;
    for (0..max_seed_attempts) |counter| {
        var hmac = Hmac.init(seed);
        hmac.update("ra8-dfu-enc-seed:ephem:");
        var ctr_be: [4]u8 = undefined;
        std.mem.writeInt(u32, &ctr_be, @intCast(counter), .big);
        hmac.update(&ctr_be);
        var cand: [32]u8 = undefined;
        hmac.final(&cand);
        if (std.crypto.ecc.P256.basePoint.mul(cand, .big)) |_| {
            return cand;
        } else |_| {}
    }
    return error.SeedScalarFailed;
}

pub fn encryptBody(
    allocator: std.mem.Allocator,
    plaintext: []const u8,
    device_pubkey65: [65]u8,
    enc_seed: ?[]const u8,
    override: MaterialOverride,
    io: std.Io,
) !struct { ciphertext: []u8, envelope: [envelope_bytes]u8 } {
    if (plaintext.len == 0 or plaintext.len > rot_sign.body_max) return error.BadBodyLen;
    const dev_pt = try std.crypto.ecc.P256.fromSec1(&device_pubkey65);
    const Hmac = std.crypto.auth.hmac.sha2.HmacSha256;

    var k_img: [16]u8 = undefined;
    defer std.crypto.secureZero(u8, &k_img);
    var nonce12: [12]u8 = undefined;
    var ephem_scalar: [32]u8 = undefined;
    defer std.crypto.secureZero(u8, &ephem_scalar);
    if (enc_seed) |seed| {
        if (seed.len < 16) return error.ShortSeed;
        if (override.k_img) |v| k_img = v else {
            var mac: [32]u8 = undefined;
            Hmac.create(&mac, "ra8-dfu-enc-seed:k_img", seed);
            @memcpy(&k_img, mac[0..16]);
        }
        if (override.nonce12) |v| nonce12 = v else {
            var mac: [32]u8 = undefined;
            Hmac.create(&mac, "ra8-dfu-enc-seed:nonce", seed);
            @memcpy(&nonce12, mac[0..12]);
        }
        ephem_scalar = override.ephem_scalar orelse try deriveSeededScalar(seed);
    } else {
        if (override.k_img) |v| k_img = v else io.random(&k_img);
        if (override.nonce12) |v| nonce12 = v else io.random(&nonce12);
        ephem_scalar = override.ephem_scalar orelse blk: {
            var s: [32]u8 = undefined;
            while (true) {
                io.random(&s);
                if (std.crypto.ecc.P256.basePoint.mul(s, .big)) |_| break :blk s else |_| {}
            }
        };
    }

    const ephem_pt = try std.crypto.ecc.P256.basePoint.mul(ephem_scalar, .big);
    const ephem_pub65 = ephem_pt.toUncompressedSec1();
    const shared_pt = try dev_pt.mul(ephem_scalar, .big);
    var shared_z = shared_pt.affineCoordinates().x.toBytes(.big);
    defer std.crypto.secureZero(u8, &shared_z);

    var okm = hkdfSha256Derive(shared_z);
    defer std.crypto.secureZero(u8, &okm);
    var k_enc: [16]u8 = undefined;
    defer std.crypto.secureZero(u8, &k_enc);
    @memcpy(&k_enc, okm[0..16]);
    const k_mac = okm[16..48];

    var wrapped_key: [16]u8 = undefined;
    aes128Ctr(k_enc, @splat(0), &k_img, &wrapped_key);

    var nonce_iv: [16]u8 = @splat(0);
    @memcpy(nonce_iv[0..12], &nonce12);

    var env: [envelope_bytes]u8 = @splat(0);
    std.mem.writeInt(u32, env[0..4], envelope_magic, .little);
    std.mem.writeInt(u32, env[4..8], envelope_version, .little);
    std.mem.writeInt(u32, env[8..12], flag_ecies_aes128_ctr, .little);
    std.mem.writeInt(u32, env[12..16], @intCast(plaintext.len), .little);
    @memcpy(env[16..81], &ephem_pub65);
    @memcpy(env[84..100], &nonce_iv);
    @memcpy(env[100..116], &wrapped_key);

    var tag: [32]u8 = undefined;
    Hmac.create(&tag, env[0..envelope_mac_span], k_mac);
    @memcpy(env[116..148], &tag);

    const ct = try allocator.alloc(u8, plaintext.len);
    aes128Ctr(k_img, nonce_iv, plaintext, ct);
    return .{ .ciphertext = ct, .envelope = env };
}

pub fn decryptBody(
    allocator: std.mem.Allocator,
    ciphertext: []const u8,
    env: *const [envelope_bytes]u8,
    device_priv32: [32]u8,
) ![]u8 {
    if (std.mem.readInt(u32, env[0..4], .little) != envelope_magic) return error.BadEnvelopeMagic;
    if (std.mem.readInt(u32, env[4..8], .little) != envelope_version) return error.BadEnvelopeVersion;
    if (std.mem.readInt(u32, env[8..12], .little) != flag_ecies_aes128_ctr) return error.UnsupportedFlags;
    const body_len = std.mem.readInt(u32, env[12..16], .little);
    if (ciphertext.len != body_len) return error.BodyLenMismatch;
    var q_e: [65]u8 = undefined;
    @memcpy(&q_e, env[16..81]);
    const pt_e = try std.crypto.ecc.P256.fromSec1(&q_e);
    var shared_z = (try pt_e.mul(device_priv32, .big)).affineCoordinates().x.toBytes(.big);
    defer std.crypto.secureZero(u8, &shared_z);

    var okm = hkdfSha256Derive(shared_z);
    defer std.crypto.secureZero(u8, &okm);
    var k_enc: [16]u8 = undefined;
    defer std.crypto.secureZero(u8, &k_enc);
    @memcpy(&k_enc, okm[0..16]);
    const k_mac = okm[16..48];

    var expected_mac: [32]u8 = undefined;
    std.crypto.auth.hmac.sha2.HmacSha256.create(&expected_mac, env[0..envelope_mac_span], k_mac);
    if (!std.crypto.timing_safe.eql([32]u8, expected_mac, env[116..148].*)) return error.MacMismatch;

    var k_img: [16]u8 = undefined;
    aes128Ctr(k_enc, @splat(0), env[100..116], &k_img);
    const pt = try allocator.alloc(u8, ciphertext.len);
    aes128Ctr(k_img, env[84..100].*, ciphertext, pt);
    return pt;
}

pub fn encryptSignedImage(
    allocator: std.mem.Allocator,
    signed_image: []const u8,
    device_pubkey65: [65]u8,
    enc_seed: ?[]const u8,
    io: std.Io,
) ![]u8 {
    if (signed_image.len <= rot_sign.trailer_bytes) return error.TooShort;
    const body_len = signed_image.len - rot_sign.trailer_bytes;
    const enc = try encryptBody(allocator, signed_image[0..body_len], device_pubkey65, enc_seed, .{}, io);
    defer allocator.free(enc.ciphertext);

    const out = try allocator.alloc(u8, body_len + envelope_bytes + rot_sign.trailer_bytes);
    @memcpy(out[0..body_len], enc.ciphertext);
    @memcpy(out[body_len .. body_len + envelope_bytes], &enc.envelope);
    @memcpy(out[body_len + envelope_bytes ..], signed_image[body_len..]);
    return out;
}
