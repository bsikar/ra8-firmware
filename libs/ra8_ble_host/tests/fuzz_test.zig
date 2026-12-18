//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic malformed-PDU fuzz tests across every parser and state machine
//! entry point (H4, HCI Event/ACL, ACL Reassembler, L2CAP Signaling, ATT,
//! GATT Server, AD Iterator, SMP + P-256 curve validation, and full `Host.onH4Rx`).
//! Verifies zero panics, zero OOB accesses, and graceful state recovery.

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const hci = ble.hci;
const l2cap = ble.l2cap;
const att = ble.att;
const gatt = ble.gatt;
const gap = ble.gap;
const smp = ble.smp;
const sim = ble.sim;
const types = ble.types;

fn noopSend(_: ?*anyopaque, _: []const u8) types.BleError!void {}

test "Fuzz H4 / HCI / L2CAP / ATT / AD / SMP decoders (15,000 malformed inputs)" {
    var prng = std.Random.DefaultPrng.init(0xDEADBEEF_1634);
    const rand = prng.random();
    var buf: [300]u8 = undefined;
    var rsp_buf: [types.max_att_mtu]u8 = undefined;
    var reasm_out: [hci.max_l2cap_frame]u8 = undefined;

    var reasm = hci.AclReassembler{};
    var l2 = l2cap.L2cap{};
    var db = gatt.Database{};
    try db.initStandardServices("FUZZ-DEV", 50);
    var srv = gatt.Server{ .db = &db };
    var conn_mtu: u16 = 23;

    var smp_s = smp.Session{};
    var bonds = smp.BondStore{};
    var drng = sim.DeterministicRng.init(42);
    const addr_a = types.BdAddr{ .bytes = .{ 1, 2, 3, 4, 5, 6 } };
    const addr_b = types.BdAddr{ .bytes = .{ 6, 5, 4, 3, 2, 1 } };

    for (0..15_000) |iter| {
        const len: usize = rand.uintLessThan(usize, buf.len);
        rand.bytes(buf[0..len]);
        const slice = buf[0..len];

        // 1. Direct H4 decoder (also inject valid indicator headers on half the iterations).
        if ((iter & 1) == 0 and len >= 1) {
            const tags = [_]u8{ 0x01, 0x02, 0x04, 0x05, 0xFF };
            buf[0] = tags[iter % tags.len];
            if (buf[0] == 0x04 and len >= 3) {
                buf[2] = @intCast(@min(len - 3, 255));
            } else if (buf[0] == 0x02 and len >= 5) {
                types.writeU16Le(buf[3..5], @intCast(len - 5));
            }
        }
        if (hci.decodeH4(slice)) |pkt| {
            switch (pkt) {
                .acl => |acl| {
                    _ = reasm.push(acl, &reasm_out) catch {};
                },
                .event => |ev| switch (ev) {
                    .le_advertising_report => |rep_it| {
                        var it = rep_it;
                        while (it.next() catch null) |r| {
                            var ad_it = gap.AdIter{ .raw = r.data };
                            while (ad_it.next() catch null) |_| {}
                        }
                    },
                    else => {},
                },
                .command => {},
            }
        } else |_| {}

        // 2. L2CAP frame + signaling fuzzing.
        if (l2cap.decodeFrame(slice)) |f| {
            _ = l2.handleSignaling(1, f.payload, &rsp_buf) catch {};
        } else |_| {}
        _ = l2.handleSignaling(1, slice, &rsp_buf) catch {};

        // 3. ATT decoder + GATT Server fuzzing.
        _ = att.decode(slice) catch {};
        _ = srv.handlePdu(1, &conn_mtu, .none, slice, &rsp_buf) catch {};
        try testing.expect(conn_mtu >= types.default_att_mtu and conn_mtu <= types.max_att_mtu);

        // 4. AD iterator fuzzing.
        var ad_it = gap.AdIter{ .raw = slice };
        while (ad_it.next() catch null) |_| {}

        // 5. SMP decoder & state machine fuzzing (including malformed 65-byte P-256 public keys).
        if ((iter % 16) == 0 and len >= 65) {
            buf[0] = smp.Code.pairing_public_key;
            _ = smp.decode(buf[0..65]) catch {};
            _ = smp_s.handlePdu(1, .peripheral, .public, addr_a, .public, addr_b, buf[0..65], drng.rng(), &bonds) catch {};
        } else {
            _ = smp.decode(slice) catch {};
            _ = smp_s.handlePdu(1, .peripheral, .public, addr_a, .public, addr_b, slice, drng.rng(), &bonds) catch {};
        }
    }
}

