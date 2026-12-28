//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const c6proto = @import("c6proto");
const bt = @import("c6link_lib").bt;
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = c6proto.schema;

var fail_first_init: bool = false;

fn replyBt(_: *c.Link, req: *const schema.RpcMessage, idx: usize) ?schema.RpcMessage {
    // ESP_ERR_INVALID_STATE = 0x103 -> mapped to RA8 Err.invalid_state (0x104)
    const resp_code: i32 = if (fail_first_init and idx == 0) 0x103 else 0;
    return schema.RpcMessage.initResp(req.uid, .{ .feature_control = .{ .resp = resp_code } });
}

test "bt_start sends init then enable, and retries once on invalid_state" {
    var link = stub.openLink();
    fail_first_init = false;
    stub.reset(replyBt);
    try std.testing.expectEqual(@as(u16, 0), bt.fw_c6link_bt_start(&link));
    try std.testing.expectEqual(@as(usize, 2), stub.state.calls);
    try std.testing.expectEqual(schema.RpcFeatureCommand.bt_init, stub.state.reqs[0].payload.cmd.feature_control.command);
    try std.testing.expectEqual(schema.RpcFeatureCommand.bt_enable, stub.state.reqs[1].payload.cmd.feature_control.command);

    fail_first_init = true;
    stub.reset(replyBt);
    try std.testing.expectEqual(@as(u16, 0), bt.fw_c6link_bt_start(&link));
    try std.testing.expectEqual(@as(usize, 5), stub.state.calls);
    try std.testing.expectEqual(schema.RpcFeatureCommand.bt_disable, stub.state.reqs[1].payload.cmd.feature_control.command);
    try std.testing.expectEqual(schema.RpcFeatureCommand.bt_deinit, stub.state.reqs[2].payload.cmd.feature_control.command);
}

test "bt_stop sends disable then deinit and guards closed/null" {
    var link = stub.openLink();
    fail_first_init = false;
    stub.reset(replyBt);
    try std.testing.expectEqual(@as(u16, 0), bt.fw_c6link_bt_stop(&link));
    try std.testing.expectEqual(@as(usize, 2), stub.state.calls);
    try std.testing.expectEqual(schema.RpcFeatureCommand.bt_disable, stub.state.reqs[0].payload.cmd.feature_control.command);
    try std.testing.expectEqual(schema.RpcFeatureCommand.bt_deinit, stub.state.reqs[1].payload.cmd.feature_control.command);

    try std.testing.expectEqual(@as(u16, 0x504), bt.fw_c6link_bt_start(null));
    link.open = false;
    try std.testing.expectEqual(@as(u16, 0x10F), bt.fw_c6link_bt_stop(&link));
}
