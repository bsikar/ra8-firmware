//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the station address query: `fw_c6link_wifi_mac`.

const std = @import("std");
const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const field = @import("fw_c6link_field.zig");
const resp_mod = @import("fw_c6link_resp.zig");
const rpc_call = @import("fw_c6link_call.zig");
const header = @import("c6link_rpc_c.zig");
const sta_policy = @import("internal/sta_policy.zig");

const c = header.c;
const schema = c6proto.schema;

pub const Id = struct {
    pub const request: u32 = @backingInt(schema.RpcId.req_get_mac_address);
    pub const response: u32 = @backingInt(schema.RpcId.resp_get_mac_address);
};

fn takeMac(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.Ra8Err {
    const take: *c.TakeCtx = @ptrCast(@alignCast(ctx orelse return Err.null_ptr));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v orelse return Err.null_ptr));
    const out: *c.Mac = @ptrCast(@alignCast(take.out orelse return Err.null_ptr));

    const body = switch (msg.payload) {
        .resp => |r| switch (r) {
            .get_mac_address => |v| v,
            else => return Err.protocol_error,
        },
        else => return Err.protocol_error,
    };
    const handle = take.link orelse return Err.null_ptr;
    const reported = resp_mod.record(handle, take.rpc_id, body.resp);
    if (reported != Err.ok) return reported;
    return if (field.copyMacSlice(out, body.mac.slice())) Err.ok else Err.protocol_error;
}

/// `fw_c6link_wifi_mac`: read the station's own address.
pub export fn fw_c6link_wifi_mac(link: ?*c.Link, out: ?*c.Mac) callconv(.c) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    if (!handle.open) return Err.not_initialized;
    dst.* = std.mem.zeroes(c.Mac);

    var req = schema.RpcMessage.initCmd(0, .{ .get_mac_address = .{
        .mode = sta_policy.policy().iface,
    } });
    var take = c.TakeCtx{ .link = handle, .out = dst, .rpc_id = Id.request };
    return rpc_call.call(handle, &req, .resp_get_mac_address, takeMac, &take);
}
