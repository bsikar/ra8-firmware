//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for Bluetooth controller lifecycle exports over esp-hosted
//! `Req_FeatureControl`: `fw_c6link_bt_start` and `fw_c6link_bt_stop`.

const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const rpc_call = @import("fw_c6link_call.zig");
const take_mod = @import("fw_c6link_take.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = c6proto.schema;

pub const Id = struct {
    pub const req: u32 = @backingInt(schema.RpcId.req_feature_control);
    pub const resp: u32 = @backingInt(schema.RpcId.resp_feature_control);
};

fn opened(link: ?*c.Link) error{ Null, Closed }!*c.Link {
    const handle = link orelse return error.Null;
    if (!handle.open) return error.Closed;
    return handle;
}

fn guardCode(err: error{ Null, Closed }) c.Ra8Err {
    return switch (err) {
        error.Null => Err.null_ptr,
        error.Closed => Err.not_initialized,
    };
}

fn isTransportFault(err: c.Ra8Err) bool {
    return err == Err.hw_timeout or err == Err.spi_error or err == Err.timeout or err == Err.busy;
}

fn featureControl(handle: *c.Link, command: schema.RpcFeatureCommand) c.Ra8Err {
    var req = schema.RpcMessage.initCmd(0, .{ .feature_control = .{
        .feature = .bluetooth,
        .command = command,
        .option = .none,
    } });
    var take = c.TakeCtx{ .link = handle, .out = null, .rpc_id = Id.req };
    return rpc_call.call(handle, &req, .resp_feature_control, take_mod.priv_c6link_take_resp, &take);
}

fn resetStaleController(handle: *c.Link) c.Ra8Err {
    const disabled = featureControl(handle, .bt_disable);
    if (isTransportFault(disabled)) return disabled;
    return featureControl(handle, .bt_deinit);
}

/// `fw_c6link_bt_stop`: disable and deinitialise the co-processor's Bluetooth
/// controller. Deinit still runs when disable fails; disable's error wins.
pub export fn fw_c6link_bt_stop(link: ?*c.Link) callconv(.c) c.Ra8Err {
    const handle = opened(link) catch |err| return guardCode(err);
    const disabled = featureControl(handle, .bt_disable);
    const deinited = featureControl(handle, .bt_deinit);
    return if (disabled != Err.ok) disabled else deinited;
}

/// `fw_c6link_bt_start`: initialise and enable the co-processor's Bluetooth
/// controller. Retries once after reset if the co-processor reports stale state.
pub export fn fw_c6link_bt_start(link: ?*c.Link) callconv(.c) c.Ra8Err {
    const handle = opened(link) catch |err| return guardCode(err);
    var inited = featureControl(handle, .bt_init);
    if (inited == Err.invalid_state) {
        const reset = resetStaleController(handle);
        if (reset != Err.ok) return reset;
        inited = featureControl(handle, .bt_init);
    }
    if (inited != Err.ok) return inited;
    return featureControl(handle, .bt_enable);
}
