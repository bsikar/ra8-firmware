//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const fw = @import("fw_abi");
const c = @import("c6link_rpc_h");
const stub = @import("rpc_test_stub.zig");
const schema = ra8_c6proto.schema;
comptime {
    _ = stub.exports;
}

var fw_resp_code: i32 = 0;

fn replyFw(_: *c.fw_c6link_t, req: *const schema.RpcMessage, _: usize) ?schema.RpcMessage {
    var body: schema.CtrlResp = .{ .get_coprocessor_fw_version = .{
        .resp = fw_resp_code,
        .major1 = 2,
        .minor1 = 3,
        .patch1 = 4,
        .chip_id = 13,
    } };
    body.get_coprocessor_fw_version.idf_target.copyFrom("esp32c6") catch unreachable;
    return schema.RpcMessage.initResp(req.uid, body);
}

test "fw_version copies fields and handles guards/errors" {
    fw_resp_code = 0;
    stub.reset(replyFw);
    var link = stub.openLink();
    var out = std.mem.zeroes(c.fw_c6link_fw_version_t);
    try std.testing.expectEqual(@as(u16, 0), fw.fw_c6link_fw_version(&link, &out));
    try std.testing.expectEqual(schema.RpcId.req_get_coprocessor_fw_version, stub.state.last_req.msg_id);
    try std.testing.expectEqual(@as(u32, 2), out.major);
    try std.testing.expectEqual(@as(u32, 3), out.minor);
    try std.testing.expectEqual(@as(u32, 4), out.patch);
    try std.testing.expectEqual(@as(u32, 13), out.chip_id);
    try std.testing.expectEqualStrings("esp32c6", out.target[0..out.target_len]);

    try std.testing.expectEqual(@as(u16, 0x504), fw.fw_c6link_fw_version(null, &out));
    try std.testing.expectEqual(@as(u16, 0x504), fw.fw_c6link_fw_version(&link, null));
    fw_resp_code = -1;
    try std.testing.expectEqual(@as(u16, 0x406), fw.fw_c6link_fw_version(&link, &out));
}
