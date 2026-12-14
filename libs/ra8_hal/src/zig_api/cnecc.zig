//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` CANFD MRAM ECC (CNECC).

const cnecc_mod = @import("../internal/cnecc.zig");

pub const InstanceCfg = cnecc_mod.InstanceCfg;
pub const Config = cnecc_mod.Config;
pub const Status = cnecc_mod.Status;
pub const Counters = cnecc_mod.Counters;
pub const Inject = cnecc_mod.Inject;
pub const ErrorFn = cnecc_mod.ErrorFn;

pub extern fn ra8_cnecc_init(cfg: ?*const Config) callconv(.c) u16;
pub extern fn ra8_cnecc_deinit() callconv(.c) u16;
pub extern fn ra8_cnecc_enable_instance(instance: u8) callconv(.c) u16;
pub extern fn ra8_cnecc_disable_instance(instance: u8) callconv(.c) u16;
pub extern fn ra8_cnecc_enter_standby() callconv(.c) u16;
pub extern fn ra8_cnecc_exit_standby() callconv(.c) u16;
pub extern fn ra8_cnecc_set_irq_enables(instance: u8, irq_1bit: bool, irq_2bit: bool) callconv(.c) u16;
pub extern fn ra8_cnecc_set_correction_permission(instance: u8, correct_1bit: bool) callconv(.c) u16;
pub extern fn ra8_cnecc_get_status(instance: u8, out: ?*Status) callconv(.c) u16;
pub extern fn ra8_cnecc_get_counters(instance: u8, out: ?*Counters) callconv(.c) u16;
pub extern fn ra8_cnecc_reset_counters(instance: u8) callconv(.c) u16;
pub extern fn ra8_cnecc_set_counter_mirror(instance: u8, mirror: ?*Counters) callconv(.c) u16;
pub extern fn ra8_cnecc_clear_status(instance: u8) callconv(.c) u16;
pub extern fn ra8_cnecc_inject_fault(instance: u8, req: ?*const Inject) callconv(.c) u16;
pub extern fn ra8_cnecc_test_mode_disable(instance: u8) callconv(.c) u16;
pub extern fn ra8_cnecc_test_mode_active(instance: u8, out: ?*bool) callconv(.c) u16;
pub extern fn ra8_cnecc_attach_handler(f: ?ErrorFn, ctx: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_cnecc_attach_isr(priority: u8) callconv(.c) u16;
pub extern fn ra8_cnecc_detach_isr() callconv(.c) u16;
pub extern fn ra8_cnecc_isr_handler(ctx: ?*anyopaque) callconv(.c) void;
pub extern fn ra8_cnecc_dispatch(instance: u8, is_2bit: bool, err_addr: u16) callconv(.c) void;
pub extern fn ra8_cnecc_dispatch_overflow(instance: u8) callconv(.c) void;
pub extern fn ra8_cnecc_open() callconv(.c) u16;
pub extern fn ra8_cnecc_compute(addr: u32, len: u32, out_ecc: ?*u32) callconv(.c) u16;
pub extern fn ra8_cnecc_verify(addr: u32, len: u32, expected_ecc: u32) callconv(.c) u16;
