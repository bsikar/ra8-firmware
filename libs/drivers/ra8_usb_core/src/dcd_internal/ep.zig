//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_usb_core DCD endpoint create/destroy/stall helpers and function trampoline.

const state = @import("state.zig");
const xfer = @import("xfer.zig");
const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const usb_types = state.usb_types;

fn endpointArmOutPid(pipe: u8, ep_addr: u8) void {
    if ((ep_addr & state.ra8_usb_ep_addr_dir_in_bit) != 0) return;

    state.orphan_len = 0;
    var auto_echo_pipe = false;
    if (state.volRead(bool, &state.dcd_auto_echo_enable)) {
        if (pipe == state.dcd_auto_echo_out_pipe) {
            auto_echo_pipe = true;
        }
    }
    if (auto_echo_pipe) {
        _ = ra8_hal.abi.ra8_usb_rearm_out_pipe(state.dcd.speed, pipe);
    } else {
        _ = ra8_hal.abi.ra8_usb_park_out_pipe(state.dcd.speed, pipe);
    }
}

fn endpointCreate(ep_opt: ?*usb_types.Endpoint) u32 {
    state.volInc(u32, &state.diag.ep_create_calls);
    const ep = ep_opt orelse return usb_types.status_error;

    const ep_addr: u8 = ep.descriptor.bEndpointAddress;
    const pipe = state.epToPipe(ep_addr);
    if (pipe == 0 or pipe >= state.ra8_usb_dcd_max_pipes) {
        return usb_types.status_ok;
    }

    const dir: u8 = if ((ep_addr & state.ra8_usb_ep_addr_dir_in_bit) != 0)
        ra8_hal.usb.ep_dir_in
    else
        ra8_hal.usb.ep_dir_out;

    const ep_type: u8 = switch (ep.descriptor.bmAttributes & 0x03) {
        0x02 => ra8_hal.usb.ep_type_bulk,
        0x03 => ra8_hal.usb.ep_type_intr,
        0x01 => ra8_hal.usb.ep_type_iso,
        else => return usb_types.status_error,
    };

    const max_pkt: u16 = ep.descriptor.wMaxPacketSize;
    if (ra8_hal.abi.ra8_usb_configure_endpoint(
        state.dcd.speed,
        pipe,
        ep_addr & state.ra8_usb_ep_addr_num_mask,
        dir,
        ep_type,
        max_pkt,
    ) != fw_core.err.ok) {
        state.volInc(u32, &state.diag.ep_create_fail);
        return usb_types.status_error;
    }

    state.dcd.pipes[pipe].ep_addr = ep_addr;
    state.dcd.pipes[pipe].dir_in = if ((ep_addr & state.ra8_usb_ep_addr_dir_in_bit) != 0) 1 else 0;
    state.dcd.pipes[pipe].max_pkt = max_pkt;
    endpointArmOutPid(pipe, ep_addr);
    return usb_types.status_ok;
}

fn endpointStall(ep_opt: ?*usb_types.Endpoint) u32 {
    const ep = ep_opt orelse return usb_types.status_error;
    const pipe = state.epToPipe(ep.descriptor.bEndpointAddress);
    if (pipe >= state.ra8_usb_dcd_max_pipes) return usb_types.status_error;
    return if (ra8_hal.abi.ra8_usb_stall_endpoint(state.dcd.speed, pipe) == fw_core.err.ok) usb_types.status_ok else usb_types.status_error;
}

fn endpointDestroy(ep_opt: ?*usb_types.Endpoint) u32 {
    const ep = ep_opt orelse return usb_types.status_error;
    const pipe = state.epToPipe(ep.descriptor.bEndpointAddress);
    if (pipe < state.ra8_usb_dcd_max_pipes) {
        state.dcd.pipes[pipe].xfer = null;
    }
    return usb_types.status_ok;
}

fn countChangeState(target_state: usize) void {
    if (target_state == usb_types.device_state_attached) {
        state.volInc(u32, &state.diag.chg_state_attached);
    }
    if (target_state == usb_types.device_state_configured) {
        state.volInc(u32, &state.diag.chg_state_configured);
    }
}

/// ra8_usb_core device-side DCD function dispatcher trampoline.
pub fn _ra8_usb_dcd_function(
    dcd: ?*usb_types.Dcd,
    function: u32,
    parameter: ?*anyopaque,
) u32 {
    _ = dcd;
    if (state.dcd.state == state.dcd_state_uninit) {
        return usb_types.controller_unknown;
    }

    switch (function) {
        usb_types.dcd_cmd_transfer_request => return xfer.transferRequest(@ptrCast(@alignCast(parameter))),
        usb_types.dcd_cmd_transfer_abort => return usb_types.status_ok,
        usb_types.dcd_cmd_create_endpoint => return endpointCreate(@ptrCast(@alignCast(parameter))),
        usb_types.dcd_cmd_destroy_endpoint => return endpointDestroy(@ptrCast(@alignCast(parameter))),
        usb_types.dcd_cmd_reset_endpoint => return usb_types.status_ok,
        usb_types.dcd_cmd_stall_endpoint => return endpointStall(@ptrCast(@alignCast(parameter))),
        usb_types.dcd_cmd_set_device_address => return usb_types.status_ok,
        usb_types.dcd_cmd_get_frame_number => {
            if (parameter) |ptr| {
                @as(*usize, @ptrCast(@alignCast(ptr))).* = 0;
            }
            return usb_types.status_ok;
        },
        usb_types.dcd_cmd_change_state => {
            const target_state: usize = @intFromPtr(parameter);
            countChangeState(target_state);
            state.dcd.state = if (target_state != 0)
                state.dcd_state_active
            else
                state.dcd_state_ready;
            return usb_types.status_ok;
        },
        usb_types.dcd_cmd_endpoint_status, usb_types.dcd_cmd_isr_pending => return usb_types.status_ok,
        else => return usb_types.status_not_supported,
    }
}
