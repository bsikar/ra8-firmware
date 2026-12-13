//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33 secondary core) image: blink LED1 forever.
//! [Ring 1 / app] {World: NS}

const k_blink_spins: u32 = 3000000;
const k_port6_base: usize = 0x404000C0;
const k_pin0_bit: u32 = 0;

extern var g_ra8_ls_cpu1_stack_top: u32;
extern var g_ra8_ls_cpu1_data_start: u32;
extern var g_ra8_ls_cpu1_data_end: u32;
extern var g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern var g_ra8_ls_cpu1_bss_end: u32;

inline fn setPort6Pin0Output(high: bool) void {
    const pcntr1: *volatile u32 = @ptrFromInt(k_port6_base);
    const dir_bit: u32 = @as(u32, 1) << k_pin0_bit;
    const out_bit: u32 = @as(u32, 1) << (16 + k_pin0_bit);
    var v = pcntr1.* | dir_bit;
    if (high) {
        v |= out_bit;
    } else {
        v &= ~out_bit;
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
        setPort6Pin0Output(high);
    }
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    const data: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_start));
    const load: [*]const volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_load));
    const data_words = (@intFromPtr(&g_ra8_ls_cpu1_data_end) - @intFromPtr(&g_ra8_ls_cpu1_data_start)) / 4;
    for (0..data_words) |i| {
        data[i] = load[i];
    }

    const bss: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_bss_start));
    const bss_words = (@intFromPtr(&g_ra8_ls_cpu1_bss_end) - @intFromPtr(&g_ra8_ls_cpu1_bss_start)) / 4;
    for (0..bss_words) |i| {
        bss[i] = 0;
    }

    cpu1Main();
}

fn cpu1FaultHandler() callconv(.c) noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

pub export const g_cpu1_vector_table: [8]?*const anyopaque linksection(".cpu1_vectors") = .{
    @ptrCast(&g_ra8_ls_cpu1_stack_top),
    @ptrCast(&cpu1_reset_handler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
};
