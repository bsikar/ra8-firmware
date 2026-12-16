//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DVSQ=Default branch of the DVST handler: persistent SETUP-mirror
//! capture, unconditional Default-state dispatch, and bus-reset DCP re-arm.

const setup_mod = @import("setup.zig");
const state = @import("state.zig");
const soc = state.soc;
const ra8_hal = state.ra8_hal;

var s_prev_dcpctr_sqmon: u16 = 0;

fn captureSetupMirror(usbreq_live: u16, usbval_live: u16, usbindx_live: u16, usbleng_live: u16) void {
    if ((usbreq_live | usbval_live | usbindx_live | usbleng_live) == 0) return;

    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_bmrt], @truncate(usbreq_live & state.k_setup_byte_mask));
    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_brq], @truncate((usbreq_live >> state.k_setup_byte_shift) & state.k_setup_byte_mask));
    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_val_lo], @truncate(usbval_live & state.k_setup_byte_mask));
    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_val_hi], @truncate((usbval_live >> state.k_setup_byte_shift) & state.k_setup_byte_mask));
    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_idx_lo], @truncate(usbindx_live & state.k_setup_byte_mask));
    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_idx_hi], @truncate((usbindx_live >> state.k_setup_byte_shift) & state.k_setup_byte_mask));
    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_len_lo], @truncate(usbleng_live & state.k_setup_byte_mask));
    state.volWrite(u8, &state.g_setup_packet_buffer[state.k_setup_idx_len_hi], @truncate((usbleng_live >> state.k_setup_byte_shift) & state.k_setup_byte_mask));
    state.volInc(u32, &state.g_setup_packet_count);
    if (state.volRead(u16, &state.g_usbreq_first_nonzero) == 0) {
        state.volWrite(u16, &state.g_usbreq_first_nonzero, usbreq_live);
    }
}

fn dispatchIfNew(
    reg: *volatile soc.usb.r_usb_regs_t,
    usbreq_live: u16,
    usbval_live: u16,
    usbindx_live: u16,
    usbleng_live: u16,
) void {
    if (usbreq_live == state.volRead(u16, &state.g_last_dispatched_usbreq)) {
        state.volOr(u32, &state.g_dispatch_skip_reason, state.k_ra8_usb_skip_usbreq_unchanged);
        return;
    }

    const setup: ra8_hal.usb.Setup = .{
        .bm_request_type = @truncate(usbreq_live & state.k_setup_byte_mask),
        .b_request = @truncate((usbreq_live >> state.k_setup_byte_shift) & state.k_setup_byte_mask),
        .w_value = usbval_live,
        .w_index = usbindx_live,
        .w_length = usbleng_live,
    };

    state.volInc(u32, &state.g_setup_token_observed);
    state.volInc(u32, &state.g_setup_dispatch_count);
    state.volInc(u32, &state.g_unconditional_dispatch_count);
    _ = setup_mod.dispatchSetup(&setup);
    state.volWrite(u16, &state.g_last_dispatched_usbreq, usbreq_live);

    reg.INTSTS0 = reg.INTSTS0 & ~soc.usb.k_ra8_intsts0_mask_valid;
    reg.DCPCTR = reg.DCPCTR & ~state.k_ra8_dcpctr_mask_sqmon;
}

/// Process the DVSQ=Default branch of DVST handling.
pub fn dvstDefaultState(speed: u8) void {
    const reg_opt = state.regBlock(speed);
    if (reg_opt) |reg| {
        const dcpctr_pre = reg.DCPCTR;
        state.volWrite(u16, &state.g_dcpctr_pre_rearm, dcpctr_pre);
        state.volOr(u16, &state.g_dcpctr_bit_map_observed, dcpctr_pre);

        const now_sqmon = dcpctr_pre & state.k_ra8_dcpctr_mask_sqmon;
        state.volInc(u32, &state.g_dispatch_attempts);
        const intsts0_pre = reg.INTSTS0;
        state.volWrite(u16, &state.g_intsts0_at_sqmon_edge, intsts0_pre);
        state.volWrite(u16, &state.g_intsts0_observed_or_recent, intsts0_pre);

        const usbreq_live = reg.USBREQ;
        const usbval_live = reg.USBVAL;
        const usbindx_live = reg.USBINDX;
        const usbleng_live = reg.USBLENG;

        captureSetupMirror(usbreq_live, usbval_live, usbindx_live, usbleng_live);
        dispatchIfNew(reg, usbreq_live, usbval_live, usbindx_live, usbleng_live);
        state.volWrite(u16, &s_prev_dcpctr_sqmon, now_sqmon);
    }
    _ = ra8_hal.abi.ra8_usb_device_busreset_rearm(speed);
    state.volInc(u32, &state.g_busreset_rearm_count);
    if (reg_opt) |reg| {
        state.volWrite(u16, &state.g_dcpctr_after_rearm, reg.DCPCTR);
        state.volWrite(u16, &state.g_intenb0_after_rearm, reg.INTENB0);
        state.volWrite(u16, &state.g_cfifosel_after_rearm, reg.CFIFOSEL);
    }
}
