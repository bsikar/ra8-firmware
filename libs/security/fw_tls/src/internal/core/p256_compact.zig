//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compact 32-bit 8-limb NIST P-256 (secp256r1) ECDSA verify and ECDH
//! using generic CIOS Montgomery arithmetic for minimal Thumb-2 MRAM usage.

const std = @import("std");

pub const Limbs = [8]u32;

const p256_p: Limbs = .{ 0xffffffff, 0xffffffff, 0xffffffff, 0x00000000, 0x00000000, 0x00000000, 0x00000001, 0xffffffff };
const p256_n: Limbs = .{ 0xfc632551, 0xf3b9cac2, 0xa7179e84, 0xbce6faad, 0xffffffff, 0xffffffff, 0x00000000, 0xffffffff };
const p256_r2_p: Limbs = .{ 0x00000003, 0x00000000, 0xffffffff, 0xfffffffb, 0xfffffffe, 0xffffffff, 0xfffffffd, 0x00000004 };
const p256_r2_n: Limbs = .{ 0xbe79eea2, 0x83244c95, 0x49bd6fa6, 0x4699799c, 0x2b6bec59, 0x2845b239, 0xf3d95620, 0x66e12d94 };
const p256_p_minus_2: Limbs = .{ 0xfffffffd, 0xffffffff, 0xffffffff, 0x00000000, 0x00000000, 0x00000000, 0x00000001, 0xffffffff };
const p256_n_minus_2: Limbs = .{ 0xfc63254f, 0xf3b9cac2, 0xa7179e84, 0xbce6faad, 0xffffffff, 0xffffffff, 0x00000000, 0xffffffff };
const p256_k0_p: u32 = 0x00000001;
const p256_k0_n: u32 = 0xee00bc4f;

const p256_b: Limbs = .{ 0x27d2604b, 0x3bce3c3e, 0xcc53b0f6, 0x651d06b0, 0x769886bc, 0xb3ebbd55, 0xaa3a93e7, 0x5ac635d8 };
const p256_gx: Limbs = .{ 0xd898c296, 0xf4a13945, 0x2deb33a0, 0x77037d81, 0x63a440f2, 0xf8bce6e5, 0xe12c4247, 0x6b17d1f2 };
const p256_gy: Limbs = .{ 0x37bf51f5, 0xcbb64068, 0x6b315ece, 0x2bce3357, 0x7c0f9e16, 0x8ee7eb4a, 0xfe1a7f9b, 0x4fe342e2 };
const p256_one: Limbs = .{ 1, 0, 0, 0, 0, 0, 0, 0 };

fn limbsFromBe(bytes: *const [32]u8) Limbs {
    var out: Limbs = undefined;
    for (0..8) |i| {
        const off = (7 - i) * 4;
        out[i] = std.mem.readInt(u32, bytes[off..][0..4], .big);
    }
    return out;
}

fn limbsToBe(a: Limbs, out: *[32]u8) void {
    for (0..8) |i| {
        const off = (7 - i) * 4;
        std.mem.writeInt(u32, out[off..][0..4], a[i], .big);
    }
}

fn cmpLimbs(a: Limbs, b_v: Limbs) std.math.Order {
    var i: usize = 8;
    while (i > 0) {
        i -= 1;
        if (a[i] < b_v[i]) return .lt;
        if (a[i] > b_v[i]) return .gt;
    }
    return .eq;
}

fn ctMaskFromBit(bit: u32) u32 {
    return 0 -% (bit & 1);
}

fn ctIsZeroU32(v: u32) u32 {
    return ((v | (0 -% v)) >> 31) ^ 1;
}

fn ctIsZeroLimbsMask(a: Limbs) u32 {
    var acc: u32 = 0;
    for (a) |v| acc |= v;
    return ctMaskFromBit(ctIsZeroU32(acc));
}

fn ctSelectLimbs(mask: u32, a: Limbs, b_v: Limbs) Limbs {
    var out: Limbs = undefined;
    for (0..8) |i| {
        out[i] = (a[i] & mask) | (b_v[i] & ~mask);
    }
    return out;
}

fn isZeroLimbs(a: Limbs) bool {
    return ctIsZeroLimbsMask(a) != 0;
}

fn addRaw(a: Limbs, b_v: Limbs) struct { val: Limbs, carry: u32 } {
    var res: Limbs = undefined;
    var c: u64 = 0;
    for (0..8) |i| {
        const s: u64 = @as(u64, a[i]) + b_v[i] + c;
        res[i] = @truncate(s);
        c = s >> 32;
    }
    return .{ .val = res, .carry = @truncate(c) };
}

