//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Parameterized Cortex-M85 / Cortex-M33 vector table and default interrupt
//! handlers for Renesas RA SoCs (RA8D2, RA8P1, RA8E1, RA4T1, and CPU1 M33).
//! [Ring 1 / Boot] {World: S}
//!
//! Emits the interrupt vector table that the processor reads at reset from
//! VTOR. Slot 0 is the initial main stack pointer, slot 1 is `Reset_Handler`,
//! slots 2..15 are the standard ARM core exceptions, and slots 16..(16+N-1)
//! are peripheral IRQs routed through the ICU's IELSR table (`isr_dispatch`),
//! where `N = dev_map.irq_count` (112 on RA8D2/RA8P1; 96 on RA8E1/RA4T1).
//!
//! `ForDevice(device_map.mapFor(mcu_variant))` parameterizes `lpmSafeBoot()`
//! (`PRCR`, optional `LPSCR`, `SBYCR`, `DPSBYCR`), `irq_count`, and DTCM ECC
//! initialization cleanly per MCU without hardcoded RA8D2-only addresses.
//! Top-level `BindStartup` / `BindStartupWith` / `exportWeakHandlers` /
//! `exportWeakHandlersWith` remain 100% backwards-compatible (RA8D2 default).

/// Default peripheral IRQ slot count (RA8D2 / RA8P1 HUM Ch 13 + 14).
const default_irq_count: usize = 112;

/// Default RA8D2/RA8P1 boot descriptor matching `regs/device_map.mapFor(.ra8d2)`.
pub const default_device_config = .{
    .sysc_base = @as(usize, 0x4001_E000),
    .prcr_off = @as(u16, 0x03FA),
    .sbycr_off = @as(u16, 0x000C),
    .dpsbycr_off = @as(u16, 0x0A00),
    .lpscr_off = @as(u16, 0x0A90),
    .sbycr_reset_val = @as(u8, 0x40),
    .dpsbycr_reset_val = @as(u8, 0x14),
    .has_lpscr = true,
    .irq_count = @as(u16, default_irq_count),
    .has_dtcm = true,
    .is_cpu1 = false,
};

/// Computed LPM cold-reset register addresses for a given `DeviceMap`.
pub const LpmBootPlan = struct {
    prcr_addr: usize,
    sbycr_addr: usize,
    dpsbycr_addr: usize,
    lpscr_addr: ?usize,
    sbycr_reset_val: u8,
    dpsbycr_reset_val: u8,
    skip_lpm: bool = false,
};

/// Derive the SYSC LPM register plan from any `regs/device_map.DeviceMap`
/// (or compatible structural descriptor). On RA4T1 `prcr_addr = 0x4001_E3FE`,
/// `dpsbycr_addr = 0x4001_E400`, and `lpscr_addr = null` (`has_lpscr == false`).
pub fn lpmSafeBootPlan(dev_map: anytype) LpmBootPlan {
    const T = @TypeOf(dev_map);
    const is_cpu1: bool = if (@hasField(T, "is_cpu1")) dev_map.is_cpu1 else false;
    const sbycr_off: usize = if (@hasField(T, "sbycr_off")) dev_map.sbycr_off else 0x000C;
    const dpsbycr_off: usize = if (@hasField(T, "dpsbycr_off")) dev_map.dpsbycr_off else 0x0A00;
    const lpscr_off: usize = if (@hasField(T, "lpscr_off")) dev_map.lpscr_off else 0x0A90;
    const sbycr_val: u8 = if (@hasField(T, "sbycr_reset_val")) dev_map.sbycr_reset_val else 0x40;
    const dpsbycr_val: u8 = if (@hasField(T, "dpsbycr_reset_val")) dev_map.dpsbycr_reset_val else 0x14;
    return .{
        .prcr_addr = dev_map.sysc_base + @as(usize, dev_map.prcr_off),
        .sbycr_addr = dev_map.sysc_base + sbycr_off,
        .dpsbycr_addr = dev_map.sysc_base + dpsbycr_off,
        .lpscr_addr = if (dev_map.has_lpscr) (dev_map.sysc_base + lpscr_off) else null,
        .sbycr_reset_val = sbycr_val,
        .dpsbycr_reset_val = dpsbycr_val,
        .skip_lpm = is_cpu1,
    };
}

