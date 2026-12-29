//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 vector table and default interrupt handlers for RA8 SoCs.
//! [Ring 1 / Boot] {World: S}
//!
//! Emits the interrupt vector table that the RA8 Cortex-M85 primary core reads
//! at reset from the address in its VTOR register (shared by RA8D2 and RA8P1).
//! Slot 0 is the initial main stack pointer, slot 1 is `Reset_Handler`, and
//! slots 2..15 are the standard ARM core exceptions. Slots 16..127 are
//! peripheral IRQs routed through the ICU's IELSR table (`ra8_isr_dispatch`).
//!
//! Core exceptions `NMI_Handler`, `SecureFault_Handler`, `SVC_Handler`,
//! `DebugMon_Handler`, and `PendSV_Handler` are weak aliases to
//! `Default_Handler`, while `HardFault_Handler`, `MemManage_Handler`,
//! `BusFault_Handler`, and `UsageFault_Handler` are weak naked trampolines to
//! `ra8_exception_report()`. Peripheral IRQ stubs `IRQ0_Handler`..`IRQ111_Handler`
//! are weak functions forwarding to `ra8_isr_dispatch(slot)`.
//!
//! The `.vectors` table itself is emitted via assembly `.word` directives so
//! relocations reference the global/weak handler symbols (`R_ARM_ABS32`),
//! allowing strong overrides (such as `nmi_exception.zig`,
//! `secure_exception.zig`, or app/RTOS handlers) to replace the weak slots
//! at link time. `exportWeakHandlers()` emits `Default_Handler` and all weak
//! exception/IRQ defaults in a separate object file so strong `@export`
//! handlers inside `app_mod` (e.g. `fw_rtos` `Port.exportHandlers()`) never
//! collide with weak aliases in the same compilation unit.

/// Number of peripheral IRQ slots exposed by the RA8 ICU (HUM Ch 13 + 14).
const irq_count: usize = 112;

/// Exception numbers matching the Cortex-M vector table slots.
pub const VectorExc = enum(u32) {
    hardfault = 3,
    memmanage = 4,
    busfault = 5,
    usagefault = 6,
};

// Required linker-provided section boundaries (`g_ra8_ls_*`).
extern const g_ra8_ls_stack_top: u32;
extern const g_ra8_ls_sdata: u32;
extern const g_ra8_ls_edata: u32;
extern const g_ra8_ls_sidata: u32;
extern const g_ra8_ls_sbss: u32;
extern const g_ra8_ls_ebss: u32;

// Boot / runtime / exception / ISR hooks.
/// Restore SYSC LPM registers to cold-reset values before any WFI (see `ra8_lpm_safe_boot.h`).
inline fn lpmSafeBoot() void {
    const prcr: *volatile u16 = @ptrFromInt(0x4001_E3FA);
    const sbycr: *volatile u8 = @ptrFromInt(0x4001_E00C);
    const lpscr: *volatile u8 = @ptrFromInt(0x4001_EA90);
    const dpsbycr: *volatile u8 = @ptrFromInt(0x4001_EA00);
    prcr.* = 0xA502;
    lpscr.* = 0x00;
    sbycr.* = 0x40;
    dpsbycr.* = 0x14;
    prcr.* = 0xA500;
}
extern fn ra8_exception_report(frame: ?*const anyopaque, exc: u32) callconv(.c) noreturn;
extern fn ra8_isr_dispatch(slot: u16) callconv(.c) void;
extern fn SysTick_Handler() callconv(.c) void;
extern fn ra8_systick_default() callconv(.c) void;

inline fn weakAddr(comptime name: []const u8) usize {
    return @intFromPtr(@extern(?*const anyopaque, .{ .name = name, .linkage = .weak }));
}

fn copyWords32(src_start: usize, dst_start: usize, dst_end: usize) void {
    var s = src_start;
    var d = dst_start;
    while (d < dst_end) : ({
        d += 4;
        s += 4;
    }) {
        @as(*volatile u32, @ptrFromInt(d)).* = @as(*const volatile u32, @ptrFromInt(s)).*;
    }
}

fn zeroWords32(dst_start: usize, dst_end: usize) void {
    var d = dst_start;
    while (d < dst_end) : (d += 4) {
        @as(*volatile u32, @ptrFromInt(d)).* = 0;
    }
}

fn copyDtcm64(src_start: usize, dst_start: usize, dst_end: usize) void {
    var s = src_start;
    var d = dst_start;
    while (d < dst_end) : ({
        d += 8;
        s += 8;
    }) {
        const lo: u64 = @as(*const volatile u32, @ptrFromInt(s)).*;
        const hi: u64 = @as(*const volatile u32, @ptrFromInt(s + 4)).*;
        @as(*volatile u64, @ptrFromInt(d)).* = lo | (hi << 32);
    }
}

