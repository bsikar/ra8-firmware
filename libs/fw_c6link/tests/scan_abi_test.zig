//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const scan = @import("scan_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

var announced: i32 = 2;

fn replyScan(link: *c.fw_c6link_t, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    switch (req.msg_id) {
        .req_wifi_scan_start => {
            link.scan_done = true;
            return schema.RpcMessage.initResp(req.uid, .{ .wifi_scan_start = .{ .resp = 0 } });
        },
        .req_wifi_scan_get_ap_num => {
            return schema.RpcMessage.initResp(req.uid, .{ .wifi_scan_get_ap_num = .{ .resp = 0, .number = announced } });
        },
        .req_wifi_scan_get_ap_records => {
            var body: schema.CtrlResp = .{ .wifi_scan_get_ap_records = .{ .resp = 0, .number = 2 } };
            var r0: schema.WifiApRecord = .{ .primary = 1, .rssi = -40 };
            r0.ssid.copyFrom("ap0") catch unreachable;
            r0.bssid.copyFrom(&.{ 1, 1, 1, 1, 1, 1 }) catch unreachable;
            _ = body.wifi_scan_get_ap_records.ap_records.append(r0);
            var r1: schema.WifiApRecord = .{ .primary = 11, .rssi = -70 };
            r1.ssid.copyFrom("ap1") catch unreachable;
            r1.bssid.copyFrom(&.{ 2, 2, 2, 2, 2, 2 }) catch unreachable;
            _ = body.wifi_scan_get_ap_records.ap_records.append(r1);
            return schema.RpcMessage.initResp(req.uid, body);
        },
        else => return null,
    }
}

test "wifi_scan runs start -> ap_num -> ap_records and fills output" {
    announced = 2;
    stub.reset(replyScan);
    var link = stub.openLink();
    var out: [4]c.fw_c6link_ap_info_t = std.mem.zeroes([4]c.fw_c6link_ap_info_t);
    var count: u16 = 99;
    try std.testing.expectEqual(@as(u16, 0), scan.fw_c6link_wifi_scan(&link, &out, 4, &count));
    try std.testing.expectEqual(@as(u16, 2), count);
    try std.testing.expectEqualStrings("ap0", out[0].ssid[0..out[0].ssid_len]);
    try std.testing.expectEqualStrings("ap1", out[1].ssid[0..out[1].ssid_len]);
    try std.testing.expectEqual(@as(usize, 3), stub.state.calls);

    announced = 0;
    stub.reset(replyScan);
    try std.testing.expectEqual(@as(u16, 0), scan.fw_c6link_wifi_scan(&link, &out, 4, &count));
    try std.testing.expectEqual(@as(u16, 0), count);
    try std.testing.expectEqual(@as(usize, 2), stub.state.calls);
}
