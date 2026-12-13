//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 Vol 3 Part H Section 2.2 LE Secure Connections
//! Cryptographic Toolbox built directly on Zig `std.crypto`:
//! - AES-128 (`std.crypto.core.aes.Aes128`)
//! - AES-CMAC (`std.crypto.auth.cmac.CmacAes128`)
//! - P-256 ECDH (`std.crypto.ecc.P256`)
//! - `f4`, `f5`, `f6`, `g2`, `h6`, `h7` in spec big-endian (MSB-first) order.
//! Zero heap allocation.

const std = @import("std");
const crypto = std.crypto;
const Aes128 = crypto.core.aes.Aes128;
const CmacAes128 = crypto.auth.cmac.CmacAes128;
const P256 = crypto.ecc.P256;
const types = @import("types.zig");

pub const BleError = types.BleError;

/// Reverse a byte array (converts between BLE wire LSB-first and crypto MSB-first).
pub fn reverseBytes(comptime N: usize, in: [N]u8) [N]u8 {
    var out: [N]u8 = undefined;
    for (0..N) |i| {
        out[i] = in[N - 1 - i];
    }
    return out;
}

/// Constant-time equality for 16-byte confirm / check values.
pub fn eql16(a: [16]u8, b: [16]u8) bool {
    return crypto.timing_safe.eql([16]u8, a, b);
}

/// Raw AES-128 single block encryption (MSB-first key and block).
pub fn aes128Encrypt(key: [16]u8, block: [16]u8) [16]u8 {
    const ctx = Aes128.initEnc(key);
    var out: [16]u8 = undefined;
    ctx.encrypt(&out, &block);
    return out;
}

/// RFC 4493 AES-CMAC over arbitrary message slice (MSB-first key and message).
pub fn aesCmac(key: [16]u8, msg: []const u8) [16]u8 {
    var out: [16]u8 = undefined;
    CmacAes128.create(&out, msg, &key);
    return out;
}

/// SMP P-256 Public Key coordinates in MSB-first (big-endian) order.
pub const PublicKey = struct {
    x: [32]u8,
    y: [32]u8,

    /// Encode to 64-byte SMP wire order (X LSB-first || Y LSB-first).
    pub fn toWire(self: PublicKey) [64]u8 {
        var out: [64]u8 = undefined;
        @memcpy(out[0..32], &reverseBytes(32, self.x));
        @memcpy(out[32..64], &reverseBytes(32, self.y));
        return out;
    }

    /// Decode from 64-byte SMP wire order and validate point is on NIST P-256.
    pub fn fromWire(wire: *const [64]u8) BleError!PublicKey {
        const x = reverseBytes(32, wire[0..32].*);
        const y = reverseBytes(32, wire[32..64].*);
        const pt = P256.fromSerializedAffineCoordinates(x, y, .big) catch return error.InvalidPublicKey;
        pt.rejectIdentity() catch return error.InvalidPublicKey;
        return .{ .x = x, .y = y };
    }
};

/// SMP P-256 Keypair (private scalar and public coordinates, MSB-first).
pub const KeyPair = struct {
    secret: [32]u8,
    public: PublicKey,

    /// Derive keypair from a 32-byte private scalar (MSB-first).
    pub fn fromSecret(secret_be: [32]u8) BleError!KeyPair {
        P256.scalar.rejectNonCanonical(secret_be, .big) catch return error.InvalidParameter;
        const pt = P256.basePoint.mul(secret_be, .big) catch return error.InvalidParameter;
        pt.rejectIdentity() catch return error.InvalidParameter;
        const sec1 = pt.toUncompressedSec1();
        return .{
            .secret = secret_be,
            .public = .{
                .x = sec1[1..33].*,
                .y = sec1[33..65].*,
            },
        };
    }

    /// Generate a fresh P-256 keypair from caller-supplied RNG (zero heap alloc).
    pub fn generate(rng: types.Rng) BleError!KeyPair {
        var raw: [48]u8 = undefined;
        rng.fill(&raw);
        const scalar = P256.scalar.reduce48(raw, .big);
        return fromSecret(scalar);
    }

    /// Compute 32-byte ECDH shared secret DHKey (X-coordinate, MSB-first).
    pub fn computeDhKey(self: KeyPair, peer: PublicKey) BleError![32]u8 {
        const peer_pt = P256.fromSerializedAffineCoordinates(peer.x, peer.y, .big) catch {
            return error.InvalidPublicKey;
        };
        peer_pt.rejectIdentity() catch return error.InvalidPublicKey;
        const shared = peer_pt.mul(self.secret, .big) catch return error.InvalidPublicKey;
        shared.rejectIdentity() catch return error.InvalidPublicKey;
        const sec1 = shared.toUncompressedSec1();
        return sec1[1..33].*;
    }
};

