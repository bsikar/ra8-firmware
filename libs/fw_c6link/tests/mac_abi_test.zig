//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const mac = @import("mac_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

var mac_bytes: []const u8 = &.{ 0x24, 0x0A, 0xC4, 0x01, 0x02, 0x03 };
var mac_resp_code: i32 = 0;

fn replyMac(_: *c.fw_c6link_t, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    var body: schema.CtrlResp = .{ .get_mac_address = .{ .resp = mac_resp_code } };
    body.get_mac_address.mac.copyFrom(mac_bytes) catch unreachable;
    return schema.RpcMessage.initResp(req.uid, body);
}

test "wifi_mac asks station interface, copies mac, rejects bad len and errors" {
    mac_bytes = &.{ 0x24, 0x0A, 0xC4, 0x01, 0x02, 0x03 };
    mac_resp_code = 0;
    stub.reset(replyMac);
    var link = stub.openLink();
    var out = std.mem.zeroes(c.fw_c6link_mac_t);
    try std.testing.expectEqual(@as(u16, 0), mac.fw_c6link_wifi_mac(&link, &out));
    try std.testing.expectEqual(@as(i32, 0), stub.state.last_req.payload.cmd.get_mac_address.mode);
    try std.testing.expectEqualSlices(u8, mac_bytes, &out.octet);

    mac_bytes = &.{ 1, 2, 3 };
    try std.testing.expectEqual(@as(u16, 0x406), mac.fw_c6link_wifi_mac(&link, &out));
    mac_resp_code = -1;
    try std.testing.expectEqual(@as(u16, 0x406), mac.fw_c6link_wifi_mac(&link, &out));
    try std.testing.expectEqual(@as(u16, 0x504), mac.fw_c6link_wifi_mac(null, &out));
}
