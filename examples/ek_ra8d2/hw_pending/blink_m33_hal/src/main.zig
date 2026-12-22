//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) launcher for the HAL-based M33 blink.

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_ra8_ok: c_int = 0;

extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

inline fn ra8_cgc_init() c_int {
    const Abi = struct {
        extern fn ra8_cgc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cgc_init());
}
extern fn ra8_log_init() void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) void;
extern fn ra8_log_emit_info_val(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;
inline fn ra8_cpu1_release(entry: *const anyopaque, sp: *const anyopaque) c_int {
    const Abi = struct {
        extern fn ra8_cpu1_release(entry: *const anyopaque, sp: *const anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_cpu1_release(entry, sp));
}

fn parkForever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

fn idleForever() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const clk_err = ra8_cgc_init();
    ra8_log_init();
    ra8_log_emit_info("M85", "==== RA8D2 dual-core blink (HAL PCNTR primitive) ====");
    ra8_log_emit_info("M85", "Cortex-M85 primary core online");
    if (clk_err != k_ra8_ok) {
        ra8_log_emit_info("M85", "clock init failed -- continuing at reset clocks");
    }
    ra8_log_emit_info("M85", "releasing Cortex-M33 secondary core ...");
    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", @bitCast(err));
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        parkForever();
    }
    ra8_log_emit_info("M85", "M33 released -- it now blinks LED1 via ra8_pcntr_set_output()");
    ra8_log_emit_info("M85", "M85 entering WFI idle -- low-power co-processor model");
    idleForever();
}
