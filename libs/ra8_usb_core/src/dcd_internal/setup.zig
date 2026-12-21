//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Control-transfer (CTRT) handling: SETUP decode, chapter-9 dispatch
//! into USBX, and deferred control-OUT data stage draining.

const state = @import("state.zig");
const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const soc = state.soc;
const ux = state.ux;
const k_ep0_buf_bytes: usize = 4096;

fn packSetupLe(buf: [*]volatile u8, setup: *const ra8_hal.usb.Setup) void {
    buf[state.k_setup_idx_bmrt] = setup.bm_request_type;
    buf[state.k_setup_idx_brq] = setup.b_request;
    buf[state.k_setup_idx_val_lo] = @truncate(setup.w_value & state.k_setup_byte_mask);
    buf[state.k_setup_idx_val_hi] = @truncate((setup.w_value >> state.k_setup_byte_shift) & state.k_setup_byte_mask);
    buf[state.k_setup_idx_idx_lo] = @truncate(setup.w_index & state.k_setup_byte_mask);
    buf[state.k_setup_idx_idx_hi] = @truncate((setup.w_index >> state.k_setup_byte_shift) & state.k_setup_byte_mask);
    buf[state.k_setup_idx_len_lo] = @truncate(setup.w_length & state.k_setup_byte_mask);
    buf[state.k_setup_idx_len_hi] = @truncate((setup.w_length >> state.k_setup_byte_shift) & state.k_setup_byte_mask);
}

fn tryDeferCtrlOut(setup: *const ra8_hal.usb.Setup, tr: *ux.UxSlaveTransfer) bool {
    state.volWrite(bool, &state.g_ctrl_out_pending, false);
    if ((setup.bm_request_type & state.k_ra8_usb_setup_dir_mask) == 0) {
        if (setup.w_length > 0) {
            if (setup.w_length > k_ep0_buf_bytes) {
                _ = ra8_hal.abi.ra8_usb_control_response(state.g_dcd.speed, false);
                return true;
            }
            state.g_ctrl_out_tr = tr;
            state.volWrite(u16, &state.g_ctrl_out_wlen, setup.w_length);
            state.volWrite(bool, &state.g_ctrl_out_pending, true);
            _ = ra8_hal.abi.ra8_usb_dcp_out_arm(state.g_dcd.speed);
            return true;
        }
    }
    return false;
}

/// Push a decoded SETUP packet into the USBX chapter-9 dispatcher.
pub fn dispatchSetup(setup_opt: ?*const ra8_hal.usb.Setup) u32 {
    const s = setup_opt orelse return ux.UX_ERROR;

    packSetupLe(@ptrCast(@volatileCast(&state.g_setup_packet_buffer)), s);
    state.volInc(u32, &state.g_setup_packet_count);
    state.traceEvent(state.k_dcd_trace_kind_setup, s.b_request, s.w_value);

    const slave = ux._ux_system_slave orelse {
        state.volOr(u32, &state.g_dispatch_skip_reason, 0x10);
        return ux.UX_ERROR;
    };

    const device = &slave.ux_system_slave_device;
    const tr = &device.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request;

    packSetupLe(@ptrCast(@volatileCast(&tr.ux_slave_transfer_request_setup)), s);
    tr.ux_slave_transfer_request_actual_length = 0;
    tr.ux_slave_transfer_request_current_data_pointer = tr.ux_slave_transfer_request_data_pointer;
    tr.ux_slave_transfer_request_completion_code = ux.UX_SUCCESS;

    if (tryDeferCtrlOut(s, tr)) {
        return ux.UX_SUCCESS;
    }

    const rc = ux._ux_device_stack_control_request_process(tr);
    if (rc != ux.UX_SUCCESS) {
        state.volOr(u32, &state.g_dispatch_skip_reason, 0x08);
    } else {
        state.volOr(u32, &state.g_dispatch_skip_reason, state.k_ra8_usb_skip_process_ok);
    }
    return rc;
}

fn ctrtDispatchFreshSetup(speed: u8, fingerprint: u64, captured_setup: ra8_hal.usb.Setup) void {
    var setup = captured_setup;
    state.volInc(u32, &state.g_setup_dispatch_count);
    state.volWrite(u64, &state.g_last_dispatched_setup_fp, fingerprint);
    const ring_idx = state.volRead(u8, &state.g_dispatched_fp_ring_idx);
    state.volWrite(u64, &state.g_dispatched_fp_ring[ring_idx], fingerprint);
    state.volWrite(u8, &state.g_dispatched_fp_ring_idx, (ring_idx +% 1) & 0x03);

    if (ux._ux_system_slave) |slave| {
        const dev = &slave.ux_system_slave_device;
        switch (dev.ux_slave_device_state) {
            ux.UX_DEVICE_ATTACHED, ux.UX_DEVICE_ADDRESSED, ux.UX_DEVICE_CONFIGURED => {},
            else => {
                dev.ux_slave_device_state = ux.UX_DEVICE_ATTACHED;
            },
        }
    }
    const dev_state: u8 = if (ux._ux_system_slave) |slave|
        @truncate(slave.ux_system_slave_device.ux_slave_device_state)
    else
        state.k_ra8_usb_state_unknown;
    state.volWrite(u8, &state.g_state_at_dispatch, dev_state);

    const rc = dispatchSetup(&setup);
    if ((setup.bm_request_type & state.k_ra8_usb_setup_dir_mask) == 0) {
        if (setup.w_length == 0) {
            _ = ra8_hal.abi.ra8_usb_control_response(speed, rc == ux.UX_SUCCESS);
            state.traceEvent(state.k_dcd_trace_kind_ccpl, setup.b_request, @truncate(rc));
        }
    }
}

