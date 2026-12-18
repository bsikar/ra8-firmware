//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `npu` peripheral register definitions and MMIO accessors.

pub const ra8_npu_addr_t = usize;
pub const k_ra8_npu_base_addr: ra8_npu_addr_t = 0x40140000;

pub const ra8_npu_layout_t = u32;
pub const k_ra8_npu_window_bytes: ra8_npu_layout_t = 0x1000;
pub const k_ra8_npu_off_id: ra8_npu_layout_t = 0x0000;
pub const k_ra8_npu_off_status: ra8_npu_layout_t = 0x0004;
pub const k_ra8_npu_off_cmd: ra8_npu_layout_t = 0x0008;
pub const k_ra8_npu_off_reset: ra8_npu_layout_t = 0x000C;
pub const k_ra8_npu_off_qbase_lo: ra8_npu_layout_t = 0x0010;
pub const k_ra8_npu_off_qbase_hi: ra8_npu_layout_t = 0x0014;
pub const k_ra8_npu_off_qread: ra8_npu_layout_t = 0x0018;
pub const k_ra8_npu_off_qconfig: ra8_npu_layout_t = 0x001C;
pub const k_ra8_npu_off_qsize: ra8_npu_layout_t = 0x0020;
pub const k_ra8_npu_off_prot: ra8_npu_layout_t = 0x0024;
pub const k_ra8_npu_off_config: ra8_npu_layout_t = 0x0028;
pub const k_ra8_npu_off_regioncfg: ra8_npu_layout_t = 0x003C;
pub const k_ra8_npu_off_basep0_lo: ra8_npu_layout_t = 0x0080;

pub const ra8_npu_region_idx_t = u8;
pub const k_ra8_npu_region_0: ra8_npu_region_idx_t = 0;
pub const k_ra8_npu_region_1: ra8_npu_region_idx_t = 1;
pub const k_ra8_npu_region_2: ra8_npu_region_idx_t = 2;
pub const k_ra8_npu_region_3: ra8_npu_region_idx_t = 3;
pub const k_ra8_npu_region_4: ra8_npu_region_idx_t = 4;
pub const k_ra8_npu_region_5: ra8_npu_region_idx_t = 5;
pub const k_ra8_npu_region_6: ra8_npu_region_idx_t = 6;
pub const k_ra8_npu_region_7: ra8_npu_region_idx_t = 7;
pub const k_ra8_npu_region_count: ra8_npu_region_idx_t = 8;

pub const ra8_npu_geom_t = u32;
pub const k_ra8_npu_reg_hi_offset: ra8_npu_geom_t = 0x0004;
pub const k_ra8_npu_basep_stride_bytes: ra8_npu_geom_t = 0x0008;

pub const ra8_npu_cmd_bit_t = u8;
pub const k_ra8_npu_cmd_run_bit: ra8_npu_cmd_bit_t = 0;
pub const k_ra8_npu_cmd_clear_irq_bit: ra8_npu_cmd_bit_t = 1;
pub const k_ra8_npu_cmd_clock_q_bit: ra8_npu_cmd_bit_t = 2;
pub const k_ra8_npu_cmd_power_q_bit: ra8_npu_cmd_bit_t = 3;

pub const ra8_npu_status_bit_t = u8;
pub const k_ra8_npu_status_state_bit: ra8_npu_status_bit_t = 0;
pub const k_ra8_npu_status_irq_raised_bit: ra8_npu_status_bit_t = 1;
pub const k_ra8_npu_status_bus_error_bit: ra8_npu_status_bit_t = 2;
pub const k_ra8_npu_status_reset_bit: ra8_npu_status_bit_t = 3;
pub const k_ra8_npu_status_cmd_parse_bit: ra8_npu_status_bit_t = 4;
pub const k_ra8_npu_status_cmd_end_bit: ra8_npu_status_bit_t = 5;
pub const k_ra8_npu_status_pmu_irq_bit: ra8_npu_status_bit_t = 6;
pub const k_ra8_npu_status_wd_fault_bit: ra8_npu_status_bit_t = 7;
pub const k_ra8_npu_status_ecc_fault_bit: ra8_npu_status_bit_t = 8;

pub const ra8_npu_reset_bit_t = u8;
pub const k_ra8_npu_reset_pending_cpl_bit: ra8_npu_reset_bit_t = 0;
pub const k_ra8_npu_reset_pending_csl_bit: ra8_npu_reset_bit_t = 1;

pub const ra8_npu_event_t = u16;
pub const k_ra8_npu_event_irq: ra8_npu_event_t = 0x067;

pub inline fn ra8_npu_reg(byte_off: u32) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_npu_base_addr + byte_off)));
}