/// Restore SYSC LPM registers to cold-reset values before any WFI using
/// `dev_map` (`regs/device_map.mapFor(mcu_variant)`).
pub inline fn lpmSafeBootFor(comptime dev_map: anytype) void {
    const plan = comptime lpmSafeBootPlan(dev_map);
    if (plan.skip_lpm) return;
    const prcr: *volatile u16 = @ptrFromInt(plan.prcr_addr);
    const sbycr: *volatile u8 = @ptrFromInt(plan.sbycr_addr);
    const dpsbycr: *volatile u8 = @ptrFromInt(plan.dpsbycr_addr);
    prcr.* = 0xA502;
    if (plan.lpscr_addr) |lpscr_addr| {
        const lpscr: *volatile u8 = @ptrFromInt(lpscr_addr);
        lpscr.* = 0x00;
    }
    sbycr.* = plan.sbycr_reset_val;
    dpsbycr.* = plan.dpsbycr_reset_val;
    prcr.* = 0xA500;
}

/// Exception numbers matching the Cortex-M vector table slots.
pub const VectorExc = enum(u32) {
    hardfault = 3,
    memmanage = 4,
    busfault = 5,
    usagefault = 6,
};

/// Optional comptime vector and runtime hooks for `BindStartupWith` and
/// `exportWeakHandlersWith`. Omitted fields default to the built-in trap or
/// fault-trampoline handlers. Callers may also pass an anonymous struct literal
/// with `callconv(.naked)` handlers for core exception slots.
pub const VectorHandler = *const fn () callconv(.c) void;

pub const StartupHandlers = struct {
    nmi: ?VectorHandler = null,
    hard_fault: ?VectorHandler = null,
    mem_manage: ?VectorHandler = null,
    bus_fault: ?VectorHandler = null,
    usage_fault: ?VectorHandler = null,
    secure_fault: ?VectorHandler = null,
    sv_call: ?VectorHandler = null,
    debug_mon: ?VectorHandler = null,
    pend_sv: ?VectorHandler = null,
    sys_tick: ?VectorHandler = null,
    /// Optional Zig SysTick callback invoked by the default `SysTick_Handler`.
    systick_default: ?*const fn () void = null,
    /// Optional Zig ICU peripheral IRQ dispatcher invoked by `IRQ0_Handler`..`IRQ<N-1>_Handler`.
    isr_dispatch: ?*const fn (u16) void = null,
};

const core_handler_fields = .{
    .{ "nmi", "NMI_Handler" },
    .{ "hard_fault", "HardFault_Handler" },
    .{ "mem_manage", "MemManage_Handler" },
    .{ "bus_fault", "BusFault_Handler" },
    .{ "usage_fault", "UsageFault_Handler" },
    .{ "secure_fault", "SecureFault_Handler" },
    .{ "sv_call", "SVC_Handler" },
    .{ "debug_mon", "DebugMon_Handler" },
    .{ "pend_sv", "PendSV_Handler" },
    .{ "sys_tick", "SysTick_Handler" },
};

// Required linker-provided section boundaries (`g_ra8_ls_*`).
extern const g_ra8_ls_stack_top: u32;
extern const g_ra8_ls_sdata: u32;
extern const g_ra8_ls_edata: u32;
extern const g_ra8_ls_sidata: u32;
extern const g_ra8_ls_sbss: u32;
extern const g_ra8_ls_ebss: u32;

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

fn makeSysTickStub(comptime cb: anytype) VectorHandler {
    return struct {
        fn handler() callconv(.c) void {
            cb();
        }
    }.handler;
}

fn makeIrqStub(comptime slot: u16, comptime dispatch: anytype) VectorHandler {
    return struct {
        fn handler() callconv(.c) void {
            dispatch(slot);
        }
    }.handler;
}

fn validateHandlers(comptime handlers: anytype) void {
    const info = @typeInfo(@TypeOf(handlers));
    if (info != .@"struct") {
        @compileError("vector_table handlers must be a struct");
    }
    inline for (info.@"struct".field_names) |field_name| {
        if (!@hasField(StartupHandlers, field_name)) {
            @compileError("unknown vector_table handler field: " ++ field_name);
        }
    }
}

fn hasNonNullHandler(comptime handlers: anytype, comptime field_name: []const u8) bool {
    if (!@hasField(@TypeOf(handlers), field_name)) return false;
    const val = @field(handlers, field_name);
    if (@TypeOf(val) == @TypeOf(null)) return false;
    if (@typeInfo(@TypeOf(val)) == .optional) return val != null;
    return true;
}

