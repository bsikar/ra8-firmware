//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `priv_c6link_take_resp` over native `c6proto.schema.RpcMessage`.

const std = @import("std");
const c6proto = @import("c6proto");
const take_abi = @import("take_abi");
const c = @import("c6link_rpc_h");

const schema = c6proto.schema;

const Seen = struct {
    calls: usize = 0,
    link: ?*c.fw_c6link_t = null,
    rpc_id: u32 = 0,
    resp: i32 = 0,
    reply: u16 = 0,
};

var seen: Seen = .{};

export fn priv_c6link_resp(link: ?*c.fw_c6link_t, rpc_id: u32, resp: i32) callconv(.c) c.ra8_err_t {
    seen.calls += 1;
    seen.link = link;
    seen.rpc_id = rpc_id;
    seen.resp = resp;
    return seen.reply;
}

fn expectReported(resp: schema.CtrlResp) !void {
    var link = std.mem.zeroes(c.fw_c6link_t);
    const msg = schema.RpcMessage.initResp(1, resp);
    var take = c.fw_c6link_take_ctx_t{ .link = &link, .out = null, .rpc_id = 4242 };

    seen = .{};
    try std.testing.expectEqual(@as(u16, 0), take_abi.priv_c6link_take_resp(&take, &msg));
    try std.testing.expectEqual(@as(usize, 1), seen.calls);
    try std.testing.expectEqual(@as(?*c.fw_c6link_t, &link), seen.link);
    try std.testing.expectEqual(@as(u32, 4242), seen.rpc_id);
    try std.testing.expectEqual(@as(i32, 0x3009), seen.resp);
}

test "each Wi-Fi answer reports its own verdict" {
    try expectReported(.{ .wifi_init = .{ .resp = 0x3009 } });
    try expectReported(.{ .set_wifi_mode = .{ .resp = 0x3009 } });
    try expectReported(.{ .wifi_set_config = .{ .resp = 0x3009 } });
    try expectReported(.{ .wifi_start = .{ .resp = 0x3009 } });
    try expectReported(.{ .wifi_stop = .{ .resp = 0x3009 } });
    try expectReported(.{ .wifi_deinit = .{ .resp = 0x3009 } });
    try expectReported(.{ .wifi_connect = .{ .resp = 0x3009 } });
    try expectReported(.{ .wifi_disconnect = .{ .resp = 0x3009 } });
    try expectReported(.{ .feature_control = .{ .resp = 0x3009 } });
}

test "an answer without a Wi-Fi response payload reports -1" {
    var link = std.mem.zeroes(c.fw_c6link_t);
    var take = c.fw_c6link_take_ctx_t{ .link = &link, .out = null, .rpc_id = 7 };

    const mac_msg = schema.RpcMessage.initResp(1, .{ .get_mac_address = .{ .resp = 0 } });
    seen = .{};
    _ = take_abi.priv_c6link_take_resp(&take, &mac_msg);
    try std.testing.expectEqual(@as(i32, -1), seen.resp);
    try std.testing.expectEqual(@as(u32, 7), seen.rpc_id);

    const empty_msg = schema.RpcMessage{ .msg_type = .resp, .msg_id = .resp_wifi_start, .payload = .none };
    seen = .{};
    _ = take_abi.priv_c6link_take_resp(&take, &empty_msg);
    try std.testing.expectEqual(@as(i32, -1), seen.resp);
}

test "priv_c6link_resp result is passed through" {
    var link = std.mem.zeroes(c.fw_c6link_t);
    const msg = schema.RpcMessage.initResp(1, .{ .wifi_stop = .{ .resp = 0 } });
    var take = c.fw_c6link_take_ctx_t{ .link = &link, .out = null, .rpc_id = 1 };
    seen = .{ .reply = 0x406 };
    try std.testing.expectEqual(@as(u16, 0x406), take_abi.priv_c6link_take_resp(&take, &msg));
}

test "priv_c6link_take_resp rejects null ctx or null msg without trapping" {
    var link = std.mem.zeroes(c.fw_c6link_t);
    const msg = schema.RpcMessage.initResp(1, .{ .wifi_stop = .{ .resp = 0 } });
    var take = c.fw_c6link_take_ctx_t{ .link = &link, .out = null, .rpc_id = 1 };
    seen = .{};
    try std.testing.expectEqual(@as(u16, 0x504), take_abi.priv_c6link_take_resp(null, &msg));
    try std.testing.expectEqual(@as(u16, 0x504), take_abi.priv_c6link_take_resp(&take, null));
    try std.testing.expectEqual(@as(usize, 0), seen.calls);
}
