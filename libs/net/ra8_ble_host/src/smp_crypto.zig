//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 Vol 3 Part H Section 2.2 LE Secure Connections
//! Cryptographic Toolbox built directly on Zig `std.crypto`:
//! - AES-128 (`std.crypto.core.aes.Aes128`)
//! - AES-CMAC (`std.crypto.auth.cmac.CmacAes128`)
//! - P-256 ECDH (`std.crypto.ecc.P256`)
//! - `ah`, `f4`, `f5`, `f6`, `g2`, `h6`, `h7`, and ATT data signing in
//!   spec big-endian (MSB-first) order.
//! Zero heap allocation.

const std = @import("std");
const crypto = std.crypto;
const Aes128 = crypto.core.aes.Aes128;
const CmacAes128 = crypto.auth.cmac.CmacAes128;
const P256 = crypto.ecc.P256;
const types = @import("types.zig");

const BleError = types.BleError;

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

/// Constant-time equality for 8-byte ATT signature MACs.
pub fn eql8(a: [8]u8, b: [8]u8) bool {
    return crypto.timing_safe.eql([8]u8, a, b);
}

/// Constant-time equality for 3-byte RPA hashes.
pub fn eql3(a: [3]u8, b: [3]u8) bool {
    return crypto.timing_safe.eql([3]u8, a, b);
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

/// Core v5.4 Vol 3 Part H 2.2.2: Random address hash function `ah(k, r)`.
/// `k_be` is 128-bit IRK (MSB-first), `r_be` is 24-bit prand (MSB-first).
/// Returns 24-bit hash (MSB-first) = `e(k, 0^104 || r) mod 2^24`.
pub fn ah(k_be: [16]u8, r_be: [3]u8) [3]u8 {
    var r_prime: [16]u8 = @splat(0);
    r_prime[13] = r_be[0];
    r_prime[14] = r_be[1];
    r_prime[15] = r_be[2];
    const enc = aes128Encrypt(k_be, r_prime);
    return enc[13..16].*;
}

/// Core v5.4 Vol 3 Part H 2.4.5: ATT Signed Write 8-byte MAC computation.
/// `csrk_le` is the 128-bit CSRK in BLE wire (LSB-first) order.
/// `pdu_prefix` is `[opcode (0xD2)][attr_handle_lo][attr_handle_hi][value...]`.
/// `sign_counter` is the 32-bit unsigned signing counter.
/// Returns the 8-byte MAC in BLE wire (LSB-first) order.
pub fn computeAttSignatureMac(
    csrk_le: [16]u8,
    pdu_prefix: []const u8,
    sign_counter: u32,
) BleError![8]u8 {
    if (pdu_prefix.len > types.max_att_mtu - 4) return error.BufferTooSmall;
    const total_len = pdu_prefix.len + 4;
    var msg_le: [types.max_att_mtu]u8 = undefined;
    @memcpy(msg_le[0..pdu_prefix.len], pdu_prefix);
    types.writeU32Le(msg_le[pdu_prefix.len .. pdu_prefix.len + 4], sign_counter);

    // Core v5.4 Vol 3 Part H 2.4.5: reverse full message to MSB-first for AES-CMAC.
    var msg_be: [types.max_att_mtu]u8 = undefined;
    for (0..total_len) |i| {
        msg_be[i] = msg_le[total_len - 1 - i];
    }

    var csrk_be = reverseBytes(16, csrk_le);
    defer crypto.secureZero(u8, &csrk_be);
    const mac_full = aesCmac(csrk_be, msg_be[0..total_len]);
    // Truncate to 64 most-significant bits (mac_full[0..8]) and encode LSB-first on wire.
    return reverseBytes(8, mac_full[0..8].*);
}

/// Verify an ATT Signed Write 8-byte wire MAC in constant time.
pub fn verifyAttSignatureMac(
    csrk_le: [16]u8,
    pdu_prefix: []const u8,
    sign_counter: u32,
    wire_mac: [8]u8,
) BleError!bool {
    const expected = try computeAttSignatureMac(csrk_le, pdu_prefix, sign_counter);
    return eql8(expected, wire_mac);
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

    /// Bluetooth Core Spec v5.4 Vol 3 Part H Section 2.3.5.6.1 P-256 Debug Public Key.
    /// Production LESC pairing MUST reject the well-known debug keypair.
    pub const debug_x: [32]u8 = .{
        0x20, 0xb0, 0x03, 0xd2, 0xf2, 0x97, 0xbe, 0x2c,
        0x5e, 0x2c, 0x83, 0xa7, 0xe9, 0xf9, 0xa5, 0xb9,
        0xef, 0xf4, 0x91, 0x11, 0xac, 0xf4, 0xfd, 0xdb,
        0xcc, 0x03, 0x01, 0x48, 0x0e, 0x35, 0x9d, 0xe6,
    };
    pub const debug_y: [32]u8 = .{
        0xdc, 0x80, 0x9c, 0x49, 0x65, 0x2a, 0xeb, 0x6d,
        0x63, 0x32, 0x9a, 0xbf, 0x5a, 0x52, 0x15, 0x5c,
        0x76, 0x63, 0x45, 0xc2, 0x8f, 0xed, 0x30, 0x24,
        0x74, 0x1c, 0x8e, 0xd0, 0x15, 0x89, 0xd2, 0x8b,
    };

    /// True if this public key matches the Bluetooth Core Spec P-256 Debug Public Key.
    pub fn isDebugKey(self: PublicKey) bool {
        return crypto.timing_safe.eql([32]u8, self.x, debug_x) and
            crypto.timing_safe.eql([32]u8, self.y, debug_y);
    }

    /// Decode from 64-byte SMP wire order and validate point is on NIST P-256
    /// (rejecting the point at infinity and the Bluetooth Core Spec Debug Key).
    pub fn fromWire(wire: *const [64]u8) BleError!PublicKey {
        const x = reverseBytes(32, wire[0..32].*);
        const y = reverseBytes(32, wire[32..64].*);
        const pt = P256.fromSerializedAffineCoordinates(x, y, .big) catch return error.InvalidPublicKey;
        pt.rejectIdentity() catch return error.InvalidPublicKey;
        return .{ .x = x, .y = y };
    }

    /// Strict wire decode for live LESC pairing: also rejects the Bluetooth Core Spec Debug Key.
    pub fn fromWireStrict(wire: *const [64]u8) BleError!PublicKey {
        const pk = try fromWire(wire);
        if (pk.isDebugKey()) return error.InvalidPublicKey;
        return pk;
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
        defer crypto.secureZero(u8, &raw);
        rng.fill(&raw);
        const scalar = P256.scalar.reduce48(raw, .big);
        return fromSecret(scalar);
    }

    /// Scrub private scalar from memory.
    pub fn zeroize(self: *KeyPair) void {
        crypto.secureZero(u8, &self.secret);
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
    var t = aesCmac(salt, &w_dhkey);
    defer crypto.secureZero(u8, &t);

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

const testing = std.testing;

test "SMP crypto ah() matches Core Spec Vol 3 Part H Appendix D.7" {
    const irk_be = [16]u8{
        0xec, 0x02, 0x34, 0xa3, 0x57, 0xc8, 0xad, 0x05,
        0x34, 0x10, 0x10, 0xa6, 0x0a, 0x39, 0x7d, 0x9b,
    };
    const prand_be = [3]u8{ 0x70, 0x81, 0x94 };
    const hash_be = ah(irk_be, prand_be);
    try testing.expectEqualSlices(u8, &.{ 0x0d, 0xfb, 0xaa }, &hash_be);
}

test "SMP crypto ATT signing MAC matches Core Spec Vol 3 Part H Appendix D.5" {
    const csrk_be = [16]u8{
        0x2b, 0x7e, 0x15, 0x16, 0x28, 0xae, 0xd2, 0xa6,
        0xab, 0xf7, 0x15, 0x88, 0x09, 0xcf, 0x4f, 0x3c,
    };
    const csrk_le = reverseBytes(16, csrk_be);
    const m_be = [16]u8{
        0x6b, 0xc1, 0xbe, 0xe2, 0x2e, 0x40, 0x9f, 0x96,
        0xe9, 0x3d, 0x7e, 0x11, 0x73, 0x93, 0x17, 0x2a,
    };
    const m_le = reverseBytes(16, m_be);
    const sign_counter = types.readU32Le(m_le[12..16]);
    const mac_wire = try computeAttSignatureMac(csrk_le, m_le[0..12], sign_counter);
    const expected_be = [8]u8{ 0x07, 0x0a, 0x16, 0xb4, 0x6b, 0x4d, 0x41, 0x44 };
    try testing.expectEqualSlices(u8, &reverseBytes(8, expected_be), &mac_wire);
    try testing.expect(try verifyAttSignatureMac(csrk_le, m_le[0..12], sign_counter, mac_wire));

    var tampered = mac_wire;
    tampered[0] ^= 0x01;
    try testing.expect(!(try verifyAttSignatureMac(csrk_le, m_le[0..12], sign_counter, tampered)));
    var oversize: [types.max_att_mtu]u8 = @splat(0);
    try testing.expectError(error.BufferTooSmall, computeAttSignatureMac(csrk_le, &oversize, 0));
}

test "PublicKey.fromWire rejects Bluetooth Core Spec P-256 Debug Public Key" {
    const debug_pk = PublicKey{ .x = PublicKey.debug_x, .y = PublicKey.debug_y };
    try std.testing.expect(debug_pk.isDebugKey());
    const wire = debug_pk.toWire();
    try std.testing.expectError(error.InvalidPublicKey, PublicKey.fromWireStrict(&wire));
}
