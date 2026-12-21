//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const bt = @import("bt_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

var fail_first_init: bool = false;

fn replyBt(_: *c.fw_c6link_t, req: *const schema.RpcMessage, idx: usize) ?schema.RpcMessage {
    const resp_code: i32 = if (fail_first_init and idx == 0) 0x104 else 0;
    return schema.RpcMessage.initResp(req.uid, .{ .feature_control = .{ .resp = resp_code } });
}

export fn priv_c6link_take_resp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take: *c.fw_c6link_take_ctx_t = @ptrCast(@alignCast(ctx.?));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v.?));
    const r = msg.payload.resp.feature_control.resp;
    if (r == 0x104) return 0x104;
    return stub.exports.priv_c6link_resp(take.link, take.rpc_id, r);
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
    var closed = std.mem.zeroes(c.fw_c6link_t);
    try std.testing.expectEqual(@as(u16, 0x10F), bt.fw_c6link_bt_stop(&closed));
}
