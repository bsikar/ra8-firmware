//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig PEM / DER / raw NIST P-256 key codec and pubkey snippet formatter
//! (zero OpenSSL dependency).

const std = @import("std");

pub const spki_p256_prefix = [_]u8{
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02,
    0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, 0x03,
    0x42, 0x00,
};
pub const sec1_p256_prefix = [_]u8{ 0x30, 0x31, 0x02, 0x01, 0x01, 0x04, 0x20 };
pub const sec1_p256_suffix = [_]u8{ 0xa0, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
pub const p256_oid = [_]u8{ 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07 };
pub const p256_order_be = [_]u8{
    0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
    0xbc, 0xe6, 0xfa, 0xad, 0xa7, 0x17, 0x9e, 0x84,
    0xf3, 0xb9, 0xca, 0xc2, 0xfc, 0x63, 0x25, 0x51,
};

pub const Keypair = struct {
    scalar: [32]u8,
    pubkey65: [65]u8,
};

pub fn validateScalar32(scalar: *const [32]u8) !void {
    var all_zero = true;
    var all_ff = true;
    for (scalar) |b| {
        if (b != 0x00) all_zero = false;
        if (b != 0xff) all_ff = false;
    }
    if (all_zero or all_ff) return error.InvalidPrivScalar;
    if (std.mem.order(u8, scalar, &p256_order_be) != .lt) return error.InvalidPrivScalar;
    _ = std.crypto.ecc.P256.basePoint.mul(scalar.*, .big) catch return error.InvalidPrivScalar;
}

pub fn derivePubkey65(scalar: [32]u8) ![65]u8 {
    try validateScalar32(&scalar);
    const pt = try std.crypto.ecc.P256.basePoint.mul(scalar, .big);
    return pt.toUncompressedSec1();
}

pub fn generateKeypair(io: std.Io) !Keypair {
    var scalar: [32]u8 = undefined;
    errdefer std.crypto.secureZero(u8, &scalar);
    while (true) {
        io.random(&scalar);
        if (validateScalar32(&scalar)) {
            const pub65 = try derivePubkey65(scalar);
            return .{ .scalar = scalar, .pubkey65 = pub65 };
        } else |_| {}
    }
}

pub fn decodePemBody(allocator: std.mem.Allocator, pem_text: []const u8, expected_kind: []const u8) ![]u8 {
    var b64_buf: std.ArrayList(u8) = .empty;
    defer {
        std.crypto.secureZero(u8, b64_buf.items);
        b64_buf.deinit(allocator);
    }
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
    errdefer allocator.free(out);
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
        try validateScalar32(&out);
        return out;
    }
    const kind = if (std.mem.indexOf(u8, raw, "EC PRIVATE KEY") != null) "EC PRIVATE KEY" else "PRIVATE KEY";
    const der = try decodePemBody(allocator, raw, kind);
    defer {
        std.crypto.secureZero(u8, der);
        allocator.free(der);
    }
    if (std.mem.indexOf(u8, der, &p256_oid) == null) return error.UnsupportedCurve;
    const marker = [_]u8{ 0x04, 0x20 };
    const hit = std.mem.indexOf(u8, der, &marker) orelse return error.InvalidPrivKeyDer;
    if (hit + 34 > der.len) return error.InvalidPrivKeyDer;
    var out: [32]u8 = undefined;
    @memcpy(&out, der[hit + 2 .. hit + 34]);
    try validateScalar32(&out);
    return out;
}

fn encodePemWrapped(
    allocator: std.mem.Allocator,
    label: []const u8,
    der: []const u8,
    zeroize: bool,
) ![]u8 {
    const enc_len = std.base64.standard.Encoder.calcSize(der.len);
    const b64 = try allocator.alloc(u8, enc_len);
    defer {
        if (zeroize) std.crypto.secureZero(u8, b64);
        allocator.free(b64);
    }
    _ = std.base64.standard.Encoder.encode(b64, der);

    var out: std.ArrayList(u8) = .empty;
    errdefer {
        if (zeroize) std.crypto.secureZero(u8, out.items);
        out.deinit(allocator);
    }
    try out.appendSlice(allocator, "-----BEGIN ");
    try out.appendSlice(allocator, label);
    try out.appendSlice(allocator, "-----\n");
    var off: usize = 0;
    while (off < b64.len) : (off += 64) {
        const end = @min(off + 64, b64.len);
        try out.appendSlice(allocator, b64[off..end]);
        try out.append(allocator, '\n');
    }
    try out.appendSlice(allocator, "-----END ");
    try out.appendSlice(allocator, label);
    try out.appendSlice(allocator, "-----\n");
    return out.toOwnedSlice(allocator);
}

