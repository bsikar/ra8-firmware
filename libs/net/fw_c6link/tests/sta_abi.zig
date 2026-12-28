//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const c6proto = @import("c6proto");
const sta = @import("c6link_lib").sta;
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = c6proto.schema;

fn replySta(_: *c.Link, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    return switch (req.msg_id) {
        .req_wifi_set_config => schema.RpcMessage.initResp(req.uid, .{ .wifi_set_config = .{ .resp = 0 } }),
        .req_wifi_connect => schema.RpcMessage.initResp(req.uid, .{ .wifi_connect = .{ .resp = 0 } }),
        else => null,
    };
}

test "sta_cfg_set and wifi_join encode credentials and connect" {
    stub.reset(replySta);
    var cfg = std.mem.zeroes(c.StaCfg);
    try std.testing.expectEqual(@as(u16, 0), sta.fw_c6link_sta_cfg_set(&cfg, "bench-ap", "secret123"));
    try std.testing.expectEqual(@as(u8, 8), cfg.ssid_len);
    try std.testing.expectEqual(@as(u8, 9), cfg.pass_len);

    var link = stub.openLink();
    cfg.channel = 6;
    cfg.bssid_set = true;
    cfg.bssid.octet = .{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
    try std.testing.expectEqual(@as(u16, 0), sta.fw_c6link_wifi_join(&link, &cfg));
    try std.testing.expectEqual(@as(usize, 2), stub.state.calls);
    const wire_sta = stub.state.reqs[0].payload.cmd.wifi_set_config.cfg.?.sta;
    try std.testing.expectEqualStrings("bench-ap", wire_sta.ssid.slice());
    try std.testing.expectEqualStrings("secret123", wire_sta.password.slice());
    try std.testing.expectEqual(@as(u32, 6), wire_sta.channel);
    try std.testing.expect(wire_sta.bssid_set);
    try std.testing.expectEqualSlices(u8, &cfg.bssid.octet, wire_sta.bssid.slice());
    try std.testing.expectEqual(schema.RpcId.req_wifi_connect, stub.state.reqs[1].msg_id);
    try std.testing.expect(std.mem.allEqual(u8, &link.tx, 0));
}
