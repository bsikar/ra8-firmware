//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `lpm` (kept external symbols only; pure-Zig implementation in `direct/lpm.zig`).

const impl = @import("direct/lpm.zig");
const lpm = @import("internal/lpm.zig");

pub fn ra8_lpm_init(cfg: ?*const lpm.Config) u16 {
    return impl.ra8_lpm_init(cfg);
}

pub fn ra8_lpm_prcr_unlock() u16 {
    return impl.ra8_lpm_prcr_unlock();
}

pub fn ra8_lpm_prcr_relock() u16 {
    return impl.ra8_lpm_prcr_relock();
}

pub fn ra8_lpm_arm_wupen0_bits(bits: u32) u16 {
    return impl.ra8_lpm_arm_wupen0_bits(bits);
}

pub fn ra8_lpm_clear_wupen0_bits(bits: u32) u16 {
    return impl.ra8_lpm_clear_wupen0_bits(bits);
}

pub fn ra8_lpm_arm_wupen1_bits(bits: u32) u16 {
    return impl.ra8_lpm_arm_wupen1_bits(bits);
}

pub fn ra8_lpm_clear_wupen1_bits(bits: u32) u16 {
    return impl.ra8_lpm_clear_wupen1_bits(bits);
}

pub fn ra8_lpm_arm_dpsier(idx: u8, value: u8) u16 {
    return impl.ra8_lpm_arm_dpsier(idx, value);
}

pub fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) u16 {
    return impl.ra8_lpm_set_clock_stop(clock, stop);
}

pub fn ra8_lpm_get_clock_stop(clock: u8, stop: ?*bool) u16 {
    return impl.ra8_lpm_get_clock_stop(clock, stop);
}

pub fn ra8_lpm_enter_sleep(mode: u8) u16 {
    return impl.ra8_lpm_enter_sleep(mode);
}

pub fn ra8_lpm_get_status(out: ?*u32) u16 {
    return impl.ra8_lpm_get_status(out);
}

pub fn ra8_lpm_get_exit_cause(out: ?*u64) u16 {
    return impl.ra8_lpm_get_exit_cause(out);
}
