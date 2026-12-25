//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig ROT1 ECDSA-P256 SHA-256 trailer generator and verifier matching
//! libs/security/ra8_rot/src/internal/rot.zig and scripts/secrets/rot_sign.py.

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

comptime {
    if (@sizeOf(RotTrailer) != trailer_bytes) @compileError("RotTrailer size must be 116");
}

pub fn buildSignedImage(
    allocator: std.mem.Allocator,
    priv_scalar32: [32]u8,
    body: []const u8,
    img_version: u32,
    io: std.Io,
) ![]u8 {
    if (body.len == 0 or body.len > body_max) return error.BadBodyLen;
    const sk = try Ecdsa.SecretKey.fromBytes(priv_scalar32);
    const kp = try Ecdsa.KeyPair.fromSecretKey(sk);

    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(body, &digest, .{});

    var noise: [Ecdsa.noise_length]u8 = undefined;
    io.random(&noise);
    const sig = try kp.sign(body, noise);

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

pub fn verifySignedImage(pubkey65: [65]u8, signed_image: []const u8) !void {
    if (signed_image.len <= trailer_bytes) return error.TooShort;
    const body_len = signed_image.len - trailer_bytes;
    const body = signed_image[0..body_len];
    const tr = signed_image[body_len..];

    const magic = std.mem.readInt(u32, tr[0..4], .little);
    const version = std.mem.readInt(u32, tr[4..8], .little);
    const hdr_body_len = std.mem.readInt(u32, tr[12..16], .little);
    const sig_len = std.mem.readInt(u32, tr[16..20], .little);
    if (magic != rot_magic or version != rot_version or hdr_body_len != body_len or sig_len != 64) {
        return error.BadTrailer;
    }

    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(body, &digest, .{});
    if (!std.mem.eql(u8, &digest, tr[20..52])) return error.DigestMismatch;

    const pk = try Ecdsa.PublicKey.fromSec1(&pubkey65);
    var sig_bytes: [64]u8 = undefined;
    @memcpy(&sig_bytes, tr[52..116]);
    const sig = Ecdsa.Signature.fromBytes(sig_bytes);
    try sig.verify(body, pk);
}