fn zeroDtcm64(dst_start: usize, dst_end: usize) void {
    var d = dst_start;
    while (d < dst_end) : (d += 8) {
        @as(*volatile u64, @ptrFromInt(d)).* = 0;
    }
}

/// Catch-all trap for unclaimed exceptions.
fn defaultHandler() callconv(.c) void {
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn faultBody(comptime exc: VectorExc) []const u8 {
    return switch (exc) {
        .hardfault =>
        \\tst lr, #4
        \\ite eq
        \\mrseq r0, msp
        \\mrsne r0, psp
        \\movs r1, #3
        \\b ra8_exception_report
        ,
        .memmanage =>
        \\tst lr, #4
        \\ite eq
        \\mrseq r0, msp
        \\mrsne r0, psp
        \\movs r1, #4
        \\b ra8_exception_report
        ,
        .busfault =>
        \\tst lr, #4
        \\ite eq
        \\mrseq r0, msp
        \\mrsne r0, psp
        \\movs r1, #5
        \\b ra8_exception_report
        ,
        .usagefault =>
        \\tst lr, #4
        \\ite eq
        \\mrseq r0, msp
        \\mrsne r0, psp
        \\movs r1, #6
        \\b ra8_exception_report
        ,
    };
}

fn makeFaultTrampoline(comptime exc: VectorExc) *const fn () callconv(.naked) noreturn {
    return struct {
        fn handler() callconv(.naked) noreturn {
            asm volatile (faultBody(exc));
        }
    }.handler;
}

fn defaultSysTickHandler() callconv(.c) void {
    ra8_systick_default();
}

fn makeIrqStub(comptime slot: u16) *const fn () callconv(.c) void {
    return struct {
        fn handler() callconv(.c) void {
            ra8_isr_dispatch(slot);
        }
    }.handler;
}

fn comptimeDec(comptime n: usize) []const u8 {
    if (n >= 100) {
        return &.{ '0' + @as(u8, @intCast(n / 100)), '0' + @as(u8, @intCast((n / 10) % 10)), '0' + @as(u8, @intCast(n % 10)) };
    }
    if (n >= 10) {
        return &.{ '0' + @as(u8, @intCast(n / 10)), '0' + @as(u8, @intCast(n % 10)) };
    }
    return &.{'0' + @as(u8, @intCast(n))};
}

fn irqName(comptime n: usize) []const u8 {
    return "IRQ" ++ comptimeDec(n) ++ "_Handler";
}

fn vectorTableAsm() []const u8 {
    comptime {
        var buf: []const u8 =
            \\.section .vectors,"a",%progbits
            \\.align 2
            \\.global g_ra8_vector_table_start
            \\.type g_ra8_vector_table_start, %object
            \\.size g_ra8_vector_table_start, 512
            \\g_ra8_vector_table_start:
            \\  .word g_ra8_ls_stack_top
            \\  .word Reset_Handler
            \\  .word NMI_Handler
            \\  .word HardFault_Handler
            \\  .word MemManage_Handler
            \\  .word BusFault_Handler
            \\  .word UsageFault_Handler
            \\  .word SecureFault_Handler
            \\  .word 0
            \\  .word 0
            \\  .word 0
            \\  .word SVC_Handler
            \\  .word DebugMon_Handler
            \\  .word 0
            \\  .word PendSV_Handler
            \\  .word SysTick_Handler
            \\
        ;
        for (0..irq_count) |i| {
            buf = buf ++ "  .word " ++ irqName(i) ++ "\n";
        }
        buf = buf ++ ".previous\n";
        return buf;
    }
}

/// Comptime startup binder: emits `.vectors`, `Reset_Handler`, weak core
/// exceptions, and weak ICU IRQ stubs wired directly to Zig `system_init` and
/// `entry_fn` (no `extern fn SystemInit()` / `extern fn main()` linker seam).
pub fn BindStartup(
    comptime app_mod: type,
    comptime system_init: fn () void,
) type {
    const entry_fn = app_mod.main;
    return struct {
        /// Enter an RA8 Cortex-M85 firmware image after processor reset.
        fn resetHandler() callconv(.c) noreturn {
            // Must be first: clear LPSCR / SBYCR / DPSBYCR before any code executes WFI.
            lpmSafeBoot();

            // Step 1: copy initialized data from MRAM to SRAM BEFORE system_init()
            // (TrustZone variants may BLXNS to Non-Secure without returning).
            copyWords32(@intFromPtr(&g_ra8_ls_sidata), @intFromPtr(&g_ra8_ls_sdata), @intFromPtr(&g_ra8_ls_edata));

            // Step 2: zero BSS.
            zeroWords32(@intFromPtr(&g_ra8_ls_sbss), @intFromPtr(&g_ra8_ls_ebss));

            // Step 3: copy optional `.sram_text` from MRAM into SRAM (weak symbols -> 0 if absent).
            copyWords32(
                weakAddr("g_ra8_ls_sram_text_load"),
                weakAddr("g_ra8_ls_ssram_text"),
                weakAddr("g_ra8_ls_esram_text"),
            );

            // Step 3b: copy `.dtcm_data` and zero `.dtcm_bss` with 64-bit stores so
            // Cortex-M85 DTCM 64-bit ECC is valid before any sub-width access.
            copyDtcm64(
                weakAddr("g_ra8_ls_sdtcm_load"),
                weakAddr("g_ra8_ls_sdtcm"),
                weakAddr("g_ra8_ls_edtcm"),
            );
            zeroDtcm64(
                weakAddr("g_ra8_ls_sdtcm_bss"),
                weakAddr("g_ra8_ls_edtcm_bss"),
            );

            // Step 4: core-level init (VTOR, FPU, caches, priority grouping, IRQs masked).
            system_init();

            // Step 5: enter application main().
            const ret_type = @typeInfo(@TypeOf(entry_fn)).@"fn".return_type;
            if (ret_type == noreturn) {
                entry_fn();
            } else if (ret_type == void) {
                entry_fn();
                while (true) {
                    asm volatile ("wfi");
                }
            } else {
                @compileError("RA8 entry_fn must return void or noreturn");
            }
        }

        pub fn exportVectors() void {
            const Emitter = struct {
                comptime {
                    // Keep external undefined symbols visible to the linker.
                    _ = &g_ra8_ls_stack_top;
                    _ = &SysTick_Handler;

                    @export(&resetHandler, .{ .name = "Reset_Handler" });

                    // Reference any handler decls on `app_mod` so they are analyzed;
                    // weak defaults are emitted separately by `exportWeakHandlers()`
                    // to avoid same-ZCU weak/strong `@export` collisions in Zig 0.17.
                    const core_handlers = .{
                        "NMI_Handler",
                        "SecureFault_Handler",
                        "SVC_Handler",
                        "DebugMon_Handler",
                        "PendSV_Handler",
                        "HardFault_Handler",
                        "MemManage_Handler",
                        "BusFault_Handler",
                        "UsageFault_Handler",
                    };
                    for (core_handlers) |name| {
                        if (@hasDecl(app_mod, name)) {
                            _ = &@field(app_mod, name);
                        }
                    }

                    for (0..irq_count) |i| {
                        const name = irqName(i);
                        if (@hasDecl(app_mod, name)) {
                            _ = &@field(app_mod, name);
                        }
                    }

                    asm (vectorTableAsm());
                }
            };
            _ = Emitter;
        }
    };
}

/// Emit `Default_Handler` and all weak core-exception / ICU IRQ defaults.
/// Compiled into its own object file (separate from `BindStartup`) so strong
/// `@export` handlers in `app_mod` always override weak aliases at link time.
pub fn exportWeakHandlers() void {
    const Emitter = struct {
        comptime {
            _ = &ra8_exception_report;
            @export(&defaultHandler, .{ .name = "Default_Handler" });

            const weak_defaults = .{
                .{ "NMI_Handler", &defaultHandler },
                .{ "SecureFault_Handler", &defaultHandler },
                .{ "SVC_Handler", &defaultHandler },
                .{ "DebugMon_Handler", &defaultHandler },
                .{ "PendSV_Handler", &defaultHandler },
                .{ "SysTick_Handler", &defaultSysTickHandler },
                .{ "HardFault_Handler", makeFaultTrampoline(.hardfault) },
                .{ "MemManage_Handler", makeFaultTrampoline(.memmanage) },
                .{ "BusFault_Handler", makeFaultTrampoline(.busfault) },
                .{ "UsageFault_Handler", makeFaultTrampoline(.usagefault) },
            };
            for (weak_defaults) |entry| {
                @export(entry[1], .{ .name = entry[0], .linkage = .weak });
            }

            for (0..irq_count) |i| {
                @export(makeIrqStub(@intCast(i)), .{
                    .name = irqName(i),
                    .linkage = .weak,
                });
            }
        }
    };
    _ = Emitter;
}

/// Number of peripheral IRQ vector slots (HUM Ch 13 + 14).
pub fn ra8_vector_table_irq_count() usize {
    return irq_count;
}

/// Total Cortex-M85 vector table entries: 16 core slots + 112 ICU IRQs.
pub fn ra8_vector_table_slot_count() usize {
    return 16 + irq_count;
}

/// Canonical weak symbol name for peripheral IRQ slot `n`.
pub fn ra8_vector_table_irq_name(comptime n: usize) []const u8 {
    return comptime irqName(n);
}

/// Generated `.vectors` assembly block for host verification.
pub fn ra8_vector_table_asm() []const u8 {
    return comptime vectorTableAsm();
}

/// Fault trampoline assembly body for core exception `exc`.
pub fn ra8_vector_table_fault_body(comptime exc: VectorExc) []const u8 {
    return comptime faultBody(exc);
}
