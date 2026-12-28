//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for `priv_c6link_bare_req`: issue one of the five empty-body Wi-Fi
//! requests through `c6proto.{schema,codec_rpc}`.

const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const rpc_call = @import("fw_c6link_call.zig");
const take_mod = @import("fw_c6link_take.zig");
const header = @import("c6link_rpc_c.zig");
const bare_rpc = @import("internal/bare_rpc.zig");

const c = header.c;
const schema = c6proto.schema;

fn cmdFor(req_id: u32) ?schema.CtrlCmd {
    return switch (req_id) {
        bare_rpc.Req.wifi_start => .wifi_start,
        bare_rpc.Req.wifi_stop => .wifi_stop,
        bare_rpc.Req.wifi_deinit => .wifi_deinit,
        bare_rpc.Req.wifi_connect => .wifi_connect,
        bare_rpc.Req.wifi_disconnect => .wifi_disconnect,
        else => null,
    };
}

/// `priv_c6link_bare_req`: send the empty-body request `req_id` and return
/// the co-processor's verdict.
/// Send the empty-body request `req_id` directly without crossing the C ABI.
pub fn bareReq(handle: *c.Link, req_id: u32) c.Ra8Err {
    const resp_id = bare_rpc.respFor(req_id) orelse return Err.not_supported;
    const cmd = cmdFor(req_id) orelse return Err.not_supported;

    var req = schema.RpcMessage.initCmd(0, cmd);
    var take = c.TakeCtx{ .link = handle, .out = null, .rpc_id = req_id };
    return rpc_call.call(handle, &req, @fromBackingInt(resp_id), take_mod.priv_c6link_take_resp, &take);
}

pub export fn priv_c6link_bare_req(link: ?*c.Link, req_id: u32) callconv(.c) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    return bareReq(handle, req_id);
}
