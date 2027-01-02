//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Control-transfer (CTRT) handling: SETUP decode, chapter-9 dispatch
//! into ra8_usb_core, and deferred control-OUT data stage draining.

const runtime_hooks = @import("runtime_hooks.zig");
const state = @import("state.zig");
const fw_core = state.fw_core;
const ra8_hal = state.ra8_hal;
const soc = state.soc;
const usb_types = state.usb_types;
const ep0_buf_bytes: usize = 4096;

fn packSetupLe(buf: *volatile [8]u8, setup: *const ra8_hal.usb.Setup) void {
    buf[state.setup_idx_bmrt] = setup.bm_request_type;
    buf[state.setup_idx_brq] = setup.b_request;
    buf[state.setup_idx_val_lo] = @truncate(setup.w_value & state.setup_byte_mask);
    buf[state.setup_idx_val_hi] = @truncate((setup.w_value >> state.setup_byte_shift) & state.setup_byte_mask);
    buf[state.setup_idx_idx_lo] = @truncate(setup.w_index & state.setup_byte_mask);
    buf[state.setup_idx_idx_hi] = @truncate((setup.w_index >> state.setup_byte_shift) & state.setup_byte_mask);
    buf[state.setup_idx_len_lo] = @truncate(setup.w_length & state.setup_byte_mask);
    buf[state.setup_idx_len_hi] = @truncate((setup.w_length >> state.setup_byte_shift) & state.setup_byte_mask);
}

fn tryDeferCtrlOut(setup: *const ra8_hal.usb.Setup, tr: *usb_types.Transfer) bool {
    state.volWrite(bool, &state.ctrl_out_pending, false);
    if ((setup.bm_request_type & state.ra8_usb_setup_dir_mask) == 0) {
        if (setup.w_length > 0) {
            if (setup.w_length > ep0_buf_bytes) {
                _ = ra8_hal.abi.ra8_usb_control_response(state.dcd.speed, false);
                return true;
            }
            state.ctrl_out_tr = tr;
            state.volWrite(u16, &state.ctrl_out_wlen, setup.w_length);
            state.volWrite(bool, &state.ctrl_out_pending, true);
            _ = ra8_hal.abi.ra8_usb_dcp_out_arm(state.dcd.speed);
            return true;
        }
    }
    return false;
}

/// Push a decoded SETUP packet into the ra8_usb_core chapter-9 dispatcher.
pub fn dispatchSetup(setup_opt: ?*const ra8_hal.usb.Setup) u32 {
    const s = setup_opt orelse return usb_types.status_error;

    packSetupLe(@volatileCast(&state.setup_packet_buffer), s);
    state.volInc(u32, &state.setup_packet_count);
    state.traceEvent(state.dcd_trace_kind_setup, s.b_request, s.w_value);

    const slave = runtime_hooks.deviceSystem() orelse {
        state.volOr(u32, &state.dispatch_skip_reason, 0x10);
        return usb_types.status_error;
    };

    const device = &slave.device;
    const tr = &device.control_endpoint.transfer_request;

    packSetupLe(@volatileCast(&tr.setup), s);
    tr.actual_len = 0;
    tr.current_data_ptr = tr.data_ptr;
    tr.completion_code = usb_types.status_ok;

    if (tryDeferCtrlOut(s, tr)) {
        return usb_types.status_ok;
    }

    const rc = runtime_hooks.deviceStackControlRequestProcess(tr);
    if (rc != usb_types.status_ok) {
        state.volOr(u32, &state.dispatch_skip_reason, 0x08);
    } else {
        state.volOr(u32, &state.dispatch_skip_reason, state.ra8_usb_skip_process_ok);
    }
    return rc;
}

