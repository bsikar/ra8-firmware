//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for L2CAP framing, LE Signaling (Connection Parameter Update,
//! Command Reject), and LE Credit-Based CoC channel lifecycle & credit overflow.

const std = @import("std");
const testing = std.testing;
const ble = @import("ra8_ble_host");
const l2cap = ble.l2cap;

test "L2CAP basic frame encode/decode" {
    var buf: [32]u8 = undefined;
    const f = try l2cap.encodeFrame(&buf, l2cap.Cid.att, &.{ 0x02, 0xF7, 0x00 });
    try testing.expectEqualSlices(u8, &.{ 0x03, 0x00, 0x04, 0x00, 0x02, 0xF7, 0x00 }, f);

    const dec = try l2cap.decodeFrame(f);
    try testing.expectEqual(l2cap.Cid.att, dec.cid);
    try testing.expectEqualSlices(u8, &.{ 0x02, 0xF7, 0x00 }, dec.payload);
}

test "L2CAP Connection Parameter Update accept and reject" {
    var mgr = l2cap.L2cap{};
    var req_buf: [32]u8 = undefined;
    var rsp_buf: [64]u8 = undefined;

    // Valid params: interval 24..40 (30..50ms), latency 0, timeout 200 (2000ms).
    const ok_req = try l2cap.encodeSignal(&req_buf, .{
        .identifier = 7,
        .body = .{ .conn_param_update_req = .{
            .interval_min = 0x0018,
            .interval_max = 0x0028,
            .latency = 0,
            .timeout = 0x00C8,
        } },
    });
    const ok_l2 = (try mgr.handleSignaling(1, ok_req, &rsp_buf)).?;
    const ok_dec = try l2cap.decodeSignal((try l2cap.decodeFrame(ok_l2)).payload);
    try testing.expectEqual(@as(u8, 7), ok_dec.identifier);
    try testing.expectEqual(@as(u16, 0x0000), ok_dec.body.conn_param_update_rsp.result);

    // Invalid params: interval_min > interval_max.
    const bad_req = try l2cap.encodeSignal(&req_buf, .{
        .identifier = 8,
        .body = .{ .conn_param_update_req = .{
            .interval_min = 0x0050,
            .interval_max = 0x0020,
            .latency = 0,
            .timeout = 0x00C8,
        } },
    });
    const bad_l2 = (try mgr.handleSignaling(1, bad_req, &rsp_buf)).?;
    const bad_dec = try l2cap.decodeSignal((try l2cap.decodeFrame(bad_l2)).payload);
    try testing.expectEqual(@as(u16, 0x0001), bad_dec.body.conn_param_update_rsp.result);
}

test "L2CAP LE Credit-Based CoC open, credit replenishment, overflow disconnect, unknown command reject" {
    var mgr = l2cap.L2cap{};
    try mgr.registerPsm(0x0080);

    var req_buf: [32]u8 = undefined;
    var rsp_buf: [64]u8 = undefined;

    // Unsupported PSM rejected.
    const bad_psm = try l2cap.encodeSignal(&req_buf, .{
        .identifier = 1,
        .body = .{ .le_credit_conn_req = .{
            .le_psm = 0x0099,
            .scid = 0x0040,
            .mtu = 128,
            .mps = 128,
            .initial_credits = 10,
        } },
    });
    const r1 = try l2cap.decodeSignal((try l2cap.decodeFrame((try mgr.handleSignaling(1, bad_psm, &rsp_buf)).?)).payload);
    try testing.expectEqual(@backingInt(l2cap.LeCreditResult.psm_not_supported), r1.body.le_credit_conn_rsp.result);

    // Supported PSM succeeds.
    const open_req = try l2cap.encodeSignal(&req_buf, .{
        .identifier = 2,
        .body = .{ .le_credit_conn_req = .{
            .le_psm = 0x0080,
            .scid = 0x0041,
            .mtu = 128,
            .mps = 128,
            .initial_credits = 10,
        } },
    });
    const r2 = try l2cap.decodeSignal((try l2cap.decodeFrame((try mgr.handleSignaling(1, open_req, &rsp_buf)).?)).payload);
    try testing.expectEqual(@backingInt(l2cap.LeCreditResult.success), r2.body.le_credit_conn_rsp.result);
    const dcid = r2.body.le_credit_conn_rsp.dcid;
    try testing.expect(dcid >= l2cap.Cid.dynamic_min);

    // Add valid credits.
    const add_cred = try l2cap.encodeSignal(&req_buf, .{
        .identifier = 3,
        .body = .{ .flow_control_credit_ind = .{ .cid = 0x0041, .credits = 5 } },
    });
    try testing.expectEqual(@as(?[]const u8, null), try mgr.handleSignaling(1, add_cred, &rsp_buf));
    try testing.expectEqual(@as(u16, 15), mgr.findByRemoteCid(1, 0x0041).?.tx_credits);

    // Credit overflow (> 65535) forces Disconnection Request and closes channel.
    const ovf_cred = try l2cap.encodeSignal(&req_buf, .{
        .identifier = 4,
        .body = .{ .flow_control_credit_ind = .{ .cid = 0x0041, .credits = 65530 } },
    });
    const disc_l2 = (try mgr.handleSignaling(1, ovf_cred, &rsp_buf)).?;
    const disc_sig = try l2cap.decodeSignal((try l2cap.decodeFrame(disc_l2)).payload);
    try testing.expectEqual(@as(u16, 0x0041), disc_sig.body.disconnection_req.dcid);
    try testing.expectEqual(dcid, disc_sig.body.disconnection_req.scid);
    try testing.expectEqual(@as(?*l2cap.CocChannel, null), mgr.findByRemoteCid(1, 0x0041));

    // Unknown signaling code receives Command Reject (0x0000).
    const unknown_sig = [_]u8{ 0xFE, 0x09, 0x00, 0x00 };
    const rej_l2 = (try mgr.handleSignaling(1, &unknown_sig, &rsp_buf)).?;
    const rej = try l2cap.decodeSignal((try l2cap.decodeFrame(rej_l2)).payload);
    try testing.expectEqual(@as(u8, 0x09), rej.identifier);
    try testing.expectEqual(@backingInt(l2cap.RejectReason.command_not_understood), rej.body.command_reject.reason);
}
