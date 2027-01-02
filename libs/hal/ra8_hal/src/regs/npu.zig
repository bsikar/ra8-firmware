//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `npu` peripheral register definitions and MMIO accessors.

pub const Ra8NpuAddr = usize;
pub const ra8_npu_base_addr: Ra8NpuAddr = 0x40140000;
pub const ra8_npu_ns_base_addr: Ra8NpuAddr = 0x50140000;

pub const Ra8NpuLayout = u32;
pub const ra8_npu_window_bytes: Ra8NpuLayout = 0x1000;
pub const ra8_npu_off_id: Ra8NpuLayout = 0x0000;
pub const ra8_npu_off_status: Ra8NpuLayout = 0x0004;
pub const ra8_npu_off_cmd: Ra8NpuLayout = 0x0008;
pub const ra8_npu_off_reset: Ra8NpuLayout = 0x000C;
pub const ra8_npu_off_qbase_lo: Ra8NpuLayout = 0x0010;
pub const ra8_npu_off_qbase_hi: Ra8NpuLayout = 0x0014;
pub const ra8_npu_off_qread: Ra8NpuLayout = 0x0018;
pub const ra8_npu_off_qconfig: Ra8NpuLayout = 0x001C;
pub const ra8_npu_off_qsize: Ra8NpuLayout = 0x0020;
pub const ra8_npu_off_prot: Ra8NpuLayout = 0x0024;
pub const ra8_npu_off_config: Ra8NpuLayout = 0x0028;
pub const ra8_npu_off_regioncfg: Ra8NpuLayout = 0x003C;
pub const ra8_npu_off_basep0_lo: Ra8NpuLayout = 0x0080;
pub const ra8_npu_off_pmcr: Ra8NpuLayout = 0x0180;
pub const ra8_npu_off_pmcntenset: Ra8NpuLayout = 0x0184;
pub const ra8_npu_off_pmcntenclr: Ra8NpuLayout = 0x0188;
pub const ra8_npu_off_pmccntr_lo: Ra8NpuLayout = 0x01D0;
pub const ra8_npu_off_pmccntr_hi: Ra8NpuLayout = 0x01D4;

pub const Ra8NpuRegionIdx = u8;
pub const ra8_npu_region_0: Ra8NpuRegionIdx = 0;
pub const ra8_npu_region_1: Ra8NpuRegionIdx = 1;
pub const ra8_npu_region_2: Ra8NpuRegionIdx = 2;
pub const ra8_npu_region_3: Ra8NpuRegionIdx = 3;
pub const ra8_npu_region_4: Ra8NpuRegionIdx = 4;
pub const ra8_npu_region_5: Ra8NpuRegionIdx = 5;
pub const ra8_npu_region_6: Ra8NpuRegionIdx = 6;
pub const ra8_npu_region_7: Ra8NpuRegionIdx = 7;
pub const ra8_npu_region_count: Ra8NpuRegionIdx = 8;

pub const Ra8NpuGeom = u32;
pub const ra8_npu_reg_hi_offset: Ra8NpuGeom = 0x0004;
pub const ra8_npu_basep_stride_bytes: Ra8NpuGeom = 0x0008;

pub const Ra8NpuCmdBit = u8;
pub const ra8_npu_cmd_run_bit: Ra8NpuCmdBit = 0;
pub const ra8_npu_cmd_clear_irq_bit: Ra8NpuCmdBit = 1;
pub const ra8_npu_cmd_clock_q_bit: Ra8NpuCmdBit = 2;
pub const ra8_npu_cmd_power_q_bit: Ra8NpuCmdBit = 3;

pub const Ra8NpuStatusBit = u8;
pub const ra8_npu_status_state_bit: Ra8NpuStatusBit = 0;
pub const ra8_npu_status_irq_raised_bit: Ra8NpuStatusBit = 1;
pub const ra8_npu_status_bus_error_bit: Ra8NpuStatusBit = 2;
pub const ra8_npu_status_reset_bit: Ra8NpuStatusBit = 3;
pub const ra8_npu_status_cmd_parse_bit: Ra8NpuStatusBit = 4;
pub const ra8_npu_status_cmd_end_bit: Ra8NpuStatusBit = 5;
pub const ra8_npu_status_pmu_irq_bit: Ra8NpuStatusBit = 6;
pub const ra8_npu_status_wd_fault_bit: Ra8NpuStatusBit = 7;
pub const ra8_npu_status_ecc_fault_bit: Ra8NpuStatusBit = 8;

pub const Ra8NpuResetBit = u8;
pub const ra8_npu_reset_pending_cpl_bit: Ra8NpuResetBit = 0;
pub const ra8_npu_reset_pending_csl_bit: Ra8NpuResetBit = 1;
pub const ra8_npu_reset_privileged_secure: u32 = (@as(u32, 1) << ra8_npu_reset_pending_cpl_bit);
pub const ra8_npu_pmcr_cnt_en: u32 = 1 << 0;
pub const ra8_npu_pmcr_ev_rst: u32 = 1 << 1;
pub const ra8_npu_pmcr_cyc_rst: u32 = 1 << 2;
pub const ra8_npu_pmcnten_ccnt: u32 = 1 << 31;

pub const Ra8NpuEvent = u16;
pub const ra8_npu_event_irq: Ra8NpuEvent = 0x067;

pub inline fn ra8_npu_reg(byte_off: u32) *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_npu_base_addr + byte_off)));
}