fn unwrapHandler(comptime handlers: anytype, comptime field_name: []const u8) @TypeOf(blk: {
    const val = @field(handlers, field_name);
    break :blk if (@typeInfo(@TypeOf(val)) == .optional) val.? else val;
}) {
    const val = @field(handlers, field_name);
    return if (@typeInfo(@TypeOf(val)) == .optional) val.? else val;
}

fn exportPtr(comptime h: anytype) @TypeOf(if (@typeInfo(@TypeOf(h)) == .@"fn") &h else h) {
    return if (@typeInfo(@TypeOf(h)) == .@"fn") &h else h;
}

fn comptimeDec(comptime n: usize) []const u8 {
    if (n >= 1000) {
        return &.{
            '0' + @as(u8, @intCast((n / 1000) % 10)),
            '0' + @as(u8, @intCast((n / 100) % 10)),
            '0' + @as(u8, @intCast((n / 10) % 10)),
            '0' + @as(u8, @intCast(n % 10)),
        };
    }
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

/// Generate the `.vectors` assembly section for an arbitrary peripheral IRQ count.
pub fn vectorTableAsmForCount(comptime irq_count_val: usize) []const u8 {
    comptime {
        const table_bytes: usize = (16 + irq_count_val) * 4;
        var buf: []const u8 =
            \\.section .vectors,"a",%progbits
            \\.align 2
            \\.global g_ra8_vector_table_start
            \\.type g_ra8_vector_table_start, %object
            \\.size g_ra8_vector_table_start, 
        ++ comptimeDec(table_bytes) ++ "\n" ++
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
        for (0..irq_count_val) |i| {
            buf = buf ++ "  .word " ++ irqName(i) ++ "\n";
        }
        buf = buf ++ ".previous\n";
        return buf;
    }
}

/// Generate the `.vectors` assembly section for `dev_map` (`device_map.mapFor(...)`).
pub fn vectorTableAsmFor(comptime dev_map: anytype) []const u8 {
    return comptime vectorTableAsmForCount(@as(usize, dev_map.irq_count));
}

/// Instantiate a complete device-parameterized vector-table and startup binder
/// driven by `dev_map` (`regs/device_map.mapFor(mcu_variant)`).
pub fn ForDevice(comptime dev_map: anytype) type {
    const dev_irq_count: usize = @as(usize, dev_map.irq_count);
    const has_dtcm: bool = if (@hasField(@TypeOf(dev_map), "has_dtcm")) dev_map.has_dtcm else true;
    return struct {
        const Self = @This();
        pub const irq_count: usize = dev_irq_count;
        pub const lpm_plan: LpmBootPlan = lpmSafeBootPlan(dev_map);

        pub inline fn lpmSafeBoot() void {
            lpmSafeBootFor(dev_map);
        }

        pub fn BindStartup(
            comptime app_mod: type,
            comptime system_init: fn () void,
        ) type {
            return Self.BindStartupWith(app_mod, system_init, .{});
        }

        pub fn BindStartupWith(
            comptime app_mod: type,
            comptime system_init: fn () void,
            comptime handlers: anytype,
        ) type {
            comptime validateHandlers(handlers);
            const entry_fn = app_mod.main;
            return struct {
                fn resetHandler() callconv(.c) noreturn {
                    // Must be first: clear LPM standby bits before any WFI.
                    lpmSafeBoot();

                    // Step 1: copy initialized data from code flash/MRAM to SRAM BEFORE system_init().
                    copyWords32(@intFromPtr(&g_ra8_ls_sidata), @intFromPtr(&g_ra8_ls_sdata), @intFromPtr(&g_ra8_ls_edata));

                    // Step 2: zero BSS.
                    zeroWords32(@intFromPtr(&g_ra8_ls_sbss), @intFromPtr(&g_ra8_ls_ebss));

                    // Step 3: copy optional `.sram_text` into ITCM/SRAM (weak symbols -> 0 if absent).
                    // Cortex-M85 ITCM uses 64-bit ECC words, so copy with 64-bit stores and sync before fetch.
                    if (comptime has_dtcm) {
                        copyDtcm64(
                            weakAddr("g_ra8_ls_sram_text_load"),
                            weakAddr("g_ra8_ls_ssram_text"),
                            weakAddr("g_ra8_ls_esram_text"),
                        );
                    } else {
                        copyWords32(
                            weakAddr("g_ra8_ls_sram_text_load"),
                            weakAddr("g_ra8_ls_ssram_text"),
                            weakAddr("g_ra8_ls_esram_text"),
                        );
                    }
                    asm volatile ("dsb sy\nisb" ::: .{ .memory = true });

                    // Step 3b: copy `.dtcm_data` and zero `.dtcm_bss` with 64-bit stores on
                    // parts with ECC-backed DTCM (RA8D2/RA8P1/RA8E1; omitted on RA4T1).
                    if (comptime has_dtcm) {
                        copyDtcm64(
                            weakAddr("g_ra8_ls_sdtcm_load"),
                            weakAddr("g_ra8_ls_sdtcm"),
                            weakAddr("g_ra8_ls_edtcm"),
                        );
                        zeroDtcm64(
                            weakAddr("g_ra8_ls_sdtcm_bss"),
                            weakAddr("g_ra8_ls_edtcm_bss"),
                        );
                    }

                    // Step 4: core-level init (VTOR, FPU, caches/MPU, priority grouping, IRQs masked).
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
                            @setEvalBranchQuota(8000);
                            _ = &g_ra8_ls_stack_top;

                            @export(&resetHandler, .{ .name = "Reset_Handler" });

                            for (core_handler_fields) |entry| {
                                const field_name = entry[0];
                                const sym_name = entry[1];
                                if (@hasDecl(app_mod, sym_name)) {
                                    _ = &@field(app_mod, sym_name);
                                } else if (hasNonNullHandler(handlers, field_name)) {
                                    @export(exportPtr(unwrapHandler(handlers, field_name)), .{ .name = sym_name });
                                }
                            }

                            if (!@hasDecl(app_mod, "SysTick_Handler") and
                                !hasNonNullHandler(handlers, "sys_tick") and
                                hasNonNullHandler(handlers, "systick_default"))
                            {
                                @export(makeSysTickStub(unwrapHandler(handlers, "systick_default")), .{
                                    .name = "SysTick_Handler",
                                });
                            }

                            for (0..dev_irq_count) |i| {
                                const name = irqName(i);
                                if (@hasDecl(app_mod, name)) {
                                    _ = &@field(app_mod, name);
                                } else if (hasNonNullHandler(handlers, "isr_dispatch")) {
                                    @export(makeIrqStub(@intCast(i), unwrapHandler(handlers, "isr_dispatch")), .{
                                        .name = name,
                                    });
                                }
                            }

                            asm (vectorTableAsmForCount(dev_irq_count));
                        }
                    };
                    _ = Emitter;
                }
            };
        }

        pub fn exportWeakHandlers() void {
            Self.exportWeakHandlersWith(.{});
        }

        pub fn exportWeakHandlersWith(comptime handlers: anytype) void {
            comptime validateHandlers(handlers);
            const Emitter = struct {
                comptime {
                    @setEvalBranchQuota(8000);
                    @export(&defaultHandler, .{ .name = "Default_Handler" });

                    const simple_defaults = .{
                        .{ "nmi", "NMI_Handler" },
                        .{ "secure_fault", "SecureFault_Handler" },
                        .{ "sv_call", "SVC_Handler" },
                        .{ "debug_mon", "DebugMon_Handler" },
                        .{ "pend_sv", "PendSV_Handler" },
                    };
                    for (simple_defaults) |entry| {
                        if (hasNonNullHandler(handlers, entry[0])) {
                            @export(exportPtr(unwrapHandler(handlers, entry[0])), .{
                                .name = entry[1],
                                .linkage = .weak,
                            });
                        } else {
                            @export(&defaultHandler, .{ .name = entry[1], .linkage = .weak });
                        }
                    }

                    if (hasNonNullHandler(handlers, "sys_tick")) {
                        @export(exportPtr(unwrapHandler(handlers, "sys_tick")), .{
                            .name = "SysTick_Handler",
                            .linkage = .weak,
                        });
                    } else if (hasNonNullHandler(handlers, "systick_default")) {
                        @export(makeSysTickStub(unwrapHandler(handlers, "systick_default")), .{
                            .name = "SysTick_Handler",
                            .linkage = .weak,
                        });
                    } else {
                        @export(&defaultHandler, .{ .name = "SysTick_Handler", .linkage = .weak });
                    }

                    const fault_defaults = .{
                        .{ "hard_fault", "HardFault_Handler", VectorExc.hardfault },
                        .{ "mem_manage", "MemManage_Handler", VectorExc.memmanage },
                        .{ "bus_fault", "BusFault_Handler", VectorExc.busfault },
                        .{ "usage_fault", "UsageFault_Handler", VectorExc.usagefault },
                    };
                    for (fault_defaults) |entry| {
                        if (hasNonNullHandler(handlers, entry[0])) {
                            @export(exportPtr(unwrapHandler(handlers, entry[0])), .{
                                .name = entry[1],
                                .linkage = .weak,
                            });
                        } else {
                            @export(makeFaultTrampoline(entry[2]), .{
                                .name = entry[1],
                                .linkage = .weak,
                            });
                        }
                    }

                    for (0..dev_irq_count) |i| {
                        if (hasNonNullHandler(handlers, "isr_dispatch")) {
                            @export(makeIrqStub(@intCast(i), unwrapHandler(handlers, "isr_dispatch")), .{
                                .name = irqName(i),
                                .linkage = .weak,
                            });
                        } else {
                            @export(&defaultHandler, .{
                                .name = irqName(i),
                                .linkage = .weak,
                            });
                        }
                    }
                }
            };
            _ = Emitter;
        }

        pub fn ra8_vector_table_irq_count() usize {
            return dev_irq_count;
        }

        pub fn ra8_vector_table_slot_count() usize {
            return 16 + dev_irq_count;
        }

        pub fn ra8_vector_table_asm() []const u8 {
            return comptime vectorTableAsmForCount(dev_irq_count);
        }
    };
}

