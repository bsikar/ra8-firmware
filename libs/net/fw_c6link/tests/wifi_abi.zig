//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const c6proto = @import("c6proto");
const wifi = @import("c6link_lib").wifi;
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = c6proto.schema;

fn replyWifi(_: *c.Link, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    return switch (req.msg_id) {
        .req_wifi_init => schema.RpcMessage.initResp(req.uid, .{ .wifi_init = .{ .resp = 0 } }),
        .req_set_wifi_mode => schema.RpcMessage.initResp(req.uid, .{ .set_wifi_mode = .{ .resp = 0 } }),
        .req_wifi_start => schema.RpcMessage.initResp(req.uid, .{ .wifi_start = .{ .resp = 0 } }),
        .req_wifi_stop => schema.RpcMessage.initResp(req.uid, .{ .wifi_stop = .{ .resp = 0 } }),
        .req_wifi_deinit => schema.RpcMessage.initResp(req.uid, .{ .wifi_deinit = .{ .resp = 0 } }),
        .req_wifi_disconnect => schema.RpcMessage.initResp(req.uid, .{ .wifi_disconnect = .{ .resp = 0 } }),
        else => null,
    };
}

test "wifi_start sends init, set_mode=STA, then bare start" {
    stub.reset(replyWifi);
    var link = stub.openLink();
    try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_start(&link));
    try std.testing.expectEqual(@as(usize, 3), stub.state.calls);
    try std.testing.expect(stub.state.reqs[0].payload.cmd.wifi_init.cfg != null);
    try std.testing.expectEqual(@as(i32, 1), stub.state.reqs[1].payload.cmd.set_wifi_mode.mode);
    try std.testing.expectEqual(schema.RpcId.req_wifi_start, stub.state.reqs[2].msg_id);
}

test "wifi_stop and wifi_leave issue bare requests" {
    stub.reset(replyWifi);
    var link = stub.openLink();
    try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_stop(&link));
    try std.testing.expectEqual(@as(usize, 2), stub.state.calls);
    try std.testing.expectEqual(schema.RpcId.req_wifi_stop, stub.state.reqs[0].msg_id);
    try std.testing.expectEqual(schema.RpcId.req_wifi_deinit, stub.state.reqs[1].msg_id);

    stub.reset(replyWifi);
    try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_leave(&link));
    try std.testing.expectEqual(@as(usize, 1), stub.state.calls);
    try std.testing.expectEqual(schema.RpcId.req_wifi_disconnect, stub.state.reqs[0].msg_id);
}
