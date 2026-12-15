//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Control-transfer (CTRT) handling: SETUP decode, chapter-9 dispatch
//! into USBX, and deferred control-OUT data stage draining.

const std = @import("std");
const state = @import("state.zig");
const c = state.c;

fn packSetupLe(buf: [*]volatile u8, setup: *const c.ra8_usb_setup_t) void {
    buf[c.k_setup_idx_bmrt] = setup.bm_request_type;
    buf[c.k_setup_idx_brq] = setup.b_request;
    buf[c.k_setup_idx_val_lo] = @truncate(setup.w_value & c.k_setup_byte_mask);
    buf[c.k_setup_idx_val_hi] = @truncate((setup.w_value >> c.k_setup_byte_shift) & c.k_setup_byte_mask);
    buf[c.k_setup_idx_idx_lo] = @truncate(setup.w_index & c.k_setup_byte_mask);
    buf[c.k_setup_idx_idx_hi] = @truncate((setup.w_index >> c.k_setup_byte_shift) & c.k_setup_byte_mask);
    buf[c.k_setup_idx_len_lo] = @truncate(setup.w_length & c.k_setup_byte_mask);
    buf[c.k_setup_idx_len_hi] = @truncate((setup.w_length >> c.k_setup_byte_shift) & c.k_setup_byte_mask);
}

fn tryDeferCtrlOut(setup: *const c.ra8_usb_setup_t, tr: [*c]c.UX_SLAVE_TRANSFER) bool {
    state.volWrite(bool, &state.g_ctrl_out_pending, false);
    if ((setup.bm_request_type & state.k_ra8_usb_setup_dir_mask) == 0) {
        if (setup.w_length > 0) {
            state.g_ctrl_out_tr = @ptrCast(tr);
            state.volWrite(u16, &state.g_ctrl_out_wlen, setup.w_length);
            state.volWrite(bool, &state.g_ctrl_out_pending, true);
            _ = c.ra8_usb_dcp_out_arm(state.g_dcd.speed);
            return true;
        }
    }
    return false;
}

/// Push a decoded SETUP packet into the USBX chapter-9 dispatcher.
pub fn dispatchSetup(setup: ?*const c.ra8_usb_setup_t) c_uint {
    const s = setup orelse return c.UX_ERROR;

    packSetupLe(@ptrCast(@volatileCast(&state.g_setup_packet_buffer)), s);
    state.volInc(u32, &state.g_setup_packet_count);
    state.traceEvent(@intCast(c.k_dcd_trace_kind_setup), s.b_request, s.w_value);

    if (c._ux_system_slave == null) {
        state.volOr(u32, &state.g_dispatch_skip_reason, 0x10);
        return c.UX_ERROR;
    }

    const device = &c._ux_system_slave.*.ux_system_slave_device;
    const tr: [*c]c.UX_SLAVE_TRANSFER = &device.*.ux_slave_device_control_endpoint.ux_slave_endpoint_transfer_request;
    if (tr == null) {
        state.volOr(u32, &state.g_dispatch_skip_reason, 0x20);
        return c.UX_ERROR;
    }

    packSetupLe(@ptrCast(@volatileCast(&tr.*.ux_slave_transfer_request_setup)), s);
    tr.*.ux_slave_transfer_request_actual_length = 0;
    tr.*.ux_slave_transfer_request_current_data_pointer = tr.*.ux_slave_transfer_request_data_pointer;
    tr.*.ux_slave_transfer_request_completion_code = c.UX_SUCCESS;

    if (tryDeferCtrlOut(s, tr)) {
        return c.UX_SUCCESS;
    }

    const rc = c._ux_device_stack_control_request_process(tr);
    if (rc != c.UX_SUCCESS) {
        state.volOr(u32, &state.g_dispatch_skip_reason, 0x08);
    } else {
        state.volOr(u32, &state.g_dispatch_skip_reason, c.k_ra8_usb_skip_process_ok);
    }
    return rc;
}

