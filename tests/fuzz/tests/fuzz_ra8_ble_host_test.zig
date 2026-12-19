// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `ra8_ble_host` (RA8FW-1714):
//! exercises HCI H4 event/ACL decoding, ACL reassembly, L2CAP frames &
//! signaling PDUs, ATT PDUs, GATT Server & Client dispatch, SMP PDUs &
//! LESC session state machine, and full `Host.onH4Rx` ingress.

const std = @import("std");
const ble = @import("ra8_ble_host");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 512;
var s_in_buf: [max_input]u8 = undefined;

fn noopSend(_: ?*anyopaque, _: []const u8) ble.types.BleError!void {}

fn fuzzDirectParsers(data: []const u8) void {
    _ = ble.hci.AclHeader.unpack(data) catch {};
    var reasm = ble.hci.AclReassembler{};
    var reasm_out: [ble.hci.max_l2cap_frame]u8 = undefined;
    if (ble.hci.decodeH4(data)) |pkt| {
        switch (pkt) {
            .acl => |acl| _ = reasm.push(acl, &reasm_out) catch {},
            else => {},
        }
    } else |_| {}

    var l2 = ble.l2cap.L2cap{};
    l2.registerPsm(0x0080) catch {};
    var sig_rsp: [64]u8 = undefined;
    if (ble.l2cap.decodeFrame(data)) |frame| {
        _ = ble.l2cap.decodeSignal(frame.payload) catch {};
        _ = l2.handleSignaling(0x0040, frame.payload, &sig_rsp) catch {};
    } else |_| {}
    _ = ble.l2cap.decodeSignal(data) catch {};
    _ = l2.handleSignaling(0x0040, data, &sig_rsp) catch {};
    _ = ble.att.decode(data) catch {};
    _ = ble.smp.decode(data) catch {};
}

fn fuzzGattAndSmp(data: []const u8) void {
    var db = ble.gatt.Database{};
    db.initStandardServices("RA8-FUZZ", 85) catch return;
    var srv = ble.gatt.Server{ .db = &db };
    var rsp: [ble.types.max_att_mtu]u8 = undefined;
    var mtu: u16 = 23;
    _ = srv.handlePdu(0x0040, &mtu, .encrypted, data, &rsp) catch {};

    var drng = ble.sim.DeterministicRng.init(0x1714);
    var smp_s = ble.smp.Session{};
    var bonds = ble.smp.BondStore{};
    const local_addr = ble.types.BdAddr{ .bytes = .{ 1, 2, 3, 4, 5, 6 } };
    const peer_addr = ble.types.BdAddr{ .bytes = .{ 6, 5, 4, 3, 2, 1 } };
    _ = smp_s.handlePdu(0x0040, .peripheral, .public, local_addr, .public, peer_addr, data, drng.rng(), &bonds) catch {};
}

fn fuzzHostIngress(data: []const u8) void {
    var drng = ble.sim.DeterministicRng.init(0x1714_B1E0);
    var host = ble.host.Host.init(.{ .ctx = null, .send_h4 = noopSend }, drng.rng());
    host.db.initStandardServices("RA8-FUZZ", 85) catch return;
    _ = host.onH4Rx(data) catch {};
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    fuzzDirectParsers(data);
    fuzzGattAndSmp(data);
    fuzzHostIngress(data);
}

// --- tests ---

test "ra8_ble_host corpus seeds replay safely across HCI, L2CAP, ATT, GATT, and SMP" {
    for (fuzz_corpus.ra8_ble_host) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x424C_4548_0000_1714);
    const rng = prng.random();
    var mut: [256]u8 = undefined;
    for (fuzz_corpus.ra8_ble_host) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: ra8_ble_host hci, l2cap, att, gatt, and smp" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.ra8_ble_host);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