fn subRaw(a: Limbs, b_v: Limbs) struct { val: Limbs, borrow: u32 } {
    var res: Limbs = undefined;
    var bw: u64 = 0;
    for (0..8) |i| {
        const diff: u64 = @as(u64, a[i]) -% b_v[i] -% bw;
        res[i] = @truncate(diff);
        bw = (diff >> 63) & 1;
    }
    return .{ .val = res, .borrow = @truncate(bw) };
}

fn ModField(comptime mod: Limbs, comptime k0: u32, comptime r2: Limbs) type {
    return struct {
        pub fn add(a: Limbs, b_v: Limbs) Limbs {
            const s = addRaw(a, b_v);
            const d = subRaw(s.val, mod);
            const take_d = ctMaskFromBit(s.carry | (d.borrow ^ 1));
            return ctSelectLimbs(take_d, d.val, s.val);
        }

        pub fn sub(a: Limbs, b_v: Limbs) Limbs {
            const d = subRaw(a, b_v);
            const added = addRaw(d.val, mod);
            const take_added = ctMaskFromBit(d.borrow);
            return ctSelectLimbs(take_added, added.val, d.val);
        }

        pub fn mul(a: Limbs, b_v: Limbs) Limbs {
            var t: [10]u32 = @splat(0);
            for (0..8) |i| {
                var c: u64 = 0;
                for (0..8) |j| {
                    const p1: u64 = @as(u64, a[j]) * b_v[i] + t[j] + c;
                    t[j] = @truncate(p1);
                    c = p1 >> 32;
                }
                const sum_top: u64 = @as(u64, t[8]) + c;
                t[8] = @truncate(sum_top);
                t[9] = @truncate(sum_top >> 32);

                const m: u32 = t[0] *% k0;
                var c2: u64 = (@as(u64, m) * mod[0] + t[0]) >> 32;
                for (1..8) |j| {
                    const p2: u64 = @as(u64, m) * mod[j] + t[j] + c2;
                    t[j - 1] = @truncate(p2);
                    c2 = p2 >> 32;
                }
                const up1: u64 = @as(u64, t[8]) + c2;
                t[7] = @truncate(up1);
                t[8] = @truncate(@as(u64, t[9]) + (up1 >> 32));
                t[9] = 0;
            }
            var out: Limbs = undefined;
            for (0..8) |i| out[i] = t[i];
            const d = subRaw(out, mod);
            const t8_nz: u32 = ctIsZeroU32(t[8]) ^ 1;
            const take_d = ctMaskFromBit(t8_nz | (d.borrow ^ 1));
            return ctSelectLimbs(take_d, d.val, out);
        }

        pub fn sq(a: Limbs) Limbs {
            return mul(a, a);
        }

        pub fn toMont(a: Limbs) Limbs {
            return mul(a, r2);
        }

        pub fn fromMont(a: Limbs) Limbs {
            return mul(a, p256_one);
        }

        pub fn inv(a: Limbs, exp: Limbs) Limbs {
            var res = toMont(p256_one);
            var bit: usize = 256;
            while (bit > 0) {
                bit -= 1;
                res = sq(res);
                if (((exp[bit >> 5] >> @intCast(bit & 31)) & 1) != 0) {
                    res = mul(res, a);
                }
            }
            return res;
        }
    };
}

const Fp = ModField(p256_p, p256_k0_p, p256_r2_p);
const Fn = ModField(p256_n, p256_k0_n, p256_r2_n);

const Point = struct {
    x: Limbs,
    y: Limbs,
    z: Limbs,

    fn isInf(self: Point) bool {
        return isZeroLimbs(self.z);
    }
};

