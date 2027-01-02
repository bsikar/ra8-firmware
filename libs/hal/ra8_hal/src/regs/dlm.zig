//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `dlm` peripheral register definitions and MMIO accessors.

pub const Ra8DlmRegAddr = usize;
pub const ra8_pscu_base_addr: Ra8DlmRegAddr = 0x40204000;
pub const ra8_pscu_ns_base_addr: Ra8DlmRegAddr = 0x50204000;
pub const ra8_dlmmon_addr: Ra8DlmRegAddr = 0x40204038;
pub const ra8_dlmmon_ns_addr: Ra8DlmRegAddr = 0x50204038;
pub const ra8_cpu_dbg_base_addr: Ra8DlmRegAddr = 0x4001B000;
pub const ra8_cpu_dbg_ns_base_addr: Ra8DlmRegAddr = 0x5001B000;
pub const ra8_cpu_dbg_dbgstr_addr: Ra8DlmRegAddr = 0x4001B000;
pub const ra8_cpu_dbg_dbgstr_ns_addr: Ra8DlmRegAddr = 0x5001B000;
pub const ra8_cpu_dbg_dbgstopcr_addr: Ra8DlmRegAddr = 0x4001B010;
pub const ra8_cpu_dbg_dbgstopcr_ns_addr: Ra8DlmRegAddr = 0x5001B010;
pub const ra8_cpu_dbg_dbgauth0_addr: Ra8DlmRegAddr = 0x4001B020;
pub const ra8_cpu_dbg_dbgauth0_ns_addr: Ra8DlmRegAddr = 0x5001B020;
pub const ra8_cpu_dbg_alctrl_addr: Ra8DlmRegAddr = 0x4001B100;
pub const ra8_cpu_dbg_alctrl_ns_addr: Ra8DlmRegAddr = 0x5001B100;

pub const Ra8DlmmonBits = u32;
pub const ra8_dlmmon_state_mask: Ra8DlmmonBits = 0x0000000F;
pub const ra8_dlmmon_state_oem_default: Ra8DlmmonBits = 0x00000004;
pub const ra8_dlmmon_state_rma_req: Ra8DlmmonBits = 0x00000007;
pub const ra8_dlmmon_state_rma_ack: Ra8DlmmonBits = 0x00000008;
pub const ra8_dlmmon_state_rma_ret: Ra8DlmmonBits = 0x00000009;

pub const Ra8Dbgauth0Bits = u32;
pub const ra8_dbgauth0_dbgen0: Ra8Dbgauth0Bits = (@as(u32, 1) << 0);
pub const ra8_dbgauth0_dbgen1: Ra8Dbgauth0Bits = (@as(u32, 1) << 1);
pub const ra8_dbgauth0_niden0: Ra8Dbgauth0Bits = (@as(u32, 1) << 4);
pub const ra8_dbgauth0_niden1: Ra8Dbgauth0Bits = (@as(u32, 1) << 5);
pub const ra8_dbgauth0_deviceen: Ra8Dbgauth0Bits = (@as(u32, 1) << 16);
pub const ra8_dbgauth0_swdbg: Ra8Dbgauth0Bits = (@as(u32, 1) << 31);
pub const ra8_dbgauth0_all_enables: Ra8Dbgauth0Bits = (ra8_dbgauth0_dbgen0 | ra8_dbgauth0_dbgen1 | ra8_dbgauth0_niden0 | ra8_dbgauth0_niden1 | ra8_dbgauth0_deviceen);

pub const Ra8DbgstrBits = u32;
pub const ra8_dbgstr_cdbgpwrupreq: Ra8DbgstrBits = (@as(u32, 1) << 28);
pub const ra8_dbgstr_cdbgpwrupack: Ra8DbgstrBits = (@as(u32, 1) << 29);

pub const Ra8AlctrlBits = u32;
pub const ra8_alctrl_al_mask: Ra8AlctrlBits = 0x000000FF;
pub const ra8_alctrl_failcnt_mask: Ra8AlctrlBits = 0xC0000000;
pub const ra8_alctrl_failcnt_shift: Ra8AlctrlBits = 30;
pub const ra8_alctrl_al0: Ra8AlctrlBits = 0x00000000;
pub const ra8_alctrl_al1: Ra8AlctrlBits = 0x00000005;
pub const ra8_alctrl_al2: Ra8AlctrlBits = 0x000000A5;
