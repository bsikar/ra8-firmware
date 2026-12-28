//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `lpm` (kept external symbols only; pure-Zig implementation in `direct/lpm.zig`).

const impl = @import("direct/lpm.zig");
const lpm = @import("internal/lpm.zig");

export fn ra8_lpm_init(cfg: ?*const lpm.Config) u16 {
    return impl.ra8_lpm_init(cfg);
}

export fn ra8_lpm_prcr_unlock() u16 {
    return impl.ra8_lpm_prcr_unlock();
}

export fn ra8_lpm_prcr_relock() u16 {
    return impl.ra8_lpm_prcr_relock();
}

export fn ra8_lpm_arm_wupen0_bits(bits: u32) u16 {
    return impl.ra8_lpm_arm_wupen0_bits(bits);
}

export fn ra8_lpm_clear_wupen0_bits(bits: u32) u16 {
    return impl.ra8_lpm_clear_wupen0_bits(bits);
}

export fn ra8_lpm_arm_wupen1_bits(bits: u32) u16 {
    return impl.ra8_lpm_arm_wupen1_bits(bits);
}

export fn ra8_lpm_clear_wupen1_bits(bits: u32) u16 {
    return impl.ra8_lpm_clear_wupen1_bits(bits);
}

export fn ra8_lpm_arm_dpsier(idx: u8, value: u8) u16 {
    return impl.ra8_lpm_arm_dpsier(idx, value);
}

export fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) u16 {
    return impl.ra8_lpm_set_clock_stop(clock, stop);
}

export fn ra8_lpm_get_clock_stop(clock: u8, stop: ?*bool) u16 {
    return impl.ra8_lpm_get_clock_stop(clock, stop);
}

export fn ra8_lpm_enter_sleep(mode: u8) u16 {
    return impl.ra8_lpm_enter_sleep(mode);
}

export fn ra8_lpm_get_status(out: ?*u32) u16 {
    return impl.ra8_lpm_get_status(out);
}

export fn ra8_lpm_get_exit_cause(out: ?*u64) u16 {
    return impl.ra8_lpm_get_exit_cause(out);
}
