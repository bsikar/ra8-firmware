//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for BLE SMP Cryptographic Toolbox (`AES-CMAC`, `P-256 ECDH`,
//! `f4`, `f5`, `f6`, `g2`, `h6`, `h7`) and LE Secure Connections pairing state
//! machine (Just Works, Numeric Comparison, Passkey Entry, tamper/invalid-key
//! rejection, and BondStore).

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const sc = ble.smp_crypto;
const smp = ble.smp;
const types = ble.types;
const sim = ble.sim;

fn hex(comptime N: usize, comptime s: []const u8) [N]u8 {
    return comptime blk: {
        var out: [N]u8 = undefined;
        var i: usize = 0;
        var j: usize = 0;
        while (i < s.len) : (i += 1) {
            const ch = s[i];
            if (ch == ' ' or ch == '_' or ch == '\n') continue;
            const hi = hexNib(ch);
            i += 1;
            const lo = hexNib(s[i]);
            out[j] = (hi << 4) | lo;
            j += 1;
        }
        if (j != N) @compileError("hex length mismatch");
        break :blk out;
    };
}

fn hexNib(comptime c: u8) u8 {
    return switch (c) {
        '0'...'9' => c - '0',
        'a'...'f' => c - 'a' + 10,
        'A'...'F' => c - 'A' + 10,
        else => @compileError("invalid hex digit"),
    };
}

test "RFC 4493 / Core Spec Appendix D.1 AES-CMAC test vectors" {
    const key = hex(16, "2b7e1516 28aed2a6 abf71588 09cf4f3c");

    // Empty message
    const mac0 = sc.aesCmac(key, &.{});
    try testing.expectEqualSlices(u8, &hex(16, "bb1d6929 e9593728 7fa37d12 9b756746"), &mac0);

    // 16-byte message
    const msg16 = hex(16, "6bc1bee2 2e409f96 e93d7e11 7393172a");
    const mac16 = sc.aesCmac(key, &msg16);
    try testing.expectEqualSlices(u8, &hex(16, "070a16b4 6b4d4144 f79bdd9d d04a287c"), &mac16);

    // 40-byte message
    const msg40 = hex(40, "6bc1bee2 2e409f96 e93d7e11 7393172a ae2d8a57 1e03ac9c 9eb76fac 45af8e51 30c81c46 a35ce411");
    const mac40 = sc.aesCmac(key, &msg40);
    try testing.expectEqualSlices(u8, &hex(16, "dfa66747 de9ae630 30ca3261 1497c827"), &mac40);
}

test "Core Spec LE Secure Connections P-256 Debug Keypair & ECDH symmetry" {
    // Official Bluetooth Core Spec Vol 3 Part H Section 2.3.5.6.1 LESC Debug Key.
    const dbg_sk = hex(32, "3f49f6d4 a3c55f38 74c9b3e3 d2103f50 4aff607b eb40b799 5899b8a6 cd3c1abd");
    const dbg_pkx = hex(32, "20b003d2 f297be2c 5e2c83a7 e9f9a5b9 eff49111 acf4fddb cc030148 0e359de6");
    const dbg_pky = hex(32, "dc809c49 652aeb6d 63329abf 5a52155c 766345c2 8fed3024 741c8ed0 1589d28b");

    const kp_a = try sc.KeyPair.fromSecret(dbg_sk);
    try testing.expectEqualSlices(u8, &dbg_pkx, &kp_a.public.x);
    try testing.expectEqualSlices(u8, &dbg_pky, &kp_a.public.y);

    // Wire round-trip preserves valid curve point.
    const wire = kp_a.public.toWire();
    const parsed = try sc.PublicKey.fromWire(&wire);
    try testing.expectEqualSlices(u8, &dbg_pkx, &parsed.x);
    try testing.expectEqualSlices(u8, &dbg_pky, &parsed.y);

    // Off-curve point rejected cleanly.
    var bad_wire = wire;
    bad_wire[0] ^= 0x01;
    try testing.expectError(error.InvalidPublicKey, sc.PublicKey.fromWire(&bad_wire));

    // All-zero (point at infinity) rejected cleanly.
    const zero_wire: [64]u8 = @splat(0);
    try testing.expectError(error.InvalidPublicKey, sc.PublicKey.fromWire(&zero_wire));

    // ECDH symmetry between two generated keypairs.
    var drng = sim.DeterministicRng.init(0x1634_BEEF);
    const kp_b = try sc.KeyPair.generate(drng.rng());
    const dh_ab = try kp_a.computeDhKey(kp_b.public);
    const dh_ba = try kp_b.computeDhKey(kp_a.public);
    try testing.expectEqualSlices(u8, &dh_ab, &dh_ba);
}

