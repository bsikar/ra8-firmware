//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig PEM / DER / raw NIST P-256 key codec (zero OpenSSL dependency).

const std = @import("std");

pub const spki_p256_prefix = [_]u8{
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02,
    0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03,
    0x42, 0x00,
};
pub const sec1_p256_prefix = [_]u8{ 0x30, 0x31, 0x02, 0x01, 0x01, 0x04, 0x20 };
pub const sec1_p256_suffix = [_]u8{ 0xa0, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
pub const p256_oid = [_]u8{ 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };

pub fn decodePemBody(allocator: std.mem.Allocator, pem_text: []const u8, expected_kind: []const u8) ![]u8 {
    var b64_buf: std.ArrayList(u8) = .empty;
    defer b64_buf.deinit(allocator);
    var in_block = false;
    var lines = std.mem.splitScalar(u8, pem_text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (std.mem.startsWith(u8, line, "-----BEGIN ")) {
            if (std.mem.indexOf(u8, line, expected_kind) == null) return error.UnexpectedPemType;
            in_block = true;
            continue;
        }
        if (std.mem.startsWith(u8, line, "-----END ")) break;
        if (in_block and line.len > 0) try b64_buf.appendSlice(allocator, line);
    }
    if (!in_block or b64_buf.items.len == 0) return error.InvalidPem;
    const max_len = try std.base64.standard.Decoder.calcSizeForSlice(b64_buf.items);
    const out = try allocator.alloc(u8, max_len);
    try std.base64.standard.Decoder.decode(out, b64_buf.items);
    return out;
}

pub fn decodePubkey65(allocator: std.mem.Allocator, raw: []const u8) ![65]u8 {
    if (std.mem.indexOf(u8, raw, "-----BEGIN ") != null) {
        if (std.mem.indexOf(u8, raw, "PRIVATE KEY") != null) return error.PrivateKeyPassedAsPubkey;
        const der = try decodePemBody(allocator, raw, "PUBLIC KEY");
        defer allocator.free(der);
        if (der.len != spki_p256_prefix.len + 65 or !std.mem.startsWith(u8, der, &spki_p256_prefix)) {
            return error.UnsupportedPubkeyDer;
        }
        var out: [65]u8 = undefined;
        @memcpy(&out, der[spki_p256_prefix.len..]);
        _ = try std.crypto.ecc.P256.fromSec1(&out);
        return out;
    }
    if (raw.len == 65) {
        var out: [65]u8 = undefined;
        @memcpy(&out, raw);
        if (out[0] != 0x04) return error.InvalidPubkey;
        _ = try std.crypto.ecc.P256.fromSec1(&out);
        return out;
    }
    if (raw.len == 64) {
        var out: [65]u8 = undefined;
        out[0] = 0x04;
        @memcpy(out[1..], raw);
        _ = try std.crypto.ecc.P256.fromSec1(&out);
        return out;
    }
    return error.InvalidPubkey;
}

pub fn decodePrivScalar32(allocator: std.mem.Allocator, raw: []const u8) ![32]u8 {
    if (raw.len == 32) {
        var out: [32]u8 = undefined;
        @memcpy(&out, raw);
        return out;
    }
    const kind = if (std.mem.indexOf(u8, raw, "EC PRIVATE KEY") != null) "EC PRIVATE KEY" else "PRIVATE KEY";
    const der = try decodePemBody(allocator, raw, kind);
    defer allocator.free(der);
    if (std.mem.indexOf(u8, der, &p256_oid) == null) return error.UnsupportedCurve;
    const marker = [_]u8{ 0x04, 0x20 };
    const hit = std.mem.indexOf(u8, der, &marker) orelse return error.InvalidPrivKeyDer;
    if (hit + 34 > der.len) return error.InvalidPrivKeyDer;
    var out: [32]u8 = undefined;
    @memcpy(&out, der[hit + 2 .. hit + 34]);
    return out;
}

pub fn encodeSpkiPem(allocator: std.mem.Allocator, pubkey65: *const [65]u8) ![]u8 {
    var der: [spki_p256_prefix.len + 65]u8 = undefined;
    @memcpy(der[0..spki_p256_prefix.len], &spki_p256_prefix);
    @memcpy(der[spki_p256_prefix.len..], pubkey65);
    const enc_len = std.base64.standard.Encoder.calcSize(der.len);
    const b64 = try allocator.alloc(u8, enc_len);
    defer allocator.free(b64);
    _ = std.base64.standard.Encoder.encode(b64, &der);
    return std.fmt.allocPrint(allocator, "-----BEGIN PUBLIC KEY-----\n{s}\n-----END PUBLIC KEY-----\n", .{b64});
}

pub fn encodeSec1Pem(allocator: std.mem.Allocator, scalar32: *const [32]u8) ![]u8 {
    var der: [sec1_p256_prefix.len + 32 + sec1_p256_suffix.len]u8 = undefined;
    @memcpy(der[0..sec1_p256_prefix.len], &sec1_p256_prefix);
    @memcpy(der[sec1_p256_prefix.len .. sec1_p256_prefix.len + 32], scalar32);
    @memcpy(der[sec1_p256_prefix.len + 32 ..], &sec1_p256_suffix);
    const enc_len = std.base64.standard.Encoder.calcSize(der.len);
    const b64 = try allocator.alloc(u8, enc_len);
    defer allocator.free(b64);
    _ = std.base64.standard.Encoder.encode(b64, &der);
    return std.fmt.allocPrint(allocator, "-----BEGIN EC PRIVATE KEY-----\n{s}\n-----END EC PRIVATE KEY-----\n", .{b64});
}
