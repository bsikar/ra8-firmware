//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const ap_info = @import("ap_info_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

var include_rec: bool = true;
var ap_resp_code: i32 = 0;

fn replyAp(_: *c.fw_c6link_t, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    var rec: schema.WifiApRecord = .{ .primary = 6, .rssi = -55, .authmode = 3 };
    rec.ssid.copyFrom("benc") catch unreachable;
    rec.bssid.copyFrom(&.{ 1, 2, 3, 4, 5, 6 }) catch unreachable;
    return schema.RpcMessage.initResp(req.uid, .{ .wifi_sta_get_ap_info = .{
        .resp = ap_resp_code,
        .ap_record = if (include_rec) rec else null,
    } });
}

test "wifi_ap_info copies associated AP record and rejects missing/error" {
    include_rec = true;
    ap_resp_code = 0;
    stub.reset(replyAp);
    var link = stub.openLink();
    var out = std.mem.zeroes(c.fw_c6link_ap_info_t);
    try std.testing.expectEqual(@as(u16, 0), ap_info.fw_c6link_wifi_ap_info(&link, &out));
    try std.testing.expectEqualStrings("benc", out.ssid[0..out.ssid_len]);
    try std.testing.expectEqual(@as(u8, 6), out.channel);
    try std.testing.expectEqual(@as(i8, -55), out.rssi);
    try std.testing.expectEqualSlices(u8, &.{ 1, 2, 3, 4, 5, 6 }, &out.bssid.octet);

    include_rec = false;
    try std.testing.expectEqual(@as(u16, 0x406), ap_info.fw_c6link_wifi_ap_info(&link, &out));
    ap_resp_code = -1;
    try std.testing.expectEqual(@as(u16, 0x406), ap_info.fw_c6link_wifi_ap_info(&link, &out));
}