fn pointDouble(p1: Point) Point {
    if (p1.isInf() or isZeroLimbs(p1.y)) return .{ .x = @splat(0), .y = Fp.toMont(p256_one), .z = @splat(0) };
    // Complete-for-nonzero Jacobian doubling with a = -3:
    // delta = Z^2, gamma = Y^2, beta = X*gamma, alpha = 3*(X-delta)*(X+delta)
    const delta = Fp.sq(p1.z);
    const gamma = Fp.sq(p1.y);
    const beta = Fp.mul(p1.x, gamma);
    const xm = Fp.sub(p1.x, delta);
    const xp = Fp.add(p1.x, delta);
    const t0 = Fp.mul(xm, xp);
    const alpha = Fp.add(Fp.add(t0, t0), t0);

    const alpha_sq = Fp.sq(alpha);
    const beta2 = Fp.add(beta, beta);
    const beta4 = Fp.add(beta2, beta2);
    const beta8 = Fp.add(beta4, beta4);
    const x3 = Fp.sub(alpha_sq, beta8);

    const yz = Fp.mul(p1.y, p1.z);
    const z3 = Fp.add(yz, yz);

    const g_sq = Fp.sq(gamma);
    const g_sq2 = Fp.add(g_sq, g_sq);
    const g_sq4 = Fp.add(g_sq2, g_sq2);
    const g_sq8 = Fp.add(g_sq4, g_sq4);
    const y3 = Fp.sub(Fp.mul(alpha, Fp.sub(beta4, x3)), g_sq8);
    return .{ .x = x3, .y = y3, .z = z3 };
}

fn pointAdd(p1: Point, p2: Point) Point {
    if (p1.isInf()) return p2;
    if (p2.isInf()) return p1;

    const z1z1 = Fp.sq(p1.z);
    const z2z2 = Fp.sq(p2.z);
    const uu1 = Fp.mul(p1.x, z2z2);
    const uu2 = Fp.mul(p2.x, z1z1);
    const s1 = Fp.mul(p1.y, Fp.mul(p2.z, z2z2));
    const s2 = Fp.mul(p2.y, Fp.mul(p1.z, z1z1));

    const h = Fp.sub(uu2, uu1);
    const r = Fp.sub(s2, s1);
    if (isZeroLimbs(h)) {
        if (isZeroLimbs(r)) return pointDouble(p1);
        return .{ .x = @splat(0), .y = Fp.toMont(p256_one), .z = @splat(0) };
    }

    const h2 = Fp.sq(h);
    const h3 = Fp.mul(h, h2);
    const uu1h2 = Fp.mul(uu1, h2);
    const x3 = Fp.sub(Fp.sub(Fp.sq(r), h3), Fp.add(uu1h2, uu1h2));
    const y3 = Fp.sub(Fp.mul(r, Fp.sub(uu1h2, x3)), Fp.mul(s1, h3));
    const z3 = Fp.mul(h, Fp.mul(p1.z, p2.z));
    return .{ .x = x3, .y = y3, .z = z3 };
}

fn ctSelectPoint(mask: u32, a: Point, b_v: Point) Point {
    return .{
        .x = ctSelectLimbs(mask, a.x, b_v.x),
        .y = ctSelectLimbs(mask, a.y, b_v.y),
        .z = ctSelectLimbs(mask, a.z, b_v.z),
    };
}

fn pointInf() Point {
    return .{ .x = @splat(0), .y = Fp.toMont(p256_one), .z = @splat(0) };
}

fn pointDoubleCt(p1: Point) Point {
    const delta = Fp.sq(p1.z);
    const gamma = Fp.sq(p1.y);
    const beta = Fp.mul(p1.x, gamma);
    const xm = Fp.sub(p1.x, delta);
    const xp = Fp.add(p1.x, delta);
    const t0 = Fp.mul(xm, xp);
    const alpha = Fp.add(Fp.add(t0, t0), t0);

    const alpha_sq = Fp.sq(alpha);
    const beta2 = Fp.add(beta, beta);
    const beta4 = Fp.add(beta2, beta2);
    const beta8 = Fp.add(beta4, beta4);
    const x3 = Fp.sub(alpha_sq, beta8);

    const yz = Fp.mul(p1.y, p1.z);
    const z3 = Fp.add(yz, yz);

    const g_sq = Fp.sq(gamma);
    const g_sq2 = Fp.add(g_sq, g_sq);
    const g_sq4 = Fp.add(g_sq2, g_sq2);
    const g_sq8 = Fp.add(g_sq4, g_sq4);
    const y3 = Fp.sub(Fp.mul(alpha, Fp.sub(beta4, x3)), g_sq8);

    const is_inf = ctIsZeroLimbsMask(p1.z) | ctIsZeroLimbsMask(p1.y);
    return ctSelectPoint(is_inf, pointInf(), .{ .x = x3, .y = y3, .z = z3 });
}