test "Fuzz full Host.onH4Rx state machine with adversarial H4 Event/ACL streams + recovery" {
    var prng = std.Random.DefaultPrng.init(0x9876_5432);
    const rand = prng.random();
    var drng = sim.DeterministicRng.init(777);

    const tr = types.Transport{ .ctx = null, .send_h4 = noopSend };
    var host = ble.host.Host.init(tr, drng.rng());
    try host.db.initStandardServices("FUZZ-HOST", 100);

    // Seed an active connection handle 0x0001 so ATT/L2CAP/SMP paths are all reachable.
    const conn_evt = [_]u8{
        0x04, 0x3E, 19,   0x01, 0x00, 0x01, 0x00, 0x01, 0x00,
        0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x18, 0x00, 0x00,
        0x00, 0xC8, 0x00, 0x00,
    };
    try host.onH4Rx(&conn_evt);
    try testing.expectEqual(@as(usize, 1), host.gap_sm.activeConnectionCount());

    var pkt: [260]u8 = undefined;
    for (0..6_000) |i| {
        const mode = i % 4;
        if (mode == 0) {
            // Pure random bytes.
            const len = rand.uintLessThan(usize, pkt.len);
            rand.bytes(pkt[0..len]);
            host.onH4Rx(pkt[0..len]) catch {};
        } else if (mode == 1) {
            // Valid H4 ACL envelope carrying random L2CAP/ATT/SMP/Signaling payload.
            const pay_len = rand.uintLessThan(usize, 80);
            pkt[0] = 0x02;
            types.writeU16Le(pkt[1..3], 0x2001); // handle 1, first_auto_flush
            types.writeU16Le(pkt[3..5], @intCast(pay_len + 4));
            types.writeU16Le(pkt[5..7], @intCast(pay_len));
            const cids = [_]u16{ l2cap.Cid.att, l2cap.Cid.le_signaling, l2cap.Cid.smp, 0x0040, 0x9999 };
            types.writeU16Le(pkt[7..9], cids[i % cids.len]);
            rand.bytes(pkt[9 .. 9 + pay_len]);
            host.onH4Rx(pkt[0 .. 9 + pay_len]) catch {};
        } else if (mode == 2) {
            // Valid H4 Event envelope with mutated event codes & params.
            const plen = rand.uintLessThan(usize, 64);
            pkt[0] = 0x04;
            const codes = [_]u8{ 0x05, 0x08, 0x0E, 0x0F, 0x10, 0x13, 0x30, 0x3E, 0xFF };
            pkt[1] = codes[i % codes.len];
            pkt[2] = @intCast(plen);
            rand.bytes(pkt[3 .. 3 + plen]);
            host.onH4Rx(pkt[0 .. 3 + plen]) catch {};
        } else {
            // Mutated continuing ACL fragment (exercises reassembler bounds).
            const plen = rand.uintLessThan(usize, 40);
            pkt[0] = 0x02;
            types.writeU16Le(pkt[1..3], 0x1001); // handle 1, continuing
            types.writeU16Le(pkt[3..5], @intCast(plen));
            rand.bytes(pkt[5 .. 5 + plen]);
            host.onH4Rx(pkt[0 .. 5 + plen]) catch {};
        }
        // Keep TX queues drained so fuzz loop doesn't fill static queues permanently.
        host.flow.cmd_credits = 4;
        host.flow.le_acl_free_pkts = 4;
        _ = host.pumpTx() catch {};
    }

    // Verify Host still recovers cleanly on fresh sync after 6,000 adversarial frames!
    try host.startSync();
    try testing.expectEqual(gap.SyncState.resetting, host.gap_sm.sync_state);
    try testing.expect(host.rx_malformed > 0);
}
