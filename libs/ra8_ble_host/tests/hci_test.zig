//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for HCI/H4 command, event, ACL codecs, fragmentation/reassembly,
//! and LE credit-based flow control.

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const hci = ble.hci;
const types = ble.types;

test "H4 command encode/decode round-trip" {
    var buf: [64]u8 = undefined;

    const reset_pkt = try hci.encodeReset(&buf);
    try testing.expectEqualSlices(u8, &.{ 0x01, 0x03, 0x0C, 0x00 }, reset_pkt);
    const dec = try hci.decodeH4(reset_pkt);
    try testing.expectEqual(hci.Opcode.reset, dec.command.opcode);
    try testing.expectEqual(@as(usize, 0), dec.command.params.len);

    // LE_Set_Advertising_Data pads to 32-octet command payload per Core v5.4 Vol 4 Part E 7.8.7.
    const adv_pkt = try hci.encodeLeSetAdvertisingData(&buf, &.{ 0x02, 0x01, 0x06 });
    try testing.expectEqual(@as(usize, 4 + 32), adv_pkt.len);
    const adv_dec = try hci.decodeH4(adv_pkt);
    try testing.expectEqual(hci.Opcode.le_set_advertising_data, adv_dec.command.opcode);
    try testing.expectEqual(@as(u8, 3), adv_dec.command.params[0]);
    try testing.expectEqualSlices(u8, &.{ 0x02, 0x01, 0x06 }, adv_dec.command.params[1..4]);
    try testing.expectEqual(@as(u8, 0), adv_dec.command.params[4]);

    // Invalid scan parameters (window > interval) rejected.
    try testing.expectError(error.InvalidParameter, hci.encodeLeSetScanParameters(&buf, .{
        .interval = 0x0020,
        .window = 0x0040,
    }));
    // Oversized advertising data rejected.
    const too_long: [32]u8 = @splat(0xAA);
    try testing.expectError(error.InvalidLength, hci.encodeLeSetAdvertisingData(&buf, &too_long));
}

test "HCI event decoding: Command Complete, LE Connection Complete, Adv Report, Num Completed" {
    // Command Complete for Read BD_ADDR (0x1009)
    const cc_raw = [_]u8{ 0x04, 0x0E, 0x0A, 0x01, 0x09, 0x10, 0x00, 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC };
    const cc_pkt = try hci.decodeH4(&cc_raw);
    try testing.expectEqual(@as(u8, 1), cc_pkt.event.command_complete.num_hci_command_packets);
    try testing.expectEqual(hci.Opcode.read_bd_addr, cc_pkt.event.command_complete.opcode);
    try testing.expectEqual(@as(u8, 0), cc_pkt.event.command_complete.status());
    try testing.expectEqualSlices(u8, &.{ 0xCE, 0x4E, 0x0C, 0xE6, 0xEB, 0xAC }, cc_pkt.event.command_complete.return_params[1..7]);

    // LE Connection Complete (exact bytes from test_app_c6_ble_nimble.c)
    const conn_evt = [_]u8{
        0x04, 0x3E, 19,   0x01, 0x00, 0x01, 0x00, 0x01, 0x00,
        0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C, 0x18, 0x00, 0x00,
        0x00, 0xC8, 0x00, 0x00,
    };
    const conn_pkt = try hci.decodeH4(&conn_evt);
    const lc = conn_pkt.event.le_connection_complete;
    try testing.expectEqual(@as(u8, 0), lc.status);
    try testing.expectEqual(@as(u12, 0x0001), lc.conn_handle);
    try testing.expectEqual(types.Role.peripheral, lc.role);
    try testing.expectEqualSlices(u8, &.{ 0x8C, 0x04, 0x4D, 0x67, 0xCF, 0x2C }, &lc.peer_addr.bytes);

    // LE Advertising Report with 2 reports
    const adv_evt = [_]u8{
        0x04, 0x3E, 25,   0x02, 0x02,
        // Report 1: 3 bytes AD, RSSI -50 (0xCE)
        0x00, 0x00, 1,    2,    3,
        4,    5,    6,    3,    0x02,
        0x01, 0x06, 0xCE,
        // Report 2: 0 bytes AD, RSSI -70 (0xBA)
        0x03, 0x01,
        9,    8,    7,    6,    5,
        4,    0,    0xBA,
    };
    const adv_pkt = try hci.decodeH4(&adv_evt);
    var it = adv_pkt.event.le_advertising_report;
    const r1 = (try it.next()).?;
    try testing.expectEqual(@as(i8, -50), r1.rssi);
    try testing.expectEqualSlices(u8, &.{ 0x02, 0x01, 0x06 }, r1.data);
    const r2 = (try it.next()).?;
    try testing.expectEqual(@as(i8, -70), r2.rssi);
    try testing.expectEqual(types.AddrType.random, r2.addr_type);
    try testing.expectEqual(@as(?hci.AdvReport, null), try it.next());

    // Number of Completed Packets
    const ncp_evt = [_]u8{ 0x04, 0x13, 0x05, 0x01, 0x01, 0x00, 0x03, 0x00 };
    const ncp_pkt = try hci.decodeH4(&ncp_evt);
    var nit = ncp_pkt.event.num_completed_packets;
    const e1 = nit.next().?;
    try testing.expectEqual(@as(u12, 1), e1.handle);
    try testing.expectEqual(@as(u16, 3), e1.count);
    try testing.expectEqual(@as(?hci.CompletedPacketsEntry, null), nit.next());
}

