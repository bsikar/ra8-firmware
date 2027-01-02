//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full Cortex-M85 vector table (16 core exceptions + 96 ICU IELSR0..95
//! peripheral IRQ vectors) and freestanding `Reset_Handler` for FPB-RA8E1
//! (`R7FA8E1AFDCFB`, R01UH1129EJ0110).

const std = @import("std");

/// Number of peripheral IRQ vector slots exposed by the RA8E1 ICU (`IELSR0..95`).
pub const irq_count: usize = 96;
/// Total Cortex-M85 vector table entries: 16 core slots + 96 ICU IRQs.
pub const slot_count: usize = 16 + irq_count;

pub const VectorExc = enum(u32) {
    hardfault = 3,
    memmanage = 4,
    busfault = 5,
    usagefault = 6,
};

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
    systick_default: ?*const fn () void = null,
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
        @compileError("startup handlers must be a struct");
    }
    inline for (info.@"struct".field_names) |field_name| {
        if (!@hasField(StartupHandlers, field_name)) {
            @compileError("unknown startup handler field: " ++ field_name);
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
    if (n >= 100) {
        return &.{ '0' + @as(u8, @intCast(n / 100)), '0' + @as(u8, @intCast((n / 10) % 10)), '0' + @as(u8, @intCast(n % 10)) };
    }
    if (n >= 10) {
        return &.{ '0' + @as(u8, @intCast(n / 10)), '0' + @as(u8, @intCast(n % 10)) };
    }
    return &.{'0' + @as(u8, @intCast(n))};
}

pub fn irqName(comptime n: usize) []const u8 {
    return "IRQ" ++ comptimeDec(n) ++ "_Handler";
}

pub fn vectorTableAsm() []const u8 {
    comptime {
        var buf: []const u8 =
            \\.section .vectors,"a",%progbits
            \\.align 2
            \\.global g_ra8_vector_table_start
            \\.global g_pfnVectors
            \\.type g_ra8_vector_table_start, %object
            \\.size g_ra8_vector_table_start, 448
            \\g_ra8_vector_table_start:
            \\g_pfnVectors:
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

pub fn BindStartup(
    comptime app_mod: type,
    comptime system_init: fn () void,
) type {
    return BindStartupWith(app_mod, system_init, .{});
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
            copyWords32(@intFromPtr(&g_ra8_ls_sidata), @intFromPtr(&g_ra8_ls_sdata), @intFromPtr(&g_ra8_ls_edata));
            zeroWords32(@intFromPtr(&g_ra8_ls_sbss), @intFromPtr(&g_ra8_ls_ebss));
            copyWords32(
                weakAddr("g_ra8_ls_sram_text_load"),
                weakAddr("g_ra8_ls_ssram_text"),
                weakAddr("g_ra8_ls_esram_text"),
            );
            copyWords32(
                weakAddr("g_ra8_ls_sitcm_load"),
                weakAddr("g_ra8_ls_sitcm"),
                weakAddr("g_ra8_ls_eitcm"),
            );
            copyDtcm64(
                weakAddr("g_ra8_ls_sdtcm_load"),
                weakAddr("g_ra8_ls_sdtcm"),
                weakAddr("g_ra8_ls_edtcm"),
            );
            zeroDtcm64(
                weakAddr("g_ra8_ls_sdtcm_bss"),
                weakAddr("g_ra8_ls_edtcm_bss"),
            );

            system_init();

            const ret_type = @typeInfo(@TypeOf(entry_fn)).@"fn".return_type;
            if (ret_type == noreturn) {
                entry_fn();
            } else if (ret_type == void) {
                entry_fn();
                while (true) {
                    asm volatile ("wfi");
                }
            } else {
                @compileError("RA8E1 entry_fn must return void or noreturn");
            }
        }

        pub fn exportVectors() void {
            const Emitter = struct {
                comptime {
                    @setEvalBranchQuota(4000);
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

                    for (0..irq_count) |i| {
                        const name = irqName(i);
                        if (@hasDecl(app_mod, name)) {
                            _ = &@field(app_mod, name);
                        } else if (hasNonNullHandler(handlers, "isr_dispatch")) {
                            @export(makeIrqStub(@intCast(i), unwrapHandler(handlers, "isr_dispatch")), .{
                                .name = name,
                            });
                        }
                    }

                    asm (vectorTableAsm());
                }
            };
            _ = Emitter;
        }
    };
}

pub fn exportWeakHandlers() void {
    exportWeakHandlersWith(.{});
}

pub fn exportWeakHandlersWith(comptime handlers: anytype) void {
    comptime validateHandlers(handlers);
    const Emitter = struct {
        comptime {
            @setEvalBranchQuota(4000);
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

            for (0..irq_count) |i| {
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

test "FPB-RA8E1 vector table exposes 16 core exceptions plus 96 ICU IELSR IRQs" {
    try std.testing.expectEqual(@as(usize, 96), irq_count);
    try std.testing.expectEqual(@as(usize, 112), slot_count);
    const tbl = comptime vectorTableAsm();
    try std.testing.expect(std.mem.indexOf(u8, tbl, ".size g_ra8_vector_table_start, 448") != null);
    try std.testing.expect(std.mem.indexOf(u8, tbl, ".word Reset_Handler") != null);
    try std.testing.expect(std.mem.indexOf(u8, tbl, ".word SysTick_Handler") != null);
    try std.testing.expect(std.mem.indexOf(u8, tbl, ".word IRQ0_Handler") != null);
    try std.testing.expect(std.mem.indexOf(u8, tbl, ".word IRQ95_Handler") != null);
    try std.testing.expect(std.mem.indexOf(u8, tbl, ".word IRQ96_Handler") == null);
}