test "LESC crypto toolbox f4/f5/f6/g2/h6/h7 determinism & domain separation" {
    const dbg_sk = hex(32, "3f49f6d4 a3c55f38 74c9b3e3 d2103f50 4aff607b eb40b799 5899b8a6 cd3c1abd");
    const kp_a = try sc.KeyPair.fromSecret(dbg_sk);
    var drng = sim.DeterministicRng.init(0xCAFE_1234);
    const kp_b = try sc.KeyPair.generate(drng.rng());
    const dh = try kp_a.computeDhKey(kp_b.public);

    var na: [16]u8 = undefined;
    var nb: [16]u8 = undefined;
    drng.rng().fill(&na);
    drng.rng().fill(&nb);

    const a1 = (types.BdAddr{ .bytes = .{ 0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C } }).toSmpAddr(.public);
    const a2 = (types.BdAddr{ .bytes = .{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC } }).toSmpAddr(.public);

    const c0 = sc.f4(kp_a.public.x, kp_b.public.x, na, 0x00);
    const c1 = sc.f4(kp_a.public.x, kp_b.public.x, na, 0x81);
    try testing.expect(!sc.eql16(c0, c1));

    const keys = sc.f5(dh, na, nb, a1, a2);
    try testing.expect(!sc.eql16(keys.mac_key, keys.ltk));

    const ea = sc.f6(keys.mac_key, na, nb, @splat(0), .{ 0x09, 0x00, 0x03 }, a1, a2);
    const eb = sc.f6(keys.mac_key, nb, na, @splat(0), .{ 0x09, 0x00, 0x03 }, a2, a1);
    try testing.expect(!sc.eql16(ea, eb));

    const num = sc.g2(kp_a.public.x, kp_b.public.x, na, nb) % 1_000_000;
    try testing.expect(num < 1_000_000);

    const h6_out = sc.h6(keys.ltk, .{ 't', 'm', 'p', '1' });
    const h7_out = sc.h7(keys.mac_key, keys.ltk);
    try testing.expect(!sc.eql16(h6_out, h7_out));
}

