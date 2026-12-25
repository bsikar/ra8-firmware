//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal Cortex-M33 vector table and freestanding Reset_Handler for FPB-RA4T1.

extern const _estack: u32;
extern const _sidata: u32;
extern const _sdata: u32;
extern const _edata: u32;
extern const _sbss: u32;
extern const _ebss: u32;
extern const g_pfnVectors: u32;

const scb_vtor: usize = 0xE000_ED08;
const scb_cpacr: usize = 0xE000_ED88;
const cpacr_fpu_full: u32 = 0x00F0_0000;

fn defaultHandler() callconv(.c) void {
    while (true) {
        asm volatile ("nop");
    }
}

/// Comptime startup binder matching `fw_board_rp2350`: emits `.isr_vector`,
/// `Reset_Handler`, `Default_Handler`, and weak `SysTick_Handler` calling
/// `entry_fn` directly without an `extern fn main()` linker seam.
pub fn BindStartup(comptime entry_fn: anytype) type {
    return struct {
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

            const ret_type = @typeInfo(@TypeOf(entry_fn)).@"fn".return_type;
            if (ret_type == noreturn) {
                entry_fn();
            } else if (ret_type == void) {
                entry_fn();
                while (true) {
                    asm volatile ("wfi");
                }
            } else {
                @compileError("startup entry_fn must return void or noreturn");
            }
        }

        pub fn exportVectors() void {
            const Emitter = struct {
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
            };
            _ = Emitter;
        }
    };
}
