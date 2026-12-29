//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig ROT1 ECDSA-P256 SHA-256 trailer generator and verifier matching
//! libs/security/ra8_rot/src/internal/rot.zig (version-bound signed material:
//! ECDSA-P256(SHA-256(u32le(img_version) || SHA-256(body)))).

const std = @import("std");

pub const Ecdsa = std.crypto.sign.ecdsa.EcdsaP256Sha256;
pub const rot_magic: u32 = 0x524F5431; // "ROT1"
pub const rot_version: u32 = 1;
pub const body_max: u32 = 0x00100000;
pub const trailer_bytes: usize = 116;

pub const RotTrailer = extern struct {
    magic: u32,
    version: u32,
    img_version: u32,
    body_len: u32,
    sig_len: u32,
    digest: [32]u8,
    sig: [64]u8,
};

pub const VerifiedTrailer = struct {
    img_version: u32,
    body_len: u32,
    digest: [32]u8,
};

comptime {
    if (@sizeOf(RotTrailer) != trailer_bytes) @compileError("RotTrailer size must be 116");
}

/// Build the 36-byte version-bound signed material `u32le(img_version) || digest`,
/// matching `libs/security/ra8_rot/src/internal/rot.zig::signedMaterial`.
pub fn signedMaterial(img_version: u32, digest: [32]u8) [36]u8 {
    var combined: [36]u8 = undefined;
    std.mem.writeInt(u32, combined[0..4], img_version, .little);
    @memcpy(combined[4..36], &digest);
    return combined;
}

pub fn buildSignedImage(
    allocator: std.mem.Allocator,
    secret_scalar32: [32]u8,
    body: []const u8,
    img_version: u32,
    io: std.Io,
) ![]u8 {
    if (body.len == 0 or body.len > body_max) return error.BadBodyLen;
    var sk = try Ecdsa.SecretKey.fromBytes(secret_scalar32);
    defer std.crypto.secureZero(u8, std.mem.asBytes(&sk));
    var kp = try Ecdsa.KeyPair.fromSecretKey(sk);
    defer std.crypto.secureZero(u8, std.mem.asBytes(&kp));

    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(body, &digest, .{});

    const material = signedMaterial(img_version, digest);
    var noise: [Ecdsa.noise_length]u8 = undefined;
    defer std.crypto.secureZero(u8, &noise);
    io.random(&noise);
    const sig = try kp.sign(&material, noise);

    var trailer: [trailer_bytes]u8 = undefined;
    std.mem.writeInt(u32, trailer[0..4], rot_magic, .little);
    std.mem.writeInt(u32, trailer[4..8], rot_version, .little);
    std.mem.writeInt(u32, trailer[8..12], img_version, .little);
    std.mem.writeInt(u32, trailer[12..16], @intCast(body.len), .little);
    std.mem.writeInt(u32, trailer[16..20], 64, .little);
    @memcpy(trailer[20..52], &digest);
    @memcpy(trailer[52..116], &sig.toBytes());

    const out = try allocator.alloc(u8, body.len + trailer_bytes);
    @memcpy(out[0..body.len], body);
    @memcpy(out[body.len..], &trailer);
    return out;
}

pub fn parseTrailer(tr: []const u8, expected_body_len: ?usize) !RotTrailer {
    if (tr.len != trailer_bytes) return error.BadTrailer;
    const magic = std.mem.readInt(u32, tr[0..4], .little);
    const version = std.mem.readInt(u32, tr[4..8], .little);
    const img_version = std.mem.readInt(u32, tr[8..12], .little);
    const hdr_body_len = std.mem.readInt(u32, tr[12..16], .little);
    const sig_len = std.mem.readInt(u32, tr[16..20], .little);
    if (magic != rot_magic or version != rot_version or sig_len != 64) {
        return error.BadTrailer;
    }
    if (hdr_body_len == 0 or hdr_body_len > body_max) return error.BadBodyLen;
    if (expected_body_len) |want| {
        if (hdr_body_len != want) return error.BadBodyLen;
    }
    var parsed: RotTrailer = .{
        .magic = magic,
        .version = version,
        .img_version = img_version,
        .body_len = hdr_body_len,
        .sig_len = sig_len,
        .digest = undefined,
        .sig = undefined,
    };
    @memcpy(&parsed.digest, tr[20..52]);
    @memcpy(&parsed.sig, tr[52..116]);
    return parsed;
}

pub fn verifyTrailerDigest(body: []const u8, tr: []const u8) !VerifiedTrailer {
    if (body.len == 0 or body.len > body_max) return error.BadBodyLen;
    const parsed = try parseTrailer(tr, body.len);
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(body, &digest, .{});
    if (!std.crypto.timing_safe.eql([32]u8, digest, parsed.digest)) {
        return error.DigestMismatch;
    }
    return .{
        .img_version = parsed.img_version,
        .body_len = parsed.body_len,
        .digest = digest,
    };
}

pub fn verifySignedImage(pubkey65: [65]u8, signed_image: []const u8) !VerifiedTrailer {
    if (signed_image.len <= trailer_bytes) return error.TooShort;
    const body_len = signed_image.len - trailer_bytes;
    const body = signed_image[0..body_len];
    const tr = signed_image[body_len..];

    const info = try verifyTrailerDigest(body, tr);
    const material = signedMaterial(info.img_version, info.digest);

    const pk = try Ecdsa.PublicKey.fromSec1(&pubkey65);
    var sig_bytes: [64]u8 = undefined;
    @memcpy(&sig_bytes, tr[52..116]);
    const sig = Ecdsa.Signature.fromBytes(sig_bytes);
    try sig.verify(&material, pk);
    return info;
}