/// Core v5.4 Vol 3 Part H 2.2.6: Confirm value generation function `f4`.
/// `f4(U, V, X, Z) = AES-CMAC_X(U || V || Z)` (all MSB-first).
pub fn f4(u: [32]u8, v: [32]u8, x: [16]u8, z: u8) [16]u8 {
    var msg: [65]u8 = undefined;
    @memcpy(msg[0..32], &u);
    @memcpy(msg[32..64], &v);
    msg[64] = z;
    return aesCmac(x, &msg);
}

pub const F5Output = struct {
    mac_key: [16]u8,
    ltk: [16]u8,
};

/// Core v5.4 Vol 3 Part H 2.2.7: LE Secure Connections key generation `f5`.
/// Returns `(MacKey, LTK)` in MSB-first order.
pub fn f5(w_dhkey: [32]u8, n1: [16]u8, n2: [16]u8, a1: [7]u8, a2: [7]u8) F5Output {
    const salt = [16]u8{
        0x6C, 0x88, 0x83, 0x91, 0xAA, 0xF5, 0xA5, 0x38,
        0x60, 0x37, 0x0B, 0xDB, 0x5A, 0x60, 0x83, 0xBE,
    };
    const t = aesCmac(salt, &w_dhkey);

    var m: [53]u8 = undefined;
    // Counter (1) || keyID "btle" (4) || N1 (16) || N2 (16) || A1 (7) || A2 (7) || Length 0x0100 (2)
    m[0] = 0x00;
    m[1] = 0x62; // 'b'
    m[2] = 0x74; // 't'
    m[3] = 0x6C; // 'l'
    m[4] = 0x65; // 'e'
    @memcpy(m[5..21], &n1);
    @memcpy(m[21..37], &n2);
    @memcpy(m[37..44], &a1);
    @memcpy(m[44..51], &a2);
    m[51] = 0x01;
    m[52] = 0x00;
    const mac_key = aesCmac(t, &m);

    m[0] = 0x01;
    const ltk = aesCmac(t, &m);
    return .{ .mac_key = mac_key, .ltk = ltk };
}

/// Core v5.4 Vol 3 Part H 2.2.8: Check value generation `f6`.
/// `f6(W, N1, N2, R, IOcap, A1, A2) = AES-CMAC_W(N1 || N2 || R || IOcap || A1 || A2)`.
pub fn f6(
    w_mac_key: [16]u8,
    n1: [16]u8,
    n2: [16]u8,
    r: [16]u8,
    io_cap_be: [3]u8,
    a1: [7]u8,
    a2: [7]u8,
) [16]u8 {
    var msg: [65]u8 = undefined;
    @memcpy(msg[0..16], &n1);
    @memcpy(msg[16..32], &n2);
    @memcpy(msg[32..48], &r);
    @memcpy(msg[48..51], &io_cap_be);
    @memcpy(msg[51..58], &a1);
    @memcpy(msg[58..65], &a2);
    return aesCmac(w_mac_key, &msg);
}

/// Core v5.4 Vol 3 Part H 2.2.9: Numeric comparison value generation `g2`.
/// Returns raw 32-bit unsigned value (`val % 1_000_000` is the 6-digit user passkey).
pub fn g2(u: [32]u8, v: [32]u8, x: [16]u8, y: [16]u8) u32 {
    var msg: [80]u8 = undefined;
    @memcpy(msg[0..32], &u);
    @memcpy(msg[32..64], &v);
    @memcpy(msg[64..80], &y);
    const mac = aesCmac(x, &msg);
    return (@as(u32, mac[12]) << 24) |
        (@as(u32, mac[13]) << 16) |
        (@as(u32, mac[14]) << 8) |
        @as(u32, mac[15]);
}

/// Core v5.4 Vol 3 Part H 2.2.10: Link key conversion function `h6`.
pub fn h6(w: [16]u8, key_id: [4]u8) [16]u8 {
    return aesCmac(w, &key_id);
}

/// Core v5.4 Vol 3 Part H 2.2.11: Link key conversion function `h7`.
pub fn h7(salt: [16]u8, w: [16]u8) [16]u8 {
    return aesCmac(salt, &w);
}
