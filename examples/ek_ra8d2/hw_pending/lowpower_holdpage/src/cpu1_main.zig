// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! CPU1 (Cortex-M33 secondary core) image: hold the page in low power.

const k_lowpower_mailbox_addr: usize = 0x22100000;
const k_port6_pcntr1_addr: usize = 0x404000C0;
const k_port0_pcntr2_addr: usize = 0x40400004;

const k_led1_pdr_out: u32 = 0x00000001;
const k_led1_podr_on: u32 = 0x00010000;
const k_sw1_pidr_bit: u5 = 9;
const k_sw1_released: u32 = 1;
const k_sw1_pressed: u32 = 0;
const k_hold_spins: u32 = 3000000;

const LowpowerMailbox = extern struct {
    magic: u32,
    page_num: u32,
    active_core: u32,
    m33_heartbeat: u32,
    sw1_events: u32,
};

extern var g_ra8_ls_cpu1_stack_top: u32;
extern var g_ra8_ls_cpu1_data_start: u32;
extern var g_ra8_ls_cpu1_data_end: u32;
extern var g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern var g_ra8_ls_cpu1_bss_end: u32;

fn lowpowerMailbox() *volatile LowpowerMailbox {
    return @ptrFromInt(k_lowpower_mailbox_addr);
}

fn cpu1HoldPage() noreturn {
    const mb = lowpowerMailbox();
    const pcntr1: *volatile u32 = @ptrFromInt(k_port6_pcntr1_addr);
    const pcntr2: *const volatile u32 = @ptrFromInt(k_port0_pcntr2_addr);
    var led: u32 = 0;
    var sw1_prev: u32 = k_sw1_released;

    while (true) {
        var d: u32 = 0;
        while (d < k_hold_spins) : (d += 1) {
            asm volatile ("nop");
        }
        mb.m33_heartbeat = mb.m33_heartbeat +% 1;

        const pidr = pcntr2.*;
        const sw1_now = (pidr >> k_sw1_pidr_bit) & 1;
        if (sw1_prev == k_sw1_released and sw1_now == k_sw1_pressed) {
            mb.sw1_events = mb.sw1_events +% 1;
            mb.page_num = mb.page_num +% 1;
        }
        sw1_prev = sw1_now;

        led ^= 1;
        var value: u32 = k_led1_pdr_out;
        if (led != 0) value |= k_led1_podr_on;
        pcntr1.* = value;
    }
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    var dst: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_data_start);
    const dst_end: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_data_end);
    var src: [*]const volatile u32 = @ptrCast(&g_ra8_ls_cpu1_data_load);
    while (@intFromPtr(dst) < @intFromPtr(dst_end)) {
        dst[0] = src[0];
        dst += 1;
        src += 1;
    }

    var bss: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_bss_start);
    const bss_end: [*]volatile u32 = @ptrCast(&g_ra8_ls_cpu1_bss_end);
    while (@intFromPtr(bss) < @intFromPtr(bss_end)) {
        bss[0] = 0;
        bss += 1;
    }

    cpu1HoldPage();
}

fn cpu1FaultHandler() callconv(.c) noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

const Cpu1Vec = ?*const anyopaque;

pub export const g_cpu1_vector_table: [8]Cpu1Vec linksection(".cpu1_vectors") = .{
    &g_ra8_ls_cpu1_stack_top,
    &cpu1_reset_handler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
    &cpu1FaultHandler,
};
