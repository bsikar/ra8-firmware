//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33) secondary-core LED blink via PCNTR1 (LED1 = P600).

const std = @import("std");

pub const panic = std.debug.no_panic;

const k_blink_spins: u32 = 3_000_000;
const k_port6_pcntr1_addr: usize = 0x4040_00C0;
const k_led1_pdr_mask: u32 = 1 << 0;
const k_led1_podr_mask: u32 = k_led1_pdr_mask << 16;

extern const g_ra8_ls_cpu1_stack_top: u8;
extern var g_ra8_ls_cpu1_data_start: u32;
extern const g_ra8_ls_cpu1_data_end: u32;
extern const g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern const g_ra8_ls_cpu1_bss_end: u32;

fn pcntrSetLed1(high: bool) void {
    const pcntr1: *volatile u32 = @ptrFromInt(k_port6_pcntr1_addr);
    var v = pcntr1.*;
    v |= k_led1_pdr_mask;
    if (high) {
        v |= k_led1_podr_mask;
    } else {
        v &= ~k_led1_podr_mask;
    }
    pcntr1.* = v;
}

fn cpu1Main() noreturn {
    var high = false;
    while (true) {
        var d: u32 = 0;
        while (d < k_blink_spins) : (d += 1) {
            asm volatile ("nop");
        }
        high = !high;
        pcntrSetLed1(high);
    }
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    var dst: [*]u32 = @ptrCast(&g_ra8_ls_cpu1_data_start);
    const dst_end: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_data_end);
    var src: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_data_load);
    while (@intFromPtr(dst) < @intFromPtr(dst_end)) {
        dst[0] = src[0];
        dst += 1;
        src += 1;
    }

    var bss: [*]u32 = @ptrCast(&g_ra8_ls_cpu1_bss_start);
    const bss_end: [*]const u32 = @ptrCast(&g_ra8_ls_cpu1_bss_end);
    while (@intFromPtr(bss) < @intFromPtr(bss_end)) {
        bss[0] = 0;
        bss += 1;
    }

    cpu1Main();
}

fn cpu1FaultHandler() callconv(.c) noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

export const g_cpu1_vector_table: [8]*const anyopaque linksection(".cpu1_vectors") = .{
    &g_ra8_ls_cpu1_stack_top,
    &cpu1_reset_handler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
};
