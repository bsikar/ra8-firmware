//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 / RA8D2 core bring-up for the `ns_usb_handoff` boot profile
//! (called from `Reset_Handler` after `.data` copy and `.bss` zero).
//! [Ring 1 / Boot] {World: S}
//!
//! Unlike the default `libs/ra8_soc/boot/system_init.zig`, this profile keeps
//! caches and MPU disabled out of reset, unconditionally locks the Secure
//! clock tree (`ra8_cgc_init()`) before `ra8_trustzone_init()` BLXNS-es into
//! the Non-Secure image, and parks at `haltSecureClockFault` if clock bring-up
//! fails.

const boot_options = @import("boot_options");

const ErrCode = u16;

// Core / SCB / NVIC register addresses (ARMv8-M SCS).
const scb_vtor: usize = 0xE000_ED08;
const nvic_aircr: usize = 0xE000_ED0C;
const scb_cpacr: usize = 0xE000_ED88;
const fpu_fpccr: usize = 0xE000_EF34;

extern const g_ra8_vector_table_start: u32;
extern fn ra8_cgc_init() callconv(.c) ErrCode;
extern fn ra8_trustzone_init() callconv(.c) void;

inline fn read32(addr: usize) u32 {
    return @as(*const volatile u32, @ptrFromInt(addr)).*;
}

inline fn write32(addr: usize, value: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = value;
}

inline fn dsb() void {
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
}

inline fn isb() void {
    asm volatile ("isb 0xF" ::: .{ .memory = true });
}

inline fn disableIrq() void {
    asm volatile ("cpsid i" ::: .{ .memory = true });
}

fn setVtor() void {
    write32(scb_vtor, @truncate(@intFromPtr(&g_ra8_vector_table_start)));
}

fn enableFpu() void {
    const cpacr_cp10_cp11_full: u32 = 0x00F0_0000;
    write32(scb_cpacr, read32(scb_cpacr) | cpacr_cp10_cp11_full);
    dsb();
    isb();
}

fn enableFpuLazyStack() void {
    const fpccr_lspen: u32 = 1 << 30;
    const fpccr_aspen: u32 = 1 << 31;
    write32(fpu_fpccr, read32(fpu_fpccr) | fpccr_lspen | fpccr_aspen);
}

fn setPriorityGrouping() void {
    const aircr_vectkey: u32 = 0x05FA_0000;
    const aircr_prigroup_4: u32 = 0x0000_0300;
    write32(nvic_aircr, aircr_vectkey | aircr_prigroup_4);
}

fn haltSecureClockFault() callconv(.c) noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

/// Core bring-up entry called from `Reset_Handler`.
fn systemInit() callconv(.c) void {
    disableIrq();
    setVtor();
    enableFpu();
    enableFpuLazyStack();
    setPriorityGrouping();

    if (ra8_cgc_init() != 0) {
        haltSecureClockFault();
    }

    if (boot_options.trust_zone) {
        ra8_trustzone_init();
    } else {
        _ = &ra8_trustzone_init;
    }
}

comptime {
    @export(&systemInit, .{ .name = "SystemInit" });
}
