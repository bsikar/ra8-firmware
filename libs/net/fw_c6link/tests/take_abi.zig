//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `priv_c6link_take_resp` over native `c6proto.schema.RpcMessage`.

const std = @import("std");
const c6proto = @import("c6proto");
const take_abi = @import("c6link_lib").take;
const c = @import("c6link_rpc_h");

const schema = c6proto.schema;

fn expectReported(resp: schema.CtrlResp) !void {
    var link = std.mem.zeroes(c.Link);
    const msg = schema.RpcMessage.initResp(1, resp);
    var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 4242 };

    try std.testing.expectEqual(@as(u16, 0x406), take_abi.priv_c6link_take_resp(&take, &msg));
    try std.testing.expectEqual(@as(u32, 4242), link.fault.rpc_id);
    try std.testing.expectEqual(@as(i32, 0x3009), link.fault.resp);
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
    var link = std.mem.zeroes(c.Link);
    var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 7 };

    const mac_msg = schema.RpcMessage.initResp(1, .{ .get_mac_address = .{ .resp = 0 } });
    try std.testing.expectEqual(@as(u16, 0x406), take_abi.priv_c6link_take_resp(&take, &mac_msg));
    try std.testing.expectEqual(@as(i32, -1), link.fault.resp);
    try std.testing.expectEqual(@as(u32, 7), link.fault.rpc_id);

    const empty_msg = schema.RpcMessage{ .msg_type = .resp, .msg_id = .resp_wifi_start, .payload = .none };
    try std.testing.expectEqual(@as(u16, 0x406), take_abi.priv_c6link_take_resp(&take, &empty_msg));
    try std.testing.expectEqual(@as(i32, -1), link.fault.resp);
}

test "zero verdict clears fault and returns ok" {
    var link = std.mem.zeroes(c.Link);
    link.fault = .{ .rpc_id = 9, .resp = 0x101 };
    const msg = schema.RpcMessage.initResp(1, .{ .wifi_stop = .{ .resp = 0 } });
    var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 1 };
    try std.testing.expectEqual(@as(u16, 0), take_abi.priv_c6link_take_resp(&take, &msg));
    try std.testing.expectEqual(@as(u32, 0), link.fault.rpc_id);
    try std.testing.expectEqual(@as(i32, 0), link.fault.resp);
}

test "priv_c6link_take_resp rejects null ctx or null msg without trapping" {
    var link = std.mem.zeroes(c.Link);
    const msg = schema.RpcMessage.initResp(1, .{ .wifi_stop = .{ .resp = 0 } });
    var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 1 };
    try std.testing.expectEqual(@as(u16, 0x504), take_abi.priv_c6link_take_resp(null, &msg));
    try std.testing.expectEqual(@as(u16, 0x504), take_abi.priv_c6link_take_resp(&take, null));
}
