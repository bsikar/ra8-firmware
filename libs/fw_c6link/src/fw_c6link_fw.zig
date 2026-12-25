//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the firmware-version query: `fw_c6link_fw_version`.

const std = @import("std");
const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const field = @import("fw_c6link_field.zig");
const rpc_call = @import("fw_c6link_call.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = c6proto.schema;

pub const Id = struct {
    pub const request: u32 = @backingInt(schema.RpcId.req_get_coprocessor_fw_version);
    pub const response: u32 = @backingInt(schema.RpcId.resp_get_coprocessor_fw_version);
};

fn takeFw(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    const take: *c.fw_c6link_take_ctx_t = @ptrCast(@alignCast(ctx orelse return Err.null_ptr));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v orelse return Err.null_ptr));
    const out: *c.fw_c6link_fw_version_t = @ptrCast(@alignCast(take.out orelse return Err.null_ptr));

    const body = switch (msg.payload) {
        .resp => |r| switch (r) {
            .get_coprocessor_fw_version => |v| v,
            else => return Err.protocol_error,
        },
        else => return Err.protocol_error,
    };
    out.major = body.major1;
    out.minor = body.minor1;
    out.patch = body.patch1;
    out.chip_id = body.chip_id;
    out.target_len = field.copyStrSlice(&out.target, body.idf_target.slice());
    return c.priv_c6link_resp(take.link, Id.request, body.resp);
}

/// `fw_c6link_fw_version`: ask the co-processor which firmware it runs.
pub export fn fw_c6link_fw_version(link: ?*c.fw_c6link_t, out: ?*c.fw_c6link_fw_version_t) callconv(.c) c.ra8_err_t {
    const handle = link orelse return Err.null_ptr;
    const dst = out orelse return Err.null_ptr;
    if (!handle.open) return Err.not_initialized;
    dst.* = std.mem.zeroes(c.fw_c6link_fw_version_t);

    var req = schema.RpcMessage.initCmd(0, .get_coprocessor_fw_version);
    var take = c.fw_c6link_take_ctx_t{ .link = handle, .out = dst, .rpc_id = 0 };
    return rpc_call.call(handle, &req, .resp_get_coprocessor_fw_version, takeFw, &take);
}
