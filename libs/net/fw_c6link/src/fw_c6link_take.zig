//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Response extractor every Wi-Fi request hands the RPC layer. Reads the
//! co-processor's `resp` from the native `c6proto.schema.RpcMessage` payload.

const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const resp_mod = @import("fw_c6link_resp.zig");
const header = @import("c6link_rpc_c.zig");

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
pub fn priv_c6link_take_resp(ctx: ?*anyopaque, msg_v: ?*const anyopaque) callconv(.c) c.Ra8Err {
    const take: *c.TakeCtx = @ptrCast(@alignCast(ctx orelse return Err.null_ptr));
    const msg: *const schema.RpcMessage = @ptrCast(@alignCast(msg_v orelse return Err.null_ptr));
    const handle = take.link orelse return Err.null_ptr;
    return resp_mod.record(handle, take.rpc_id, verdictFor(msg) orelse -1);
}
