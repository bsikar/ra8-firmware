//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Device-state-change (DVST) path: DVSQ decode, USBX state mirror policy,
//! negotiated-speed framework re-aim, and DVST/RHST history rings.

const dvst_default = @import("dvst_default.zig");
const state = @import("state.zig");
const c = state.c;

pub fn mapDvsqToUxState(dvsq: u16) c_ulong {
    if ((dvsq & @as(u16, @intCast(c.k_ra8_dvsq_suspend))) != 0) {
        return c.UX_DEVICE_SUSPENDED;
    }
    return switch (dvsq & @as(u16, @intCast(c.k_ra8_intsts0_mask_dvsq))) {
        c.k_ra8_dvsq_default => c.UX_DEVICE_ATTACHED,
        c.k_ra8_dvsq_address => c.UX_DEVICE_ADDRESSED,
        c.k_ra8_dvsq_configured => c.UX_DEVICE_CONFIGURED,
        else => c.UX_DEVICE_ATTACHED,
    };
}

fn recordHistory(dvsq: u16) void {
    const count = state.volRead(u32, &state.g_dvst_state_history_count);
    const dvst_slot: usize = @intCast(count % state.k_ra8_usb_dcd_rhst_hist_n);
    var entry_state: u8 = @intCast(c.k_dcd_trace_nibble);
    if (c._ux_system_slave != null) {
        entry_state = @truncate(c._ux_system_slave.*.ux_system_slave_device.ux_slave_device_state &
            c.k_dcd_trace_nibble);
    }
    const high_nib: u8 = @truncate((dvsq >> c.k_ra8_int0_dvsq_shift) & c.k_dcd_trace_nibble);
    const packed_state: u8 = (high_nib << c.k_dcd_trace_nib_shift) | entry_state;
    state.volWrite(u8, &state.g_dvst_state_history[dvst_slot], packed_state);
    state.volWrite(u32, &state.g_dvst_state_history_count, count +% 1);
    state.traceEvent(@intCast(c.k_dcd_trace_kind_dvst), packed_state, 0);
}

pub fn dvstPolicyApply(device: [*c]c.UX_SLAVE_DEVICE, dvsq: u16, new_state: c_ulong) bool {
    if (new_state == @as(c_ulong, c.UX_DEVICE_SUSPENDED)) {
        return false;
    }
    if (new_state > device.*.ux_slave_device_state) {
        return true;
    }
    if (dvsq == @as(u16, @intCast(c.k_ra8_dvsq_default))) {
        _ = c._ux_device_stack_disconnect();
        return true;
    }
    return false;
}

fn handleDvst(speed: c.ra8_usb_speed_t, intsts0: u16) void {
    const dvsq: u16 = intsts0 & @as(u16, @intCast(c.k_ra8_intsts0_mask_dvsq));
    recordHistory(dvsq);

    if (dvsq == @as(u16, @intCast(c.k_ra8_dvsq_default))) {
        dvst_default.dvstDefaultState(speed);
    }

    if (c._ux_system_slave == null) return;

    const device = &c._ux_system_slave.*.ux_system_slave_device;
    const new_state = mapDvsqToUxState(dvsq);
    if ((dvsq & @as(u16, @intCast(c.k_ra8_dvsq_suspend))) == 0) {
        state.volWrite(u64, &state.g_last_dispatched_setup_fp, 0);
    }
    if (dvstPolicyApply(device, dvsq, new_state)) {
        device.*.ux_slave_device_state = new_state;
        if (c._ux_system_slave.*.ux_system_slave_change_function) |chg_fn| {
            _ = chg_fn(new_state);
        }
    }
}

fn trackSpeed(rhst: u8) void {
    if (c._ux_system_slave == null) return;

    if (rhst == state.k_ra8_usb_rhst_fs) {
        c._ux_system_slave.*.ux_system_slave_speed = c.UX_FULL_SPEED_DEVICE;
        c._ux_system_slave.*.ux_system_slave_device_framework =
            c._ux_system_slave.*.ux_system_slave_device_framework_full_speed;
        c._ux_system_slave.*.ux_system_slave_device_framework_length =
            c._ux_system_slave.*.ux_system_slave_device_framework_length_full_speed;
    } else if (rhst == state.k_ra8_usb_rhst_hs) {
        c._ux_system_slave.*.ux_system_slave_speed = c.UX_HIGH_SPEED_DEVICE;
        c._ux_system_slave.*.ux_system_slave_device_framework =
            c._ux_system_slave.*.ux_system_slave_device_framework_high_speed;
        c._ux_system_slave.*.ux_system_slave_device_framework_length =
            c._ux_system_slave.*.ux_system_slave_device_framework_length_high_speed;
    }
}

/// Capture DVSTCTR0 / RHST history, mirror speed, and dispatch DVST.
pub fn irqDvstPrelude(speed: c.ra8_usb_speed_t, intsts0: u16) void {
    state.volInc(u32, &state.g_dvst_irq_count);
    const reg = state.regBlock(speed) orelse return;
    const dvstctr0 = reg.DVSTCTR0;
    if (state.volRead(u16, &state.g_dvstctr0_at_first_dvst) == state.k_ra8_usb_u16_unset) {
        state.volWrite(u16, &state.g_dvstctr0_at_first_dvst, dvstctr0);
    }
    const rhst: u8 = @truncate(dvstctr0 & @as(u16, @intCast(c.k_ra8_usb_dvsq_field_mask)));
    const rhst_cnt = state.volRead(u32, &state.g_rhst_history_count);
    const hist_slot: usize = @intCast(rhst_cnt % state.k_ra8_usb_dcd_rhst_hist_n);
    state.volWrite(u8, &state.g_rhst_history[hist_slot], rhst);
    state.volWrite(u32, &state.g_rhst_history_count, rhst_cnt +% 1);
    trackSpeed(rhst);
    handleDvst(speed, intsts0);
}