fn pointAddCt(p1: Point, p2: Point) Point {
    const z1z1 = Fp.sq(p1.z);
    const z2z2 = Fp.sq(p2.z);
    const uu1 = Fp.mul(p1.x, z2z2);
    const uu2 = Fp.mul(p2.x, z1z1);
    const s1 = Fp.mul(p1.y, Fp.mul(p2.z, z2z2));
    const s2 = Fp.mul(p2.y, Fp.mul(p1.z, z1z1));

    const h = Fp.sub(uu2, uu1);
    const r = Fp.sub(s2, s1);

    const h2 = Fp.sq(h);
    const h3 = Fp.mul(h, h2);
    const uu1h2 = Fp.mul(uu1, h2);
    const x3 = Fp.sub(Fp.sub(Fp.sq(r), h3), Fp.add(uu1h2, uu1h2));
    const y3 = Fp.sub(Fp.mul(r, Fp.sub(uu1h2, x3)), Fp.mul(s1, h3));
    const z3 = Fp.mul(h, Fp.mul(p1.z, p2.z));
    const general = Point{ .x = x3, .y = y3, .z = z3 };

    const doubled = pointDoubleCt(p1);
    const h_zero = ctIsZeroLimbsMask(h);
    const r_zero = ctIsZeroLimbsMask(r);
    const same_x = ctSelectPoint(r_zero, doubled, pointInf());

    var res = ctSelectPoint(h_zero, same_x, general);
    res = ctSelectPoint(ctIsZeroLimbsMask(p2.z), p1, res);
    res = ctSelectPoint(ctIsZeroLimbsMask(p1.z), p2, res);
    return res;
}

/// Constant-time double-and-always-add scalar multiplication over P-256 Jacobian points.
fn scalarMul(k: Limbs, base: Point) Point {
    var acc = pointInf();
    var bit: usize = 256;
    while (bit > 0) {
        bit -= 1;
        const doubled = pointDoubleCt(acc);
        const added = pointAddCt(doubled, base);
        const bit_val: u32 = (k[bit >> 5] >> @intCast(bit & 31)) & 1;
        const mask = ctMaskFromBit(bit_val);
        acc = ctSelectPoint(mask, added, doubled);
    }
    return acc;
}

fn parseUncompressedPoint(pub64: *const [64]u8) ?Point {
    const x_raw = limbsFromBe(pub64[0..32]);
    const y_raw = limbsFromBe(pub64[32..64]);
    if (cmpLimbs(x_raw, p256_p) != .lt or cmpLimbs(y_raw, p256_p) != .lt) return null;

    const x = Fp.toMont(x_raw);
    const y = Fp.toMont(y_raw);
    const b_m = Fp.toMont(p256_b);
    const one_m = Fp.toMont(p256_one);
    const three_x = Fp.add(Fp.add(x, x), x);
    // y^2 == x^3 - 3x + b (mod p)
    const lhs = Fp.sq(y);
    const rhs = Fp.add(Fp.sub(Fp.mul(Fp.sq(x), x), three_x), b_m);
    if (cmpLimbs(lhs, rhs) != .eq) return null;
    return .{ .x = x, .y = y, .z = one_m };
}

pub fn verifyPrehashed(pub_sec1: []const u8, digest32: [32]u8, sig64: [64]u8) enum { ok, invalid_key, invalid_sig } {
    if (pub_sec1.len != 65 or pub_sec1[0] != 0x04) return .invalid_key;
    const q = parseUncompressedPoint(pub_sec1[1..65]) orelse return .invalid_key;

    const r = limbsFromBe(sig64[0..32]);
    const s = limbsFromBe(sig64[32..64]);
    if (isZeroLimbs(r) or cmpLimbs(r, p256_n) != .lt) return .invalid_sig;
    if (isZeroLimbs(s) or cmpLimbs(s, p256_n) != .lt) return .invalid_sig;

    var e = limbsFromBe(&digest32);
    if (cmpLimbs(e, p256_n) != .lt) e = subRaw(e, p256_n).val;

    const s_inv = Fn.inv(Fn.toMont(s), p256_n_minus_2);
    const uu1 = Fn.fromMont(Fn.mul(Fn.toMont(e), s_inv));
    const uu2 = Fn.fromMont(Fn.mul(Fn.toMont(r), s_inv));

    const g = Point{ .x = Fp.toMont(p256_gx), .y = Fp.toMont(p256_gy), .z = Fp.toMont(p256_one) };
    // Double-and-add Shamir trick over (uu1, G) and (uu2, Q)
    const g_plus_q = pointAdd(g, q);
    var acc = Point{ .x = @splat(0), .y = Fp.toMont(p256_one), .z = @splat(0) };
    var bit: usize = 256;
    while (bit > 0) {
        bit -= 1;
        acc = pointDouble(acc);
        const b1 = ((uu1[bit >> 5] >> @intCast(bit & 31)) & 1) != 0;
        const b2 = ((uu2[bit >> 5] >> @intCast(bit & 31)) & 1) != 0;
        if (b1 and b2) {
            acc = pointAdd(acc, g_plus_q);
        } else if (b1) {
            acc = pointAdd(acc, g);
        } else if (b2) {
            acc = pointAdd(acc, q);
        }
    }
    if (acc.isInf()) return .invalid_sig;

    const z_inv = Fp.inv(acc.z, p256_p_minus_2);
    const z_inv2 = Fp.sq(z_inv);
    var x_aff = Fp.fromMont(Fp.mul(acc.x, z_inv2));
    if (cmpLimbs(x_aff, p256_n) != .lt) x_aff = subRaw(x_aff, p256_n).val;
    return if (cmpLimbs(x_aff, r) == .eq) .ok else .invalid_sig;
}