fn ctrtHandleValid(speed: u8) void {
    const reg = state.regBlock(speed) orelse return;
    const usbreq_live = reg.USBREQ;
    const usbval_live = reg.USBVAL;
    const usbindx_live = reg.USBINDX;
    const usbleng_live = reg.USBLENG;
    const fingerprint: u64 = @as(u64, usbreq_live) |
        (@as(u64, usbval_live) << 16) |
        (@as(u64, usbindx_live) << 32) |
        (@as(u64, usbleng_live) << state.k_ra8_usb_fp_shift_usbleng);

    const captured = ra8_hal.usb.Setup{
        .bm_request_type = @truncate(usbreq_live & state.k_setup_byte_mask),
        .b_request = @truncate((usbreq_live >> state.k_setup_byte_shift) & state.k_setup_byte_mask),
        .w_value = usbval_live,
        .w_index = usbindx_live,
        .w_length = usbleng_live,
    };
    reg.INTSTS0 = ~soc.usb.k_ra8_intsts0_mask_valid;

    var is_set_address = false;
    if ((usbreq_live & state.k_ra8_usb_usbreq_breq_mask) == state.k_ra8_usb_usbreq_set_addr) {
        if ((usbreq_live & state.k_ra8_usb_usbreq_bmrt_mask) == 0x0000) {
            if (usbleng_live == 0) {
                is_set_address = true;
            }
        }
    }
    if (is_set_address) return;

    ctrtDispatchFreshSetup(speed, fingerprint, captured);
}

/// Handle the CTRT (control-transfer-stage) interrupt branch.
pub fn handleCtrt(speed: u8, intsts0: u16) void {
    const ctsq: u16 = intsts0 & soc.usb.k_ra8_intsts0_mask_ctsq;
    const have_valid = (intsts0 & soc.usb.k_ra8_intsts0_mask_valid) != 0;

    if (have_valid) {
        ctrtHandleValid(speed);
    }

    switch (ctsq) {
        soc.usb.k_ra8_ctsq_rdss, soc.usb.k_ra8_ctsq_wrss, soc.usb.k_ra8_ctsq_wrnd => {
            _ = ra8_hal.abi.ra8_usb_control_response(speed, true);
        },
        soc.usb.k_ra8_ctsq_sqer => {
            _ = ra8_hal.abi.ra8_usb_control_response(speed, false);
        },
        else => {},
    }
}

/// Drain a deferred control-OUT data stage and run chapter-9.
pub fn handleCtrlOutData(speed: u8) void {
    if (!state.volRead(bool, &state.g_ctrl_out_pending)) return;

    const reg = state.regBlock(speed) orelse return;
    if ((reg.BRDYSTS & state.k_ra8_usb_dcp_brdy_bit) == 0) return;

    const tr = state.g_ctrl_out_tr;
    state.volWrite(bool, &state.g_ctrl_out_pending, false);
    state.g_ctrl_out_tr = null;
    const valid_tr = tr orelse return;
    const data_ptr = valid_tr.ux_slave_transfer_request_data_pointer orelse return;

    const wlen = state.volRead(u16, &state.g_ctrl_out_wlen);
    if (wlen > k_ep0_buf_bytes) {
        _ = ra8_hal.abi.ra8_usb_control_response(speed, false);
        return;
    }
    var rx: u16 = 0;
    if (ra8_hal.abi.ra8_usb_dcp_out_read(
        speed,
        data_ptr,
        wlen,
        &rx,
    ) != fw_core.err.k_ra8_ok) {
        _ = ra8_hal.abi.ra8_usb_control_response(speed, false);
        return;
    }
    valid_tr.ux_slave_transfer_request_actual_length = rx;
    state.volWrite(u32, &state.g_ctrl_out_rx, rx);
    state.volInc(u32, &state.g_ctrl_out_done);
    _ = ux._ux_device_stack_control_request_process(valid_tr);
    _ = ra8_hal.abi.ra8_usb_control_response(speed, true);
}
