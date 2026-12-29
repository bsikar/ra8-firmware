//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Response extractor every Wi-Fi request hands the RPC layer. Reads the
//! co-processor's `resp` from the native `c6proto.schema.RpcMessage` payload.

const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const resp_mod = @import("fw_c6link_resp.zig");
const header = @import("c6link_rpc_api.zig");

const c = header.c;
const schema = c6proto.schema;

fn verdictFor(msg: *const schema.RpcMessage) ?i32 {
    const resp = switch (msg.payload) {
        .resp => |r| r,
        else => return null,
    };
    return switch (resp) {
        .wifi_init,
        .set_wifi_mode,
        .wifi_set_config,
        .wifi_start,
        .wifi_stop,
        .wifi_deinit,
        .wifi_connect,
        .wifi_disconnect,
        .feature_control,
        => resp.status(),
        else => null,
    };
}

/// Record the verdict of a Wi-Fi answer. `msg_v` is a `*const schema.RpcMessage`
/// decoded by `c6proto.codec_rpc`.
pub fn takeResp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) c.Ra8Err {
    const take: *c.TakeCtx = @ptrCast(@alignCast(ctx orelse return Err.null_ptr));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v orelse return Err.null_ptr));
    const handle = take.link orelse return Err.null_ptr;
    return resp_mod.record(handle, take.rpc_id, verdictFor(msg) orelse -1);
}

test {
    @import("std").testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const std = @import("std");
    const take_abi = abi_self;

    const t_schema = c6proto.schema;

    fn expectReported(resp: t_schema.CtrlResp) !void {
        var link: c.Link = .{};
        const msg = t_schema.RpcMessage.initResp(1, resp);
        var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 4242 };

        try std.testing.expectEqual(@as(u16, 0x406), take_abi.takeResp(&take, &msg));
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
        var link: c.Link = .{};
        var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 7 };

        const mac_msg = t_schema.RpcMessage.initResp(1, .{ .get_mac_address = .{ .resp = 0 } });
        try std.testing.expectEqual(@as(u16, 0x406), take_abi.takeResp(&take, &mac_msg));
        try std.testing.expectEqual(@as(i32, -1), link.fault.resp);
        try std.testing.expectEqual(@as(u32, 7), link.fault.rpc_id);

        const empty_msg = t_schema.RpcMessage{ .msg_type = .resp, .msg_id = .resp_wifi_start, .payload = .none };
        try std.testing.expectEqual(@as(u16, 0x406), take_abi.takeResp(&take, &empty_msg));
        try std.testing.expectEqual(@as(i32, -1), link.fault.resp);
    }

    test "zero verdict clears fault and returns ok" {
        var link: c.Link = .{};
        link.fault = .{ .rpc_id = 9, .resp = 0x101 };
        const msg = t_schema.RpcMessage.initResp(1, .{ .wifi_stop = .{ .resp = 0 } });
        var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 1 };
        try std.testing.expectEqual(@as(u16, 0), take_abi.takeResp(&take, &msg));
        try std.testing.expectEqual(@as(u32, 0), link.fault.rpc_id);
        try std.testing.expectEqual(@as(i32, 0), link.fault.resp);
    }

    test "takeResp rejects null ctx or null msg without trapping" {
        var link: c.Link = .{};
        const msg = t_schema.RpcMessage.initResp(1, .{ .wifi_stop = .{ .resp = 0 } });
        var take = c.TakeCtx{ .link = &link, .out = null, .rpc_id = 1 };
        try std.testing.expectEqual(@as(u16, 0x504), take_abi.takeResp(null, &msg));
        try std.testing.expectEqual(@as(u16, 0x504), take_abi.takeResp(&take, null));
    }
};
