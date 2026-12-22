//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `dlm` peripheral register definitions and MMIO accessors.

pub const ra8_dlm_reg_addr_t = usize;
pub const k_ra8_pscu_base_addr: ra8_dlm_reg_addr_t = 0x40204000;
pub const k_ra8_pscu_ns_base_addr: ra8_dlm_reg_addr_t = 0x50204000;
pub const k_ra8_dlmmon_addr: ra8_dlm_reg_addr_t = 0x40204038;
pub const k_ra8_dlmmon_ns_addr: ra8_dlm_reg_addr_t = 0x50204038;
pub const k_ra8_cpu_dbg_base_addr: ra8_dlm_reg_addr_t = 0x4001B000;
pub const k_ra8_cpu_dbg_ns_base_addr: ra8_dlm_reg_addr_t = 0x5001B000;
pub const k_ra8_cpu_dbg_dbgstr_addr: ra8_dlm_reg_addr_t = 0x4001B000;
pub const k_ra8_cpu_dbg_dbgstopcr_addr: ra8_dlm_reg_addr_t = 0x4001B010;
pub const k_ra8_cpu_dbg_dbgauth0_addr: ra8_dlm_reg_addr_t = 0x4001B020;
pub const k_ra8_cpu_dbg_alctrl_addr: ra8_dlm_reg_addr_t = 0x4001B100;

pub const ra8_dlmmon_bits_t = u32;
pub const k_ra8_dlmmon_state_mask: ra8_dlmmon_bits_t = 0x0000000F;
pub const k_ra8_dlmmon_state_oem_default: ra8_dlmmon_bits_t = 0x00000004;
pub const k_ra8_dlmmon_state_rma_req: ra8_dlmmon_bits_t = 0x00000007;
pub const k_ra8_dlmmon_state_rma_ack: ra8_dlmmon_bits_t = 0x00000008;
pub const k_ra8_dlmmon_state_rma_ret: ra8_dlmmon_bits_t = 0x00000009;

pub const ra8_dbgauth0_bits_t = u32;
pub const k_ra8_dbgauth0_dbgen0: ra8_dbgauth0_bits_t = (@as(u32, 1) << 0);
pub const k_ra8_dbgauth0_dbgen1: ra8_dbgauth0_bits_t = (@as(u32, 1) << 1);
pub const k_ra8_dbgauth0_niden0: ra8_dbgauth0_bits_t = (@as(u32, 1) << 4);
pub const k_ra8_dbgauth0_niden1: ra8_dbgauth0_bits_t = (@as(u32, 1) << 5);
pub const k_ra8_dbgauth0_deviceen: ra8_dbgauth0_bits_t = (@as(u32, 1) << 16);
pub const k_ra8_dbgauth0_swdbg: ra8_dbgauth0_bits_t = (@as(u32, 1) << 31);
pub const k_ra8_dbgauth0_all_enables: ra8_dbgauth0_bits_t = (k_ra8_dbgauth0_dbgen0 | k_ra8_dbgauth0_dbgen1 | k_ra8_dbgauth0_niden0 | k_ra8_dbgauth0_niden1 | k_ra8_dbgauth0_deviceen);

pub const ra8_dbgstr_bits_t = u32;
pub const k_ra8_dbgstr_cdbgpwrupreq: ra8_dbgstr_bits_t = (@as(u32, 1) << 28);
pub const k_ra8_dbgstr_cdbgpwrupack: ra8_dbgstr_bits_t = (@as(u32, 1) << 29);

pub const ra8_alctrl_bits_t = u32;
pub const k_ra8_alctrl_al_mask: ra8_alctrl_bits_t = 0x000000FF;
pub const k_ra8_alctrl_failcnt_mask: ra8_alctrl_bits_t = 0xC0000000;
pub const k_ra8_alctrl_failcnt_shift: ra8_alctrl_bits_t = 30;
pub const k_ra8_alctrl_al0: ra8_alctrl_bits_t = 0x00000000;
pub const k_ra8_alctrl_al1: ra8_alctrl_bits_t = 0x00000005;
pub const k_ra8_alctrl_al2: ra8_alctrl_bits_t = 0x000000A5;