const default_vt = ForDevice(default_device_config);

/// Device-parameterized startup binder convenience wrapper.
pub fn BindStartupFor(
    comptime dev_map: anytype,
    comptime app_mod: type,
    comptime system_init: fn () void,
    comptime handlers: anytype,
) type {
    return ForDevice(dev_map).BindStartupWith(app_mod, system_init, handlers);
}

/// Device-parameterized weak handler emitter convenience wrapper.
pub fn exportWeakHandlersFor(comptime dev_map: anytype, comptime handlers: anytype) void {
    ForDevice(dev_map).exportWeakHandlersWith(handlers);
}

/// Comptime startup binder: emits `.vectors`, `Reset_Handler`, and optional
/// comptime-bound core exception / ICU IRQ handlers wired directly to Zig
/// `system_init` and `app_mod.main` with zero `extern fn` linker seams.
pub fn BindStartup(
    comptime app_mod: type,
    comptime system_init: fn () void,
) type {
    return default_vt.BindStartup(app_mod, system_init);
}

/// Comptime startup binder with explicit optional handler hooks (`StartupHandlers`
/// or an anonymous struct literal).
pub fn BindStartupWith(
    comptime app_mod: type,
    comptime system_init: fn () void,
    comptime handlers: anytype,
) type {
    return default_vt.BindStartupWith(app_mod, system_init, handlers);
}

