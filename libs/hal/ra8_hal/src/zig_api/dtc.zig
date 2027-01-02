//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Data Transfer Controller (DTC0 & CPU1 DTC1).

const dtc_mod = @import("../internal/dtc.zig");

pub const unit_count: u8 = dtc_mod.unit_count;
pub const dtc0_base_addr: usize = dtc_mod.dtc0_base_addr;
pub const dtc1_base_addr: usize = dtc_mod.dtc1_base_addr;
pub const mstp_dmac0_dtc0: u16 = dtc_mod.mstp_dmac0_dtc0;
pub const mstp_dmac1_dtc1: u16 = dtc_mod.mstp_dmac1_dtc1;
pub const baseAddrFor = dtc_mod.baseAddrFor;
pub const mstpIdFor = dtc_mod.mstpIdFor;

pub const unit_byte: u8 = dtc_mod.unit_byte;
pub const unit_half: u8 = dtc_mod.unit_half;
pub const unit_word: u8 = dtc_mod.unit_word;

pub const addr_fixed: u8 = dtc_mod.addr_fixed;
pub const addr_inc: u8 = dtc_mod.addr_inc;

pub const mode_normal: u8 = dtc_mod.mode_normal;
pub const mode_block: u8 = dtc_mod.mode_block;

pub const block_units_max: u16 = dtc_mod.block_units_max;
pub const vector_entries: u16 = dtc_mod.vector_entries;

pub const Ti = extern struct {
    MR: u32 = 0,
    SAR: u32 = 0,
    DAR: u32 = 0,
    CRB: u16 = 0,
    CRA: u16 = 0,
};
pub const TiSlot = extern struct { ti: Ti align(dtc_mod.ti_align) };
pub const VectorTable = extern struct { entry: [vector_entries]u32 align(dtc_mod.table_align) };
pub const Cfg = dtc_mod.Cfg;
pub const EventFn = dtc_mod.EventFn;

// ---- CPU0 DTC0 -------------------------------------------------------------

pub const ra8_dtc_init = @import("../dtc.zig").ra8_dtc_init;
pub const ra8_dtc_deinit = @import("../dtc.zig").ra8_dtc_deinit;
pub const ra8_dtc_enable = @import("../dtc.zig").ra8_dtc_enable;
pub const ra8_dtc_disable = @import("../dtc.zig").ra8_dtc_disable;
pub const ra8_dtc_reconfigure = @import("../dtc.zig").ra8_dtc_reconfigure;
pub const ra8_dtc_get_status = @import("../dtc.zig").ra8_dtc_get_status;
pub const ra8_dtc_clear_status = @import("../dtc.zig").ra8_dtc_clear_status;
pub const ra8_dtc_attach_handler = @import("../dtc.zig").ra8_dtc_attach_handler;
pub const ra8_dtc_dispatch = @import("../dtc.zig").ra8_dtc_dispatch;
pub const ra8_dtc_describe = @import("../dtc.zig").ra8_dtc_describe;
pub const ra8_dtc_bind_activation = @import("../dtc.zig").ra8_dtc_bind_activation;
pub const ra8_dtc_enter_stop = @import("../dtc.zig").ra8_dtc_enter_stop;
pub const ra8_dtc_exit_stop = @import("../dtc.zig").ra8_dtc_exit_stop;

// ---- CPU1 DTC1 -------------------------------------------------------------

pub const ra8_dtc1_init = @import("../dtc.zig").ra8_dtc1_init;
pub const ra8_dtc1_deinit = @import("../dtc.zig").ra8_dtc1_deinit;
pub const ra8_dtc1_enable = @import("../dtc.zig").ra8_dtc1_enable;
pub const ra8_dtc1_disable = @import("../dtc.zig").ra8_dtc1_disable;
pub const ra8_dtc1_reconfigure = @import("../dtc.zig").ra8_dtc1_reconfigure;
pub const ra8_dtc1_get_status = @import("../dtc.zig").ra8_dtc1_get_status;
pub const ra8_dtc1_clear_status = @import("../dtc.zig").ra8_dtc1_clear_status;
pub const ra8_dtc1_attach_handler = @import("../dtc.zig").ra8_dtc1_attach_handler;
pub const ra8_dtc1_dispatch = @import("../dtc.zig").ra8_dtc1_dispatch;
pub const ra8_dtc1_bind_activation = @import("../dtc.zig").ra8_dtc1_bind_activation;
pub const ra8_dtc1_enter_stop = @import("../dtc.zig").ra8_dtc1_enter_stop;
pub const ra8_dtc1_exit_stop = @import("../dtc.zig").ra8_dtc1_exit_stop;

// ---- Unit-indexed DTC0/DTC1 ------------------------------------------------

pub const ra8_dtc_unit_init = @import("../dtc.zig").ra8_dtc_unit_init;
pub const ra8_dtc_unit_deinit = @import("../dtc.zig").ra8_dtc_unit_deinit;
pub const ra8_dtc_unit_enable = @import("../dtc.zig").ra8_dtc_unit_enable;
pub const ra8_dtc_unit_disable = @import("../dtc.zig").ra8_dtc_unit_disable;
pub const ra8_dtc_unit_reconfigure = @import("../dtc.zig").ra8_dtc_unit_reconfigure;
pub const ra8_dtc_unit_get_status = @import("../dtc.zig").ra8_dtc_unit_get_status;
pub const ra8_dtc_unit_clear_status = @import("../dtc.zig").ra8_dtc_unit_clear_status;
pub const ra8_dtc_unit_attach_handler = @import("../dtc.zig").ra8_dtc_unit_attach_handler;
pub const ra8_dtc_unit_dispatch = @import("../dtc.zig").ra8_dtc_unit_dispatch;
pub const ra8_dtc_unit_bind_activation = @import("../dtc.zig").ra8_dtc_unit_bind_activation;
pub const ra8_dtc_unit_enter_stop = @import("../dtc.zig").ra8_dtc_unit_enter_stop;
pub const ra8_dtc_unit_exit_stop = @import("../dtc.zig").ra8_dtc_unit_exit_stop;