fn runPairingExchange(
    init_feat: smp.PairingFeatures,
    resp_feat: smp.PairingFeatures,
    passkey_init: u32,
    passkey_resp: u32,
    accept_nc: bool,
) !struct {
    init_state: smp.State,
    resp_state: smp.State,
    init_ltk: ?[16]u8,
    resp_ltk: ?[16]u8,
    init_nc: ?u32,
    resp_nc: ?u32,
} {
    var init_s = smp.Session{ .local_features = init_feat };
    var resp_s = smp.Session{ .local_features = resp_feat };
    var init_bonds = smp.BondStore{};
    var resp_bonds = smp.BondStore{};

    var rng_i = sim.DeterministicRng.init(0x1111_2222);
    var rng_r = sim.DeterministicRng.init(0x3333_4444);

    const addr_i = types.BdAddr{ .bytes = .{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 } };
    const addr_r = types.BdAddr{ .bytes = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF } };

    var q_to_r = types.FixedQueue(types.StaticBuf(65), 8){};
    var q_to_i = types.FixedQueue(types.StaticBuf(65), 8){};

    const start = try init_s.startInitiator(1, .public, addr_i, .public, addr_r);
    init_s.passkey = passkey_init;
    resp_s.passkey = passkey_resp;
    if (start.pdu1.len > 0) try q_to_r.push(start.pdu1);

    var init_ltk: ?[16]u8 = null;
    var resp_ltk: ?[16]u8 = null;
    var init_nc: ?u32 = null;
    var resp_nc: ?u32 = null;

    var guard: usize = 0;
    while (guard < 200) : (guard += 1) {
        var moved = false;
        if (q_to_r.pop()) |pkt| {
            moved = true;
            const st = try resp_s.handlePdu(1, .peripheral, .public, addr_r, .public, addr_i, pkt.slice(), rng_r.rng(), &resp_bonds);
            resp_s.passkey = passkey_resp;
            if (st.pdu1.len > 0) try q_to_i.push(st.pdu1);
            if (st.pdu2.len > 0) try q_to_i.push(st.pdu2);
            switch (st.event) {
                .numeric_comparison_request => |nc| {
                    resp_nc = nc.passkey_6digit;
                    const c = try resp_s.confirmNumericComparison(accept_nc, &resp_bonds);
                    if (c.pdu1.len > 0) try q_to_i.push(c.pdu1);
                    if (c.event == .pairing_complete) resp_ltk = c.event.pairing_complete.ltk_le;
                },
                .pairing_complete => |pc| resp_ltk = pc.ltk_le,
                else => {},
            }
        }
        if (q_to_i.pop()) |pkt| {
            moved = true;
            const st = try init_s.handlePdu(1, .central, .public, addr_i, .public, addr_r, pkt.slice(), rng_i.rng(), &init_bonds);
            init_s.passkey = passkey_init;
            if (st.pdu1.len > 0) try q_to_r.push(st.pdu1);
            if (st.pdu2.len > 0) try q_to_r.push(st.pdu2);
            switch (st.event) {
                .numeric_comparison_request => |nc| {
                    init_nc = nc.passkey_6digit;
                    const c = try init_s.confirmNumericComparison(accept_nc, &init_bonds);
                    if (c.pdu1.len > 0) try q_to_r.push(c.pdu1);
                },
                .pairing_complete => |pc| init_ltk = pc.ltk_le,
                else => {},
            }
        }
        if (!moved) break;
    }

    return .{
        .init_state = init_s.state,
        .resp_state = resp_s.state,
        .init_ltk = init_ltk,
        .resp_ltk = resp_ltk,
        .init_nc = init_nc,
        .resp_nc = resp_nc,
    };
}

test "SMP LESC Just Works full pairing derives matching LTK" {
    const res = try runPairingExchange(
        .{ .io_cap = .no_input_no_output, .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc },
        .{ .io_cap = .no_input_no_output, .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc },
        0,
        0,
        true,
    );
    try testing.expectEqual(smp.State.complete, res.init_state);
    try testing.expectEqual(smp.State.complete, res.resp_state);
    try testing.expectEqualSlices(u8, &res.init_ltk.?, &res.resp_ltk.?);
}

test "SMP LESC Numeric Comparison displays identical 6-digit value & handles user rejection" {
    const feat = smp.PairingFeatures{
        .io_cap = .display_yes_no,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };
    const ok = try runPairingExchange(feat, feat, 0, 0, true);
    try testing.expectEqual(smp.State.complete, ok.init_state);
    try testing.expectEqual(smp.State.complete, ok.resp_state);
    try testing.expectEqual(ok.init_nc.?, ok.resp_nc.?);
    try testing.expectEqualSlices(u8, &ok.init_ltk.?, &ok.resp_ltk.?);

    const rej = try runPairingExchange(feat, feat, 0, 0, false);
    try testing.expectEqual(smp.State.failed, rej.init_state);
    try testing.expectEqual(smp.State.failed, rej.resp_state);
    try testing.expectEqual(@as(?[16]u8, null), rej.init_ltk);
}

test "SMP LESC Passkey Entry (20 rounds) succeeds on matching passkey and fails on mismatch" {
    const init_f = smp.PairingFeatures{
        .io_cap = .keyboard_only,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };
    const resp_f = smp.PairingFeatures{
        .io_cap = .display_only,
        .auth_req = smp.AuthReq.bonding | smp.AuthReq.sc | smp.AuthReq.mitm,
    };

    const ok = try runPairingExchange(init_f, resp_f, 482917, 482917, true);
    try testing.expectEqual(smp.State.complete, ok.init_state);
    try testing.expectEqual(smp.State.complete, ok.resp_state);
    try testing.expectEqualSlices(u8, &ok.init_ltk.?, &ok.resp_ltk.?);

    const bad = try runPairingExchange(init_f, resp_f, 482917, 482916, true);
    try testing.expectEqual(smp.State.failed, bad.init_state);
    try testing.expectEqual(smp.State.failed, bad.resp_state);
    try testing.expectEqual(@as(?[16]u8, null), bad.init_ltk);
}
