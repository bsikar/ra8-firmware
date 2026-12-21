//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for Bluetooth controller lifecycle exports over esp-hosted
//! `Req_FeatureControl`: `fw_c6link_bt_start` and `fw_c6link_bt_stop`.

const ra8_c6proto = @import("ra8_c6proto");
const Err = @import("abi_err.zig");
const rpc_call = @import("fw_c6link_call.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = ra8_c6proto.schema;

pub const Id = struct {
    pub const req: u32 = @backingInt(schema.RpcId.req_feature_control);
    pub const resp: u32 = @backingInt(schema.RpcId.resp_feature_control);
};

fn opened(link: ?*c.fw_c6link_t) error{ Null, Closed }!*c.fw_c6link_t {
    const handle = link orelse return error.Null;
    if (!handle.open) return error.Closed;
    return handle;
}

fn guardCode(err: error{ Null, Closed }) c.ra8_err_t {
    return switch (err) {
        error.Null => Err.null_ptr,
        error.Closed => Err.not_initialized,
    };
}

fn isTransportFault(err: c.ra8_err_t) bool {
    return err == Err.hw_timeout or err == Err.spi_error or err == Err.timeout or err == Err.busy;
}

fn featureControl(handle: *c.fw_c6link_t, command: schema.RpcFeatureCommand) c.ra8_err_t {
    var req = schema.RpcMessage.initCmd(0, .{ .feature_control = .{
        .feature = .bluetooth,
        .command = command,
        .option = .none,
    } });
    var take = c.fw_c6link_take_ctx_t{ .link = handle, .out = null, .rpc_id = Id.req };
    return rpc_call.call(handle, &req, .resp_feature_control, c.priv_c6link_take_resp, &take);
}

fn resetStaleController(handle: *c.fw_c6link_t) c.ra8_err_t {
    const disabled = featureControl(handle, .bt_disable);
    if (isTransportFault(disabled)) return disabled;
    return featureControl(handle, .bt_deinit);
}

/// `fw_c6link_bt_stop`: disable and deinitialise the co-processor's Bluetooth
/// controller. Deinit still runs when disable fails; disable's error wins.
pub export fn fw_c6link_bt_stop(link: ?*c.fw_c6link_t) callconv(.c) c.ra8_err_t {
    const handle = opened(link) catch |err| return guardCode(err);
    const disabled = featureControl(handle, .bt_disable);
    const deinited = featureControl(handle, .bt_deinit);
    return if (disabled != Err.ok) disabled else deinited;
}

/// `fw_c6link_bt_start`: initialise and enable the co-processor's Bluetooth
/// controller. Retries once after reset if the co-processor reports stale state.
pub export fn fw_c6link_bt_start(link: ?*c.fw_c6link_t) callconv(.c) c.ra8_err_t {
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