/// Emit `Default_Handler` and all weak core-exception / ICU IRQ defaults.
pub fn exportWeakHandlers() void {
    default_vt.exportWeakHandlers();
}

/// Emit `Default_Handler` and weak core-exception / ICU IRQ defaults using
/// optional comptime handler bindings (`StartupHandlers` or anonymous struct).
pub fn exportWeakHandlersWith(comptime handlers: anytype) void {
    default_vt.exportWeakHandlersWith(handlers);
}

/// Number of peripheral IRQ vector slots (default RA8D2/RA8P1: 112).
pub fn ra8_vector_table_irq_count() usize {
    return default_vt.ra8_vector_table_irq_count();
}

/// Total Cortex-M vector table entries: 16 core slots + peripheral IRQs.
pub fn ra8_vector_table_slot_count() usize {
    return default_vt.ra8_vector_table_slot_count();
}

/// Canonical weak symbol name for peripheral IRQ slot `n`.
pub fn ra8_vector_table_irq_name(comptime n: usize) []const u8 {
    return comptime irqName(n);
}

/// Generated `.vectors` assembly block for host verification.
pub fn ra8_vector_table_asm() []const u8 {
    return comptime default_vt.ra8_vector_table_asm();
}

/// Fault trampoline assembly body for core exception `exc`.
pub fn ra8_vector_table_fault_body(comptime exc: VectorExc) []const u8 {
    return comptime faultBody(exc);
}
