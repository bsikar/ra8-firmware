//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const bare = @import("bare_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

fn replyOk(_: *c.fw_c6link_t, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    return switch (req.msg_id) {
        .req_wifi_start => schema.RpcMessage.initResp(req.uid, .{ .wifi_start = .{ .resp = 0 } }),
        .req_wifi_stop => schema.RpcMessage.initResp(req.uid, .{ .wifi_stop = .{ .resp = 0 } }),
        .req_wifi_deinit => schema.RpcMessage.initResp(req.uid, .{ .wifi_deinit = .{ .resp = 0 } }),
        .req_wifi_connect => schema.RpcMessage.initResp(req.uid, .{ .wifi_connect = .{ .resp = 0 } }),
        .req_wifi_disconnect => schema.RpcMessage.initResp(req.uid, .{ .wifi_disconnect = .{ .resp = 0 } }),
        else => null,
    };
}

export fn priv_c6link_take_resp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take: *c.fw_c6link_take_ctx_t = @ptrCast(@alignCast(ctx.?));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v.?));
    return stub.exports.priv_c6link_resp(take.link, take.rpc_id, msg.payload.resp.status());
}

test "all five bare requests encode and match their response IDs" {
    const cases = [_]struct { req: schema.RpcId, resp: schema.RpcId }{
        .{ .req = .req_wifi_deinit, .resp = .resp_wifi_deinit },
        .{ .req = .req_wifi_start, .resp = .resp_wifi_start },
        .{ .req = .req_wifi_stop, .resp = .resp_wifi_stop },
        .{ .req = .req_wifi_connect, .resp = .resp_wifi_connect },
        .{ .req = .req_wifi_disconnect, .resp = .resp_wifi_disconnect },
    };
    var link = stub.openLink();
    for (cases) |tc| {
        stub.reset(replyOk);
        try std.testing.expectEqual(@as(u16, 0), bare.priv_c6link_bare_req(&link, @backingInt(tc.req)));
        try std.testing.expectEqual(@as(usize, 1), stub.state.calls);
        try std.testing.expectEqual(tc.req, stub.state.last_req.msg_id);
        try std.testing.expectEqual(@backingInt(tc.resp), stub.state.resp_ids[0]);
    }
}

test "null link and non-bare id fail cleanly" {
    stub.reset(replyOk);
    var link = stub.openLink();
    try std.testing.expectEqual(@as(u16, 0x504), bare.priv_c6link_bare_req(null, 280));
    try std.testing.expectEqual(@as(u16, 0x107), bare.priv_c6link_bare_req(&link, 278));
    try std.testing.expectEqual(@as(usize, 0), stub.state.calls);
}