pub fn encodeSpkiPem(allocator: std.mem.Allocator, pubkey65: *const [65]u8) ![]u8 {
    _ = try std.crypto.ecc.P256.fromSec1(pubkey65);
    var der: [spki_p256_prefix.len + 65]u8 = undefined;
    @memcpy(der[0..spki_p256_prefix.len], &spki_p256_prefix);
    @memcpy(der[spki_p256_prefix.len..], pubkey65);
    return encodePemWrapped(allocator, "PUBLIC KEY", &der, false);
}

pub fn encodeSec1Pem(allocator: std.mem.Allocator, scalar32: *const [32]u8) ![]u8 {
    try validateScalar32(scalar32);
    var der: [sec1_p256_prefix.len + 32 + sec1_p256_suffix.len]u8 = undefined;
    defer std.crypto.secureZero(u8, &der);
    @memcpy(der[0..sec1_p256_prefix.len], &sec1_p256_prefix);
    @memcpy(der[sec1_p256_prefix.len .. sec1_p256_prefix.len + 32], scalar32);
    @memcpy(der[sec1_p256_prefix.len + 32 ..], &sec1_p256_suffix);
    return encodePemWrapped(allocator, "EC PRIVATE KEY", &der, true);
}

/// Render the 65-byte pubkey as a Zig array for libs/security/ra8_rot/src/rot.zig::root_public_key.
pub fn formatPubkeyZigSnippet(allocator: std.mem.Allocator, pubkey65: *const [65]u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(
        allocator,
        "// Provisioned root public key -- paste into " ++
            "libs/security/ra8_rot/src/rot.zig::root_public_key.\n" ++
            "const root_public_key = [rot.Size.pubkey_bytes]u8{\n",
    );
    var off: usize = 0;
    while (off < pubkey65.len) : (off += 13) {
        const end = @min(off + 13, pubkey65.len);
        try out.appendSlice(allocator, "    ");
        for (pubkey65[off..end], 0..) |b, idx| {
            if (idx > 0) try out.appendSlice(allocator, ", ");
            var byte_buf: [4]u8 = undefined;
            const s = try std.fmt.bufPrint(&byte_buf, "0x{X:0>2}", .{b});
            try out.appendSlice(allocator, s);
        }
        try out.appendSlice(allocator, ",\n");
    }
    try out.appendSlice(allocator, "};\n");
    return out.toOwnedSlice(allocator);
}

/// Render the 65-byte pubkey as a legacy C initialiser for s_rot_root_pubkey.
pub fn formatPubkeyCHeader(allocator: std.mem.Allocator, pubkey65: *const [65]u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    try out.appendSlice(
        allocator,
        "/* Provisioned root public key -- paste into " ++
            "libs/security/ra8_rot/src/rot.zig::root_public_key. */\n" ++
            "static const uint8_t s_rot_root_pubkey[k_ra8_rot_pubkey_bytes] = {\n",
    );
    var off: usize = 0;
    while (off < pubkey65.len) : (off += 8) {
        const end = @min(off + 8, pubkey65.len);
        try out.appendSlice(allocator, "    ");
        for (pubkey65[off..end], 0..) |b, idx| {
            if (idx > 0) try out.appendSlice(allocator, ", ");
            var byte_buf: [5]u8 = undefined;
            const s = try std.fmt.bufPrint(&byte_buf, "0x{X:0>2}U", .{b});
            try out.appendSlice(allocator, s);
        }
        try out.appendSlice(allocator, ",\n");
    }
    try out.appendSlice(allocator, "};\n");
    return out.toOwnedSlice(allocator);
}
