//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const wifi = @import("wifi_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

var bare_ids: [4]u32 = .{ 0, 0, 0, 0 };
var bare_n: usize = 0;

fn replyWifi(_: *c.fw_c6link_t, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    return switch (req.msg_id) {
        .req_wifi_init => schema.RpcMessage.initResp(req.uid, .{ .wifi_init = .{ .resp = 0 } }),
        .req_set_wifi_mode => schema.RpcMessage.initResp(req.uid, .{ .set_wifi_mode = .{ .resp = 0 } }),
        else => null,
    };
}

export fn priv_c6link_bare_req(_: ?*c.fw_c6link_t, req_id: u32) callconv(.c) c.ra8_err_t {
    if (bare_n < bare_ids.len) bare_ids[bare_n] = req_id;
    bare_n += 1;
    return 0;
}

export fn priv_c6link_take_resp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take: *c.fw_c6link_take_ctx_t = @ptrCast(@alignCast(ctx.?));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v.?));
    return stub.exports.priv_c6link_resp(take.link, take.rpc_id, msg.payload.resp.status());
}

test "wifi_start sends init, set_mode=STA, then bare start" {
    stub.reset(replyWifi);
    bare_n = 0;
    var link = stub.openLink();
    try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_start(&link));
    try std.testing.expectEqual(@as(usize, 2), stub.state.calls);
    try std.testing.expect(stub.state.reqs[0].payload.cmd.wifi_init.cfg != null);
    try std.testing.expectEqual(@as(i32, 1), stub.state.reqs[1].payload.cmd.set_wifi_mode.mode);
    try std.testing.expectEqual(@as(usize, 1), bare_n);
    try std.testing.expectEqual(wifi.Id.start, bare_ids[0]);
}

test "wifi_stop and wifi_leave issue bare requests" {
    bare_n = 0;
    var link = stub.openLink();
    try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_stop(&link));
    try std.testing.expectEqual(@as(usize, 2), bare_n);
    try std.testing.expectEqual(wifi.Id.stop, bare_ids[0]);
    try std.testing.expectEqual(wifi.Id.deinit, bare_ids[1]);

    bare_n = 0;
    try std.testing.expectEqual(@as(u16, 0), wifi.fw_c6link_wifi_leave(&link));
    try std.testing.expectEqual(wifi.Id.disconnect, bare_ids[0]);
}
