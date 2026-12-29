//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig HAL ABI types, enum/flag constants, and inline wait helpers
//! shared by `tests/hal/tests/*` (zero `extern fn`, zero `export fn`).

const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

const Ra8Err = fw_core.err.Err;
const Ra8ElcEvent = soc.elc.Ra8ElcEvent;

pub const Ra8HwErrBudget = u32;
pub const ra8_hw_budget_short: Ra8HwErrBudget = 0x0000_0400;
pub inline fn ra8_hw_wait_flag_set8(reg: ?*const volatile u8, mask: u8, budget: u32) Ra8Err {
    const ptr = reg orelse return fw_core.err.null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (mocks.fake_mmio.ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) != 0)) {
            return fw_core.err.ok;
        }
    }
    return fw_core.err.hw_timeout;
}
pub inline fn ra8_hw_wait_flag_clear8(reg: ?*const volatile u8, mask: u8, budget: u32) Ra8Err {
    const ptr = reg orelse return fw_core.err.null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (mocks.fake_mmio.ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) == 0)) {
            return fw_core.err.ok;
        }
    }
    return fw_core.err.hw_timeout;
}
pub inline fn ra8_hw_wait_flag_set32(reg: ?*const volatile u32, mask: u32, budget: u32) Ra8Err {
    const ptr = reg orelse return fw_core.err.null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (mocks.fake_mmio.ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) != 0)) {
            return fw_core.err.ok;
        }
    }
    return fw_core.err.hw_timeout;
}
pub inline fn ra8_hw_wait_flag_clear32(reg: ?*const volatile u32, mask: u32, budget: u32) Ra8Err {
    const ptr = reg orelse return fw_core.err.null_ptr;
    var i: u32 = 0;
    while (i < budget) : (i += 1) {
        if (mocks.fake_mmio.ra8_fake_mmio_wait_eval(ptr, i, (ptr.* & mask) == 0)) {
            return fw_core.err.ok;
        }
    }
    return fw_core.err.hw_timeout;
}
pub const Ra8IsrSlotCount = u16;
pub const ra8_isr_slot_count: Ra8IsrSlotCount = 96;
pub const Ra8IsrInvalidSlot = u16;
pub const ra8_isr_slot_none: Ra8IsrInvalidSlot = 0xFFFF;
pub const Ra8DmaChannelCount = u8;
pub const ra8_dma_channel_count: Ra8DmaChannelCount = 8;
pub const Ra8DmacWidth = u8;
pub const ra8_dmac_width_byte: Ra8DmacWidth = 0;
pub const ra8_dmac_width_half: Ra8DmacWidth = 1;
pub const ra8_dmac_width_word: Ra8DmacWidth = 2;
pub const Ra8Port = u8;
pub const ra8_port_0: Ra8Port = 0;
pub const ra8_port_1: Ra8Port = 1;
pub const ra8_port_14: Ra8Port = 14;
pub const Ra8Pin = u8;
pub const ra8_pin_0: Ra8Pin = 0;
pub const ra8_pin_2: Ra8Pin = 2;
pub const ra8_pin_15: Ra8Pin = 15;
pub const Ra8PortPin = u16;
pub const Ra8Level = u8;
pub const ra8_level_low: Ra8Level = 0;
pub const ra8_level_high: Ra8Level = 1;
pub const Ra8PinPull = u8;
pub const ra8_pull_none: Ra8PinPull = 0;
pub const ra8_pull_up: Ra8PinPull = 1;
pub const Ra8BoardMemmapBase = usize;
pub const ra8_board_mram_base: Ra8BoardMemmapBase = 0x0200_0000;
pub const ra8_board_sram_base: Ra8BoardMemmapBase = 0x2200_0000;
pub const ra8_board_noinit_base: Ra8BoardMemmapBase = 0x220F_FF00;
pub const ra8_board_sdram_base: Ra8BoardMemmapBase = 0x6800_0000;
pub const Ra8BoardMemmapSize = u32;
pub const ra8_board_noinit_size: Ra8BoardMemmapSize = 0x0000_0100;
pub const Ra8TargetModelBus = usize;
pub const ra8_pscu_psarb_addr: Ra8TargetModelBus = 0x4020_4004;
pub const Ra8AdcResolution = u8;
pub const ra8_adc_res_16bit: Ra8AdcResolution = 0;
pub const ra8_adc_res_14bit: Ra8AdcResolution = 1;
pub const ra8_adc_res_12bit: Ra8AdcResolution = 2;
pub const ra8_adc_res_10bit: Ra8AdcResolution = 3;
pub const Ra8AdcTrigger = u8;
pub const ra8_adc_trig_software: Ra8AdcTrigger = 0;
pub const ra8_adc_trig_external: Ra8AdcTrigger = 1;
pub const ra8_adc_trig_elc: Ra8AdcTrigger = 2;
pub const Ra8AdcCfg = extern struct {
    resolution: Ra8AdcResolution = 0,
    trigger: Ra8AdcTrigger = 0,
    right_aligned: bool = false,
    scan_mode: bool = false,
};
pub const Ra8AdcStatusMask = u16;
pub const ra8_adc_status_busy: Ra8AdcStatusMask = 0x8000;
pub const ra8_adc_status_ie: Ra8AdcStatusMask = 0x1000;
pub const Ra8AdcTriggerSrc = u8;
pub const ra8_adc_trig_src_software: Ra8AdcTriggerSrc = 0;
pub const ra8_adc_trig_src_elc: Ra8AdcTriggerSrc = 1;
pub const Ra8AdcPriority = u8;
pub const ra8_adc_priority_high: Ra8AdcPriority = 1;
pub const Ra8AdcOversample = u8;
pub const ra8_adc_oversample_off: Ra8AdcOversample = 0;
pub const ra8_adc_oversample_4x: Ra8AdcOversample = 1;
pub const ra8_adc_oversample_16x: Ra8AdcOversample = 2;
pub const Ra8AdcScanGroupCaps = u8;
pub const ra8_adc_scan_group_max_channels: Ra8AdcScanGroupCaps = 8;
pub const Ra8AdcScanGroupCfg = extern struct {
    num_channels: u8 = 0,
    channels: [ra8_adc_scan_group_max_channels]u8 = @splat(0),
    trigger: Ra8AdcTriggerSrc = 0,
    priority: Ra8AdcPriority = 0,
};
pub const Ra8AdcSelfdiagMode = u8;
pub const ra8_adc_selfdiag_mode_1: Ra8AdcSelfdiagMode = 1;
pub const ra8_adc_selfdiag_mode_2: Ra8AdcSelfdiagMode = 2;
pub const ra8_adc_selfdiag_mode_3: Ra8AdcSelfdiagMode = 3;
pub const Ra8AdcInternalChan = u8;
pub const ra8_adc_chan_temperature: Ra8AdcInternalChan = 0x64;
pub const ra8_adc_chan_int_ref_volt: Ra8AdcInternalChan = 0x65;
pub const Ra8TsnCalTemp = i16;
pub const ra8_tsn_cal_temp_high_125: Ra8TsnCalTemp = 125;
pub const ra8_tsn_cal_temp_low_n40: Ra8TsnCalTemp = -40;
pub const Ra8TsnConfig = extern struct {
    high_ref_degc: Ra8TsnCalTemp = 0,
    low_ref_degc: Ra8TsnCalTemp = 0,
    stab_us: u16 = 0,
};
