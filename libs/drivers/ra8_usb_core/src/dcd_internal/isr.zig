//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBFS / USBHS NVIC ISR trampolines, storm guard masking, and
//! ra8_usb_attach_handler dispatch callback routing.

const irq = @import("irq.zig");
const state = @import("state.zig");
const ra8_hal = state.ra8_hal;
const soc = state.soc;

pub const IsrHandler = *const fn (?*anyopaque) callconv(.c) void;

fn isrBumpCounts(intsts0: u16) void {
    if ((intsts0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_dvst))) != 0) {
        state.volInc(u32, &state.g_isr_dvst_count);
    }
    if ((intsts0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_ctrt))) != 0) {
        state.volInc(u32, &state.g_isr_ctrt_count);
    }
    if ((intsts0 & soc.usb.k_ra8_intsts0_mask_valid) != 0) {
        state.volInc(u32, &state.g_isr_valid_count);
    }
    if ((intsts0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_brdy))) != 0) {
        state.volInc(u32, &state.g_isr_brdy_count);
    }
    if ((intsts0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_bemp))) != 0) {
        state.volInc(u32, &state.g_isr_bemp_count);
    }
    if ((intsts0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_nrdy))) != 0) {
        state.volInc(u32, &state.g_isr_nrdy_count);
    }
    if ((intsts0 & (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_sofr))) != 0) {
        state.volInc(u32, &state.g_isr_sofr_count);
    }
}

fn eventMask() u16 {
    return (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_brdy)) |
        (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_nrdy)) |
        (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_bemp)) |
        (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_ctrt)) |
        (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_dvst)) |
        (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_vbse)) |
        soc.usb.k_ra8_intsts0_mask_valid;
}

pub fn usbfsIsr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    state.volInc(u32, &state.g_isr_invocations);

    const intsts0 = ra8_hal.abi.ra8_usb_intsts0_snapshot(ra8_hal.usb.speed_fs);
    const event_msk = eventMask();

    state.volOr(u16, &state.g_isr_intsts0_or, intsts0);

    if ((intsts0 & event_msk) == 0) {
        state.volInc(u32, &state.g_isr_spurious_run);
        if (state.volRead(u32, &state.g_isr_spurious_run) >= state.k_ra8_usb_storm_mask_run) {
            state.nvicSetEnabled(state.s_usb_irq_slot, false);
            state.volInc(u32, &state.g_dcd_irq_spurious_mask_count);
        }
    } else {
        state.volWrite(u32, &state.g_isr_spurious_run, 0);
    }

    isrBumpCounts(intsts0);
    ra8_hal.abi.ra8_usb_dispatch(ra8_hal.usb.speed_fs);
}

fn ackSpurious(speed: u8, intsts0: u16) void {
    const stuck_mask: u16 = (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_rsme)) |
        (@as(u16, 1) << @intCast(soc.usb.k_ra8_int0_bit_sofr));
    if ((intsts0 & stuck_mask) != 0) {
        _ = ra8_hal.abi.ra8_usb_clear_status(speed, intsts0 & stuck_mask);
    }
    if (speed == ra8_hal.usb.speed_hs) {
        if (state.regBlock(ra8_hal.usb.speed_hs)) |reg| {
            const int1_mask: u16 = (@as(u16, 1) << @intCast(soc.usb.k_ra8_int1_bit_bchg)) |
                (@as(u16, 1) << @intCast(soc.usb.k_ra8_int1_bit_dtch)) |
                (@as(u16, 1) << @intCast(soc.usb.k_ra8_int1_bit_attch));
            reg.INTSTS1 = ~int1_mask;
        }
    }
    state.volInc(u32, &state.g_dcd_irq_spurious_mask_count);
}

pub fn usbhsIsr(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    state.volInc(u32, &state.g_isr_invocations);

    const intsts0 = ra8_hal.abi.ra8_usb_intsts0_snapshot(ra8_hal.usb.speed_hs);
    const event_msk = eventMask();

    state.volOr(u16, &state.g_isr_intsts0_or, intsts0);

    if ((intsts0 & event_msk) == 0) {
        ackSpurious(ra8_hal.usb.speed_hs, intsts0);
        state.volInc(u32, &state.g_isr_spurious_run);
        if (state.volRead(u32, &state.g_isr_spurious_run) >= state.k_ra8_usb_storm_mask_run) {
            state.nvicSetEnabled(state.s_usb_irq_slot, false);
        }
        return;
    }
    state.volWrite(u32, &state.g_isr_spurious_run, 0);

    isrBumpCounts(intsts0);
    ra8_hal.abi.ra8_usb_dispatch(ra8_hal.usb.speed_hs);
}

pub fn pickEvent(speed: u8) u16 {
    return if (speed == ra8_hal.usb.speed_hs)
        soc.elc.k_ra8_elc_event_usbhs_int_resume
    else
        soc.elc.k_ra8_elc_event_usbfs_int;
}

pub fn pickIsr(speed: u8) IsrHandler {
    return if (speed == ra8_hal.usb.speed_hs) &usbhsIsr else &usbfsIsr;
}

pub fn eventCb(ctx: ?*anyopaque, speed: u8, status_mask: u16) callconv(.c) void {
    _ = ctx;
    irq.ux_dcd_ra8_usb_irq(speed, status_mask);
}
