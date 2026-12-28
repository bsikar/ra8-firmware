//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the Secure LPM ULPT self-wake NSC veneers (ra8_nsc_lpm).

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const ra8_nsc = @import("ra8_nsc");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const ra8_isr_slot_none: u16 = 0xFFFF;

const t_nsc_lpm_standby_ms: u32 = 100;
const t_nsc_lpm_overflow_ms: u32 = 131072000;
const t_nsc_lpm_expected_100ms: u32 = 3277;
const t_nsc_lpm_loco_stop_bit: u8 = 0x01;
const t_nsc_lpm_sentinel_count: u32 = 0xCAFEBABE;

fn prep() !void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_idle_disarm());
}

test "ra8_nsc_lpm_standby_ms: rejects zero and overflow duration" {
    try prep();

    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_lpm_standby_ms(0));
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_lpm_standby_ms(t_nsc_lpm_overflow_ms));
    // Rejected durations must not have armed WUPEN1.ULP0U or registered an ISR.
    try std.testing.expectEqual(@as(u32, 0), ra8_regs.lpm.ra8_lpm_icu_reg32(ra8_regs.lpm.ra8_lpm_wupen1_off).*);

    var slot: u16 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_isr_lookup_slot(ra8_regs.elc.ra8_elc_event_ulpt0_ulpti, &slot));
    try std.testing.expectEqual(ra8_isr_slot_none, slot);
}

// MC/DC:
// Decision in ra8_nsc_lpm_idle_prepare: `if (s_nsc_lpm_ready)`
// - Vector 1: s_nsc_lpm_ready == false -> prepares LPM, ULPT0, LOCO, ISR, WUPEN1
// - Vector 2: s_nsc_lpm_ready == true  -> idempotent fast return k_ra8_ok
test "ra8_nsc_lpm: prepare idempotent, standby arms/clears, wake count increments" {
    try prep();

    var base_wakes: u32 = t_nsc_lpm_sentinel_count;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_get_wake_count(&base_wakes));
    try std.testing.expect(base_wakes != t_nsc_lpm_sentinel_count);

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_idle_prepare());
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_idle_prepare());

    try std.testing.expect((ra8_regs.lpm.ra8_lpm_icu_reg32(ra8_regs.lpm.ra8_lpm_wupen1_off).* & @as(u32, ra8_regs.lpm.ra8_lpm_wupen1_ulpt0u)) != 0);
    try std.testing.expectEqual(@as(u8, 0), ra8_regs.lpm.ra8_lpm_sysc_reg8(ra8_regs.lpm.ra8_lpm_lococr_off).* & t_nsc_lpm_loco_stop_bit);

    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_standby_ms(t_nsc_lpm_standby_ms));

    const reg: *volatile ra8_regs.ulpt.RUlptRegs = @ptrCast(ra8_regs.ulpt.ra8_ulpt(0));
    try std.testing.expectEqual(t_nsc_lpm_expected_100ms, reg.ULPTCNT);
    try std.testing.expectEqual(@as(u8, 0), reg.ULPTCR);
    try std.testing.expectEqual(@as(u16, 0), ra8_regs.lpm.ra8_lpm_sysc_reg16(ra8_regs.lpm.ra8_lpm_prcr_off).* & @as(u16, ra8_regs.lpm.ra8_lpm_prcr_prc1_msk));

    var after_wakes: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_get_wake_count(&after_wakes));
    try std.testing.expectEqual(base_wakes + 1, after_wakes);
}

test "ra8_nsc_lpm: lazy prepare + TCSTF timeout preserves wake count and relocks PRCR" {
    try prep();

    var before: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_get_wake_count(&before));

    const reg: *volatile ra8_regs.ulpt.RUlptRegs = @ptrCast(ra8_regs.ulpt.ra8_ulpt(0));
    try std.testing.expectEqual(fw_err.ok, mocks.ra8_fake_mmio_fail_wait(&reg.ULPTCR));
    try std.testing.expectEqual(fw_err.hw_timeout, ra8_nsc.ra8_nsc_lpm_standby_ms(t_nsc_lpm_standby_ms));
    try std.testing.expectEqual(@as(u16, 0), ra8_regs.lpm.ra8_lpm_sysc_reg16(ra8_regs.lpm.ra8_lpm_prcr_off).* & @as(u16, ra8_regs.lpm.ra8_lpm_prcr_prc1_msk));

    var after: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_get_wake_count(&after));
    try std.testing.expectEqual(before, after);

    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_lpm_idle_disarm());
    try std.testing.expectEqual(@as(u32, 0), ra8_regs.lpm.ra8_lpm_icu_reg32(ra8_regs.lpm.ra8_lpm_wupen1_off).* & @as(u32, ra8_regs.lpm.ra8_lpm_wupen1_ulpt0u));
}

test "ra8_nsc_lpm_get_wake_count: rejects nullptr" {
    try prep();
    try std.testing.expectEqual(fw_err.null_ptr, ra8_nsc.ra8_nsc_lpm_get_wake_count(null));
}
