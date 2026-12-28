//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the associated-AP query: `fw_c6link_wifi_ap_info`.

const std = @import("std");
const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const record = @import("fw_c6link_ap_record.zig");
const resp_mod = @import("fw_c6link_resp.zig");
const rpc_call = @import("fw_c6link_call.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = c6proto.schema;

pub const Id = struct {
    pub const request: u32 = @backingInt(schema.RpcId.req_wifi_sta_get_ap_info);
    pub const response: u32 = @backingInt(schema.RpcId.resp_wifi_sta_get_ap_info);
};

fn takeAp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.Ra8Err {
    const take: *c.TakeCtx = @ptrCast(@alignCast(ctx orelse return Err.null_ptr));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v orelse return Err.null_ptr));
    const out: *c.ApInfo = @ptrCast(@alignCast(take.out orelse return Err.null_ptr));

    const body = switch (msg.payload) {
        .resp => |r| switch (r) {
            .wifi_sta_get_ap_info => |v| v,
            else => return Err.protocol_error,
        },
        else => return Err.protocol_error,
    };
    const handle = take.link orelse return Err.null_ptr;
    const reported = resp_mod.record(handle, take.rpc_id, body.resp);
    if (reported != Err.ok) return reported;
    const rec = body.ap_record orelse return Err.protocol_error;
    record.fill(out, &rec);
    return Err.ok;
}

/// `fw_c6link_wifi_ap_info`: read back the associated access point.
pub export fn fw_c6link_wifi_ap_info(link: ?*c.Link, out: ?*c.ApInfo) callconv(.c) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    if (!handle.open) return Err.not_initialized;
    dst.* = std.mem.zeroes(c.ApInfo);

    var req = schema.RpcMessage.initCmd(0, .wifi_sta_get_ap_info);
    var take = c.TakeCtx{ .link = handle, .out = dst, .rpc_id = Id.request };
    return rpc_call.call(handle, &req, .resp_wifi_sta_get_ap_info, takeAp, &take);
}