pub fn ecdhShared(priv32: [32]u8, pub64: *const [64]u8, out32: *[32]u8) enum { ok, invalid_priv, invalid_pub } {
    var d = limbsFromBe(&priv32);
    defer std.crypto.secureZero(u8, std.mem.asBytes(&d));
    if (isZeroLimbs(d) or cmpLimbs(d, p256_n) != .lt) return .invalid_priv;
    const q = parseUncompressedPoint(pub64) orelse return .invalid_pub;
    var p_res = scalarMul(d, q);
    defer std.crypto.secureZero(u8, std.mem.asBytes(&p_res));
    if (p_res.isInf()) return .invalid_pub;
    var z_inv = Fp.inv(p_res.z, p256_p_minus_2);
    defer std.crypto.secureZero(u8, std.mem.asBytes(&z_inv));
    var z_inv2 = Fp.sq(z_inv);
    defer std.crypto.secureZero(u8, std.mem.asBytes(&z_inv2));
    var x_aff = Fp.fromMont(Fp.mul(p_res.x, z_inv2));
    defer std.crypto.secureZero(u8, std.mem.asBytes(&x_aff));
    limbsToBe(x_aff, out32);
    return .ok;
}

test "constant-time compact P-256 ECDH matches std.crypto across edge scalars" {
    const kp = try std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(@splat(0x73));
    const peer_pk = kp.public_key.toUncompressedSec1();

    const edge_scalars = [_][32]u8{
        .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 },
        .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2 },
        @splat(0xAA),
        @splat(0x55),
        .{
            0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00,
            0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
            0xbc, 0xe6, 0xfa, 0xad, 0xa7, 0x17, 0x9e, 0x84,
            0xf3, 0xb9, 0xca, 0xc2, 0xfc, 0x63, 0x25, 0x50,
        },
    };

    const peer = try std.crypto.ecc.P256.fromSec1(&peer_pk);
    for (edge_scalars) |sk| {
        const expected = (try peer.mul(sk, .big)).affineCoordinates().x.toBytes(.big);
        var compact_out: [32]u8 = undefined;
        try std.testing.expectEqual(@as(@TypeOf(ecdhShared(sk, peer_pk[1..65], &compact_out)), .ok), ecdhShared(sk, peer_pk[1..65], &compact_out));
        try std.testing.expectEqualSlices(u8, &expected, &compact_out);
    }

    const zero_sk: [32]u8 = @splat(0);
    const n_sk = [32]u8{
        0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x00,
        0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
        0xbc, 0xe6, 0xfa, 0xad, 0xa7, 0x17, 0x9e, 0x84,
        0xf3, 0xb9, 0xca, 0xc2, 0xfc, 0x63, 0x25, 0x51,
    };
    var dummy: [32]u8 = undefined;
    try std.testing.expectEqual(@as(@TypeOf(ecdhShared(zero_sk, peer_pk[1..65], &dummy)), .invalid_priv), ecdhShared(zero_sk, peer_pk[1..65], &dummy));
    try std.testing.expectEqual(@as(@TypeOf(ecdhShared(n_sk, peer_pk[1..65], &dummy)), .invalid_priv), ecdhShared(n_sk, peer_pk[1..65], &dummy));
}
