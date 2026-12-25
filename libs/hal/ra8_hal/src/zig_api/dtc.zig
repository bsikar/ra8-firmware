//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Data Transfer Controller (DTC).

const dtc_mod = @import("../internal/dtc.zig");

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

pub extern fn ra8_dtc_init(vector_base: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_dtc_deinit() callconv(.c) u16;
pub extern fn ra8_dtc_enable() callconv(.c) u16;
pub extern fn ra8_dtc_disable() callconv(.c) u16;
pub extern fn ra8_dtc_reconfigure(vector_base: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_dtc_get_status(out_mask: ?*u16) callconv(.c) u16;
pub extern fn ra8_dtc_clear_status(mask: u16) callconv(.c) u16;
pub extern fn ra8_dtc_attach_handler(f: ?EventFn, ctx: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_dtc_dispatch() callconv(.c) void;
pub extern fn ra8_dtc_describe(cfg: ?*const Cfg, out_ti: ?*TiSlot) callconv(.c) u16;
pub extern fn ra8_dtc_bind_activation(icu_slot: u16, cfg: ?*const Cfg, ti: ?*TiSlot) callconv(.c) u16;
pub extern fn ra8_dtc_enter_stop() callconv(.c) u16;
pub extern fn ra8_dtc_exit_stop() callconv(.c) u16;