fn ctrtDispatchFreshSetup(speed: u8, fingerprint: u64, captured_setup: ra8_hal.usb.Setup) void {
    var setup = captured_setup;
    state.volInc(u32, &state.setup_dispatch_count);
    state.volWrite(u64, &state.last_dispatched_setup_fp, fingerprint);
    if (comptime state.enable_diag) {
        const ring_idx = state.volRead(u8, &state.dispatched_fp_ring_idx);
        state.volWrite(u64, &state.dispatched_fp_ring[ring_idx], fingerprint);
        state.volWrite(u8, &state.dispatched_fp_ring_idx, (ring_idx +% 1) & 0x03);
    }

    if (runtime_hooks.deviceSystem()) |slave| {
        const dev = &slave.device;
        switch (dev.state) {
            usb_types.device_state_attached, usb_types.device_state_addressed, usb_types.device_state_configured => {},
            else => {
                dev.state = usb_types.device_state_attached;
            },
        }
    }
    const dev_state: u8 = if (runtime_hooks.deviceSystem()) |slave|
        @truncate(slave.device.state)
    else
        state.ra8_usb_state_unknown;
    state.volWrite(u8, &state.state_at_dispatch, dev_state);

    const rc = dispatchSetup(&setup);
    if ((setup.bm_request_type & state.ra8_usb_setup_dir_mask) == 0) {
        if (setup.w_length == 0) {
            _ = ra8_hal.abi.ra8_usb_control_response(speed, rc == usb_types.status_ok);
            state.traceEvent(state.dcd_trace_kind_ccpl, setup.b_request, @truncate(rc));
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
        (@as(u64, usbleng_live) << state.ra8_usb_fp_shift_usbleng);

    const captured = ra8_hal.usb.Setup{
        .bm_request_type = @truncate(usbreq_live & state.setup_byte_mask),
        .b_request = @truncate((usbreq_live >> state.setup_byte_shift) & state.setup_byte_mask),
        .w_value = usbval_live,
        .w_index = usbindx_live,
        .w_length = usbleng_live,
    };
    reg.INTSTS0 = ~soc.usb.ra8_intsts0_mask_valid;

    var is_set_address = false;
    if ((usbreq_live & state.ra8_usb_usbreq_breq_mask) == state.ra8_usb_usbreq_set_addr) {
        if ((usbreq_live & state.ra8_usb_usbreq_bmrt_mask) == 0x0000) {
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
    const ctsq: u16 = intsts0 & soc.usb.ra8_intsts0_mask_ctsq;
    const have_valid = (intsts0 & soc.usb.ra8_intsts0_mask_valid) != 0;

    if (have_valid) {
        ctrtHandleValid(speed);
    }

    switch (ctsq) {
        soc.usb.ra8_ctsq_rdss, soc.usb.ra8_ctsq_wrss, soc.usb.ra8_ctsq_wrnd => {
            _ = ra8_hal.abi.ra8_usb_control_response(speed, true);
        },
        soc.usb.ra8_ctsq_sqer => {
            _ = ra8_hal.abi.ra8_usb_control_response(speed, false);
        },
        else => {},
    }
}

/// Drain a deferred control-OUT data stage and run chapter-9.
pub fn handleCtrlOutData(speed: u8) void {
    if (!state.volRead(bool, &state.ctrl_out_pending)) return;

    const reg = state.regBlock(speed) orelse return;
    if ((reg.BRDYSTS & state.ra8_usb_dcp_brdy_bit) == 0) return;

    const tr = state.ctrl_out_tr;
    state.volWrite(bool, &state.ctrl_out_pending, false);
    state.ctrl_out_tr = null;
    const valid_tr = tr orelse return;
    const data_ptr = valid_tr.data_ptr orelse return;

    const wlen = state.volRead(u16, &state.ctrl_out_wlen);
    if (wlen > ep0_buf_bytes) {
        _ = ra8_hal.abi.ra8_usb_control_response(speed, false);
        return;
    }
    var rx: u16 = 0;
    if (ra8_hal.abi.ra8_usb_dcp_out_read(
        speed,
        data_ptr,
        wlen,
        &rx,
    ) != fw_core.err.ok) {
        _ = ra8_hal.abi.ra8_usb_control_response(speed, false);
        return;
    }
    valid_tr.actual_len = rx;
    state.volWrite(u32, &state.ctrl_out_rx, rx);
    state.volWrite(bool, &state.ctrl_out_done, true);
    _ = runtime_hooks.deviceStackControlRequestProcess(valid_tr);
    _ = ra8_hal.abi.ra8_usb_control_response(speed, true);
}
