//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const sta = @import("sta_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

var bare_called: u32 = 0;

fn replySta(_: *c.fw_c6link_t, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    return schema.RpcMessage.initResp(req.uid, .{ .wifi_set_config = .{ .resp = 0 } });
}

export fn priv_c6link_bare_req(_: ?*c.fw_c6link_t, req_id: u32) callconv(.c) c.ra8_err_t {
    bare_called = req_id;
    return 0;
}

export fn priv_c6link_take_resp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take: *c.fw_c6link_take_ctx_t = @ptrCast(@alignCast(ctx.?));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v.?));
    return stub.exports.priv_c6link_resp(take.link, take.rpc_id, msg.payload.resp.status());
}

test "sta_cfg_set and wifi_join encode credentials and connect" {
    stub.reset(replySta);
    bare_called = 0;
    var cfg = std.mem.zeroes(c.fw_c6link_sta_cfg_t);
    try std.testing.expectEqual(@as(u16, 0), sta.fw_c6link_sta_cfg_set(&cfg, "bench-ap", "secret123"));
    try std.testing.expectEqual(@as(u8, 8), cfg.ssid_len);
    try std.testing.expectEqual(@as(u8, 9), cfg.pass_len);

    var link = stub.openLink();
    cfg.channel = 6;
    cfg.bssid_set = true;
    cfg.bssid.octet = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
    try std.testing.expectEqual(@as(u16, 0), sta.fw_c6link_wifi_join(&link, &cfg));
    try std.testing.expectEqual(@as(usize, 1), stub.state.calls);
    const wire_sta = stub.state.last_req.payload.cmd.wifi_set_config.cfg.?.sta;
    try std.testing.expectEqualStrings("bench-ap", wire_sta.ssid.slice());
    try std.testing.expectEqualStrings("secret123", wire_sta.password.slice());
    try std.testing.expectEqual(@as(u32, 6), wire_sta.channel);
    try std.testing.expect(wire_sta.bssid_set);
    try std.testing.expectEqualSlices(u8, &cfg.bssid.octet, wire_sta.bssid.slice());
    try std.testing.expectEqual(sta.Id.connect, bare_called);
    try std.testing.expect(std.mem.allEqual(u8, &link.tx, 0));
}
