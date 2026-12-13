//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal Cortex-M85 vector table and freestanding Reset_Handler for FPB-RA8E1.

extern const _estack: u32;
extern const _sidata: u32;
extern const _sdata: u32;
extern const _edata: u32;
extern const _sbss: u32;
extern const _ebss: u32;
extern const g_pfnVectors: u32;
extern fn main() callconv(.c) void;

const scb_vtor: usize = 0xE000_ED08;
const scb_cpacr: usize = 0xE000_ED88;
const cpacr_fpu_full: u32 = 0x00F0_0000;

fn resetHandler() callconv(.c) noreturn {
    @as(*volatile u32, @ptrFromInt(scb_vtor)).* = @truncate(@intFromPtr(&g_pfnVectors));
    const cpacr: *volatile u32 = @ptrFromInt(scb_cpacr);
    cpacr.* |= cpacr_fpu_full;
    asm volatile ("dsb\nisb" ::: .{ .memory = true });

    var src = @intFromPtr(&_sidata);
    var dst = @intFromPtr(&_sdata);
    const edata = @intFromPtr(&_edata);
    while (dst < edata) : ({
        dst += 4;
        src += 4;
    }) {
        @as(*volatile u32, @ptrFromInt(dst)).* = @as(*const volatile u32, @ptrFromInt(src)).*;
    }

    var bss = @intFromPtr(&_sbss);
    const ebss = @intFromPtr(&_ebss);
    while (bss < ebss) : (bss += 4) {
        @as(*volatile u32, @ptrFromInt(bss)).* = 0;
    }

    main();
    while (true) {
        asm volatile ("wfi");
    }
}

fn defaultHandler() callconv(.c) void {
    while (true) {
        asm volatile ("nop");
    }
}

comptime {
    _ = &_estack;
    @export(&resetHandler, .{ .name = "Reset_Handler" });
    @export(&defaultHandler, .{ .name = "Default_Handler" });
    @export(&defaultHandler, .{ .name = "SysTick_Handler", .linkage = .weak });

    asm (
        \\.section .isr_vector,"a",%progbits
        \\.align 2
        \\.global g_pfnVectors
        \\.type g_pfnVectors, %object
        \\.size g_pfnVectors, 64
        \\g_pfnVectors:
        \\  .word _estack
        \\  .word Reset_Handler
        \\  .word Default_Handler
        \\  .word Default_Handler
        \\  .word Default_Handler
        \\  .word Default_Handler
        \\  .word Default_Handler
        \\  .word Default_Handler
        \\  .word 0
        \\  .word 0
        \\  .word 0
        \\  .word Default_Handler
        \\  .word Default_Handler
        \\  .word 0
        \\  .word Default_Handler
        \\  .word SysTick_Handler
        \\.previous
    );
}