test "ACL fragmentation and bounded reassembly" {
    var flow = hci.FlowControl{};
    flow.setLeBufferSize(10, 2); // tiny 10-byte ACL packets, 2 credits

    // Build a 28-byte L2CAP frame (4-byte header + 24-byte payload) -> 3 ACL fragments (10 + 10 + 8).
    var l2_frame: [28]u8 = undefined;
    types.writeU16Le(l2_frame[0..2], 24);
    types.writeU16Le(l2_frame[2..4], ble.l2cap.Cid.att);
    for (4..28) |i| l2_frame[i] = @intCast(i);

    try flow.enqueueL2capFrame(0x0042, &l2_frame);
    try testing.expectEqual(@as(usize, 3), flow.acl_queue.len());

    const Capture = struct {
        pkts: [4]types.StaticBuf(64) = @splat(.{}),
        n: usize = 0,
        fn send(ctx: ?*anyopaque, raw: []const u8) types.BleError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            try self.pkts[self.n].set(raw);
            self.n += 1;
        }
    };
    var cap = Capture{};
    const tr = types.Transport{ .ctx = &cap, .send_h4 = Capture.send };

    // Only 2 credits available -> sends 2 fragments, 1 remains queued (backpressure).
    const s1 = try flow.pump(tr);
    try testing.expectEqual(@as(usize, 2), s1);
    try testing.expectEqual(@as(u16, 0), flow.le_acl_free_pkts);
    try testing.expectEqual(@as(usize, 1), flow.acl_queue.len());

    // Return 1 credit -> 3rd fragment flushes.
    flow.onNumCompletedPackets(0x0042, 1);
    try testing.expectEqual(@as(u16, 1), flow.le_acl_free_pkts);
    const s2 = try flow.pump(tr);
    try testing.expectEqual(@as(usize, 1), s2);
    try testing.expectEqual(@as(usize, 0), flow.acl_queue.len());

    // Reassemble all 3 fragments on the receiving side.
    var reasm = hci.AclReassembler{};
    var out_frame: [hci.max_l2cap_frame]u8 = undefined;

    const p0 = (try hci.decodeH4(cap.pkts[0].slice())).acl;
    try testing.expectEqual(hci.PbFlag.first_non_flush, p0.header.pb);
    try testing.expectEqual(@as(?[]const u8, null), try reasm.push(p0, &out_frame));

    const p1 = (try hci.decodeH4(cap.pkts[1].slice())).acl;
    try testing.expectEqual(hci.PbFlag.continuing, p1.header.pb);
    try testing.expectEqual(@as(?[]const u8, null), try reasm.push(p1, &out_frame));

    const p2 = (try hci.decodeH4(cap.pkts[2].slice())).acl;
    try testing.expectEqual(hci.PbFlag.continuing, p2.header.pb);
    const assembled = (try reasm.push(p2, &out_frame)).?;
    try testing.expectEqualSlices(u8, &l2_frame, assembled);

    // Disconnect reclaims outstanding credits cleanly.
    flow.onDisconnect(0x0042);
    try testing.expectEqual(@as(u16, 2), flow.le_acl_free_pkts);
}