fn ctrtDispatchFreshSetup(speed: c.ra8_usb_speed_t, fingerprint: u64) void {
    var setup: c.ra8_usb_setup_t = std.mem.zeroes(c.ra8_usb_setup_t);
    if (c.ra8_usb_read_setup_unconditional(speed, &setup) != c.k_ra8_ok) {
        return;
    }
    state.volInc(u32, &state.g_setup_dispatch_count);
    state.volWrite(u64, &state.g_last_dispatched_setup_fp, fingerprint);
    const ring_idx = state.volRead(u8, &state.g_dispatched_fp_ring_idx);
    state.volWrite(u64, &state.g_dispatched_fp_ring[ring_idx], fingerprint);
    state.volWrite(u8, &state.g_dispatched_fp_ring_idx, (ring_idx +% 1) & 0x03);

    if (c._ux_system_slave != null) {
        const dev = &c._ux_system_slave.*.ux_system_slave_device;
        switch (dev.*.ux_slave_device_state) {
            c.UX_DEVICE_ATTACHED, c.UX_DEVICE_ADDRESSED, c.UX_DEVICE_CONFIGURED => {},
            else => {
                dev.*.ux_slave_device_state = c.UX_DEVICE_ATTACHED;
            },
        }
    }
    const dev_state: u8 = if (c._ux_system_slave != null)
        @truncate(c._ux_system_slave.*.ux_system_slave_device.ux_slave_device_state)
    else
        @truncate(c.k_ra8_usb_state_unknown);
    state.volWrite(u8, &state.g_state_at_dispatch, dev_state);

    const rc = dispatchSetup(&setup);
    if ((setup.bm_request_type & state.k_ra8_usb_setup_dir_mask) == 0) {
        if (setup.w_length == 0) {
            _ = c.ra8_usb_control_response(speed, rc == c.UX_SUCCESS);
            state.traceEvent(@intCast(c.k_dcd_trace_kind_ccpl), setup.b_request, @truncate(rc));
        }
    }
}

fn ctrtHandleValid(speed: c.ra8_usb_speed_t) void {
    const reg = state.regBlock(speed) orelse return;
    const usbreq_live = reg.USBREQ;
    const usbval_live = reg.USBVAL;
    const usbindx_live = reg.USBINDX;
    const usbleng_live = reg.USBLENG;
    const fingerprint: u64 = @as(u64, usbreq_live) |
        (@as(u64, usbval_live) << 16) |
        (@as(u64, usbindx_live) << 32) |
        (@as(u64, usbleng_live) << state.k_ra8_usb_fp_shift_usbleng);

    reg.INTSTS0 = reg.INTSTS0 & ~@as(u16, @intCast(c.k_ra8_intsts0_mask_valid));

    var is_set_address = false;
    if ((usbreq_live & state.k_ra8_usb_usbreq_breq_mask) == state.k_ra8_usb_usbreq_set_addr) {
        if ((usbreq_live & state.k_ra8_usb_usbreq_bmrt_mask) == 0x0000) {
            if (usbleng_live == 0) {
                is_set_address = true;
            }
        }
    }
    if (is_set_address) return;

    ctrtDispatchFreshSetup(speed, fingerprint);
}

/// Handle the CTRT (control-transfer-stage) interrupt branch.
pub fn handleCtrt(speed: c.ra8_usb_speed_t, intsts0: u16) void {
    const ctsq: u16 = intsts0 & @as(u16, @intCast(c.k_ra8_intsts0_mask_ctsq));
    const have_valid = (intsts0 & @as(u16, @intCast(c.k_ra8_intsts0_mask_valid))) != 0;

    if (have_valid) {
        ctrtHandleValid(speed);
    }

    switch (ctsq) {
        c.k_ra8_ctsq_rdss, c.k_ra8_ctsq_wrss, c.k_ra8_ctsq_wrnd => {
            _ = c.ra8_usb_control_response(speed, true);
        },
        c.k_ra8_ctsq_sqer => {
            _ = c.ra8_usb_control_response(speed, false);
        },
        else => {},
    }
}

/// Drain a deferred control-OUT data stage and run chapter-9.
pub fn handleCtrlOutData(speed: c.ra8_usb_speed_t) void {
    if (!state.volRead(bool, &state.g_ctrl_out_pending)) return;

    const reg = state.regBlock(speed) orelse return;
    if ((reg.BRDYSTS & state.k_ra8_usb_dcp_brdy_bit) == 0) return;

    const tr = state.g_ctrl_out_tr;
    state.volWrite(bool, &state.g_ctrl_out_pending, false);
    state.g_ctrl_out_tr = null;
    const valid_tr = tr orelse return;

    var rx: u16 = 0;
    if (c.ra8_usb_dcp_out_read(
        speed,
        valid_tr.ux_slave_transfer_request_data_pointer,
        state.volRead(u16, &state.g_ctrl_out_wlen),
        &rx,
    ) != c.k_ra8_ok) {
        return;
    }
    valid_tr.ux_slave_transfer_request_actual_length = rx;
    state.volWrite(u32, &state.g_ctrl_out_rx, rx);
    state.volInc(u32, &state.g_ctrl_out_done);
    _ = c._ux_device_stack_control_request_process(valid_tr);
    _ = c.ra8_usb_control_response(speed, true);
}
