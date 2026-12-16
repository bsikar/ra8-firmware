//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX DCD endpoint create/destroy/stall helpers and function trampoline.

const state = @import("state.zig");
const xfer = @import("xfer.zig");
const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const ux = state.ux;

fn endpointArmOutPid(pipe: u8, ep_addr: u8) void {
    if ((ep_addr & state.k_ra8_usb_ep_addr_dir_in_bit) != 0) return;

    state.g_orphan_len = 0;
    var auto_echo_pipe = false;
    if (state.volRead(u32, &state.g_dcd_auto_echo_enable) != 0) {
        if (pipe == state.g_dcd_auto_echo_out_pipe) {
            auto_echo_pipe = true;
        }
    }
    if (auto_echo_pipe) {
        _ = ra8_hal.abi.ra8_usb_rearm_out_pipe(state.g_dcd.speed, pipe);
    } else {
        _ = ra8_hal.abi.ra8_usb_park_out_pipe(state.g_dcd.speed, pipe);
    }
}

fn endpointCreate(ep_opt: ?*ux.UxSlaveEndpoint) c_uint {
    state.volInc(u32, &state.g_diag.ep_create_calls);
    const ep = ep_opt orelse return ux.UX_ERROR;

    const ep_addr: u8 = ep.ux_slave_endpoint_descriptor.bEndpointAddress;
    const pipe = state.epToPipe(ep_addr);
    if (pipe == 0 or pipe >= state.k_ux_dcd_ra8_usb_max_pipes) {
        return ux.UX_SUCCESS;
    }

    const dir: u8 = if ((ep_addr & state.k_ra8_usb_ep_addr_dir_in_bit) != 0)
        ra8_hal.usb.ep_dir_in
    else
        ra8_hal.usb.ep_dir_out;

    const ep_type: u8 = switch (ep.ux_slave_endpoint_descriptor.bmAttributes & 0x03) {
        0x02 => ra8_hal.usb.ep_type_bulk,
        0x03 => ra8_hal.usb.ep_type_intr,
        0x01 => ra8_hal.usb.ep_type_iso,
        else => return ux.UX_ERROR,
    };

    const max_pkt: u16 = ep.ux_slave_endpoint_descriptor.wMaxPacketSize;
    if (ra8_hal.abi.ra8_usb_configure_endpoint(
        state.g_dcd.speed,
        pipe,
        ep_addr & state.k_ra8_usb_ep_addr_num_mask,
        dir,
        ep_type,
        max_pkt,
    ) != fw_core.err.k_ra8_ok) {
        state.volInc(u32, &state.g_diag.ep_create_fail);
        return ux.UX_ERROR;
    }

    state.g_dcd.pipes[pipe].ep_addr = ep_addr;
    state.g_dcd.pipes[pipe].dir_in = if ((ep_addr & state.k_ra8_usb_ep_addr_dir_in_bit) != 0) 1 else 0;
    state.g_dcd.pipes[pipe].max_pkt = max_pkt;
    endpointArmOutPid(pipe, ep_addr);
    return ux.UX_SUCCESS;
}

fn endpointStall(ep_opt: ?*ux.UxSlaveEndpoint) c_uint {
    const ep = ep_opt orelse return ux.UX_ERROR;
    const pipe = state.epToPipe(ep.ux_slave_endpoint_descriptor.bEndpointAddress);
    if (pipe >= state.k_ux_dcd_ra8_usb_max_pipes) return ux.UX_ERROR;
    return if (ra8_hal.abi.ra8_usb_stall_endpoint(state.g_dcd.speed, pipe) == fw_core.err.k_ra8_ok) ux.UX_SUCCESS else ux.UX_ERROR;
}

fn endpointDestroy(ep_opt: ?*ux.UxSlaveEndpoint) c_uint {
    const ep = ep_opt orelse return ux.UX_ERROR;
    const pipe = state.epToPipe(ep.ux_slave_endpoint_descriptor.bEndpointAddress);
    if (pipe < state.k_ux_dcd_ra8_usb_max_pipes) {
        state.g_dcd.pipes[pipe].xfer = null;
    }
    return ux.UX_SUCCESS;
}

fn countChangeState(target_state: c_ulong) void {
    if (target_state == ux.UX_DEVICE_ATTACHED) {
        state.volInc(u32, &state.g_diag.chg_state_attached);
    }
    if (target_state == ux.UX_DEVICE_CONFIGURED) {
        state.volInc(u32, &state.g_diag.chg_state_configured);
    }
}

/// USBX device-side DCD function dispatcher trampoline.
pub export fn _ux_dcd_ra8_usb_function(
    dcd: ?*ux.UxSlaveDcd,
    function: c_uint,
    parameter: ?*anyopaque,
) callconv(.c) c_uint {
    _ = dcd;
    if (state.g_dcd.state == state.k_ux_dcd_ra8_usb_state_uninit) {
        return ux.UX_CONTROLLER_UNKNOWN;
    }

    switch (function) {
        ux.UX_DCD_TRANSFER_REQUEST => return xfer.transferRequest(@ptrCast(@alignCast(parameter))),
        ux.UX_DCD_TRANSFER_ABORT => return ux.UX_SUCCESS,
        ux.UX_DCD_CREATE_ENDPOINT => return endpointCreate(@ptrCast(@alignCast(parameter))),
        ux.UX_DCD_DESTROY_ENDPOINT => return endpointDestroy(@ptrCast(@alignCast(parameter))),
        ux.UX_DCD_RESET_ENDPOINT => return ux.UX_SUCCESS,
        ux.UX_DCD_STALL_ENDPOINT => return endpointStall(@ptrCast(@alignCast(parameter))),
        ux.UX_DCD_SET_DEVICE_ADDRESS => return ux.UX_SUCCESS,
        ux.UX_DCD_GET_FRAME_NUMBER => {
            if (parameter) |ptr| {
                @as(*c_ulong, @ptrCast(@alignCast(ptr))).* = 0;
            }
            return ux.UX_SUCCESS;
        },
        ux.UX_DCD_CHANGE_STATE => {
            const target_state: c_ulong = @intFromPtr(parameter);
            countChangeState(target_state);
            state.g_dcd.state = if (target_state != 0)
                state.k_ux_dcd_ra8_usb_state_active
            else
                state.k_ux_dcd_ra8_usb_state_ready;
            return ux.UX_SUCCESS;
        },
        ux.UX_DCD_ENDPOINT_STATUS, ux.UX_DCD_ISR_PENDING => return ux.UX_SUCCESS,
        else => return ux.UX_FUNCTION_NOT_SUPPORTED,
    }
}
