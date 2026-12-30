//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig Cortex-M33 (CPU1) startup, `.cpu1_vectors` vector table, and
//! `.data`/`.bss` initialization for RTOS CPU1 images (`RA8FW-1621`).
//!
//! `BindCpu1` / `BindCpu1With` binds comptime Zig handlers directly with zero
//! `extern fn` declarations. `exportWeakHandlers` / `exportWeakHandlersWith`
//! emits weak core exception defaults in a separate object file so strong
//! `@export` handlers (e.g. `Port.exportHandlers()` / `Port.exportModuleFaultHandlers()`)
//! override defaults deterministically at link time.

pub const ticks_per_second: u32 = 1000;

extern var g_ra8_ls_cpu1_stack_top: u8;
extern var g_ra8_ls_cpu1_data_start: u8;
extern var g_ra8_ls_cpu1_data_end: u8;
extern const g_ra8_ls_cpu1_data_load: u8;
extern var g_ra8_ls_cpu1_bss_start: u8;
extern var g_ra8_ls_cpu1_bss_end: u8;

/// Optional comptime Cortex-M33 exception handlers for `BindCpu1` /
/// `BindCpu1With` / `exportWeakHandlersWith`. Omitted fields default to the
/// built-in WFI trap handler (`defaultHandler`). Callers may also pass an
/// anonymous struct literal with `callconv(.naked)` handlers.
pub const VectorHandler = *const fn () callconv(.c) void;

pub const Cpu1Handlers = struct {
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
    /// Optional pure-Zig SysTick callback invoked by the default `SysTick_Handler`.
    systick_default: ?*const fn () void = null,
};

const handler_fields = .{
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

fn defaultHandler() callconv(.c) void {
    while (true) asm volatile ("wfi");
}

fn makeSysTickStub(comptime cb: anytype) VectorHandler {
    return struct {
        fn handler() callconv(.c) void {
            cb();
        }
    }.handler;
}

fn validateHandlers(comptime handlers: anytype, comptime allow_entry: bool) void {
    const info = @typeInfo(@TypeOf(handlers));
    if (info != .@"struct") {
        @compileError("cpu1_boot handlers must be a struct");
    }
    inline for (info.@"struct".field_names) |field_name| {
        if (allow_entry and (comptime eql(field_name, "entry") or eql(field_name, "entry_fn"))) {
            continue;
        }
        if (!@hasField(Cpu1Handlers, field_name)) {
            @compileError("unknown cpu1_boot handler field: " ++ field_name);
        }
    }
}

fn eql(comptime a: []const u8, comptime b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (x != y) return false;
    }
    return true;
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

/// Copy `byte_len` bytes of `.data` from `src` to `dst`, using 32-bit word
/// transfers while aligned and safely copying any 1..3 trailing bytes.
pub fn copyDataBytes(dst: [*]volatile u8, src: [*]const volatile u8, byte_len: usize) void {
    var offset: usize = 0;
    if ((@intFromPtr(dst) & 3) == 0 and (@intFromPtr(src) & 3) == 0) {
        const dst_words: [*]volatile u32 = @ptrCast(@alignCast(dst));
        const src_words: [*]const volatile u32 = @ptrCast(@alignCast(src));
        const word_count = byte_len / 4;
        for (0..word_count) |i| dst_words[i] = src_words[i];
        offset = word_count * 4;
    }
    while (offset < byte_len) : (offset += 1) {
        dst[offset] = src[offset];
    }
}

/// Zero `byte_len` bytes of `.bss` at `dst`, using 32-bit word stores while
/// aligned and safely zeroing any 1..3 trailing bytes.
pub fn zeroBssBytes(dst: [*]volatile u8, byte_len: usize) void {
    var offset: usize = 0;
    if ((@intFromPtr(dst) & 3) == 0) {
        const dst_words: [*]volatile u32 = @ptrCast(@alignCast(dst));
        const word_count = byte_len / 4;
        for (0..word_count) |i| dst_words[i] = 0;
        offset = word_count * 4;
    }
    while (offset < byte_len) : (offset += 1) {
        dst[offset] = 0;
    }
}

fn initMemory() void {
    const data_start_addr = @intFromPtr(&g_ra8_ls_cpu1_data_start);
    const data_end_addr = @intFromPtr(&g_ra8_ls_cpu1_data_end);
    if (data_end_addr > data_start_addr) {
        const dst: [*]volatile u8 = @ptrCast(&g_ra8_ls_cpu1_data_start);
        const src: [*]const volatile u8 = @ptrCast(&g_ra8_ls_cpu1_data_load);
        copyDataBytes(dst, src, data_end_addr - data_start_addr);
    }
    const bss_start_addr = @intFromPtr(&g_ra8_ls_cpu1_bss_start);
    const bss_end_addr = @intFromPtr(&g_ra8_ls_cpu1_bss_end);
    if (bss_end_addr > bss_start_addr) {
        const dst: [*]volatile u8 = @ptrCast(&g_ra8_ls_cpu1_bss_start);
        zeroBssBytes(dst, bss_end_addr - bss_start_addr);
    }
}

fn cpu1VectorTableAsm() []const u8 {
    return (
        \\.section .cpu1_vectors,"a",%progbits
        \\.align 2
        \\.global g_ra8_cpu1_vector_table_start
        \\.type g_ra8_cpu1_vector_table_start, %object
        \\.size g_ra8_cpu1_vector_table_start, 64
        \\g_ra8_cpu1_vector_table_start:
        \\  .word g_ra8_ls_cpu1_stack_top
        \\  .word cpu1_reset_handler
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
        \\.previous
        \\
    );
}

/// Comptime CPU1 startup binder: accepts either `entry_fn` directly
/// (`BindCpu1(cpu1Main)`) or a config struct with `.entry` (or `.entry_fn`)
/// plus optional `Cpu1Handlers` overrides.
pub fn BindCpu1(comptime spec: anytype) type {
    if (@typeInfo(@TypeOf(spec)) == .@"struct") {
        comptime validateHandlers(spec, true);
        if (@hasField(@TypeOf(spec), "entry")) {
            return BindCpu1With(spec.entry, spec);
        }
        if (@hasField(@TypeOf(spec), "entry_fn")) {
            return BindCpu1With(spec.entry_fn, spec);
        }
        @compileError("BindCpu1 config struct requires an `.entry` or `.entry_fn` field");
    }
    return BindCpu1With(spec, .{});
}

/// Comptime CPU1 startup binder with explicit optional handler hooks.
/// Emits `.cpu1_vectors` and `cpu1_reset_handler` calling `entry_fn` directly
/// with zero `extern fn` declarations.
pub fn BindCpu1With(comptime entry_fn: anytype, comptime handlers: anytype) type {
    comptime validateHandlers(handlers, true);
    return struct {
        fn resetHandler() callconv(.c) noreturn {
            initMemory();
            const cpacr: *volatile u32 = @ptrFromInt(0xE000_ED88);
            cpacr.* |= (0xF << 20);
            asm volatile ("dsb sy\n\tisb" ::: .{ .memory = true });
            const ret_type = @typeInfo(@TypeOf(entry_fn)).@"fn".return_type;
            if (ret_type == noreturn) {
                entry_fn();
            } else if (ret_type == void) {
                entry_fn();
                while (true) asm volatile ("wfi");
            } else {
                @compileError("CPU1 entry_fn must return void or noreturn");
            }
        }

        pub fn exportVectors() void {
            const Emitter = struct {
                comptime {
                    _ = &g_ra8_ls_cpu1_stack_top;
                    @export(&resetHandler, .{ .name = "cpu1_reset_handler" });

                    for (handler_fields) |entry| {
                        if (hasNonNullHandler(handlers, entry[0])) {
                            @export(exportPtr(unwrapHandler(handlers, entry[0])), .{
                                .name = entry[1],
                            });
                        }
                    }

                    if (!hasNonNullHandler(handlers, "sys_tick") and
                        hasNonNullHandler(handlers, "systick_default"))
                    {
                        @export(makeSysTickStub(unwrapHandler(handlers, "systick_default")), .{
                            .name = "SysTick_Handler",
                        });
                    }

                    asm (cpu1VectorTableAsm());
                }
            };
            _ = Emitter;
        }
    };
}

/// Emit weak Cortex-M33 exception defaults for CPU1 in a separate object file
/// so strong `@export` handlers (e.g. `fw_rtos` `Port.exportHandlers()`) never
/// collide with weak aliases in the same compilation unit.
pub fn exportWeakHandlers() void {
    exportWeakHandlersWith(.{});
}

/// Emit weak Cortex-M33 exception defaults for CPU1 using optional comptime
/// handler overrides (`Cpu1Handlers` or anonymous struct).
pub fn exportWeakHandlersWith(comptime handlers: anytype) void {
    comptime validateHandlers(handlers, false);
    const Emitter = struct {
        comptime {
            for (handler_fields) |entry| {
                const field_name = entry[0];
                const sym_name = entry[1];
                if (eql(field_name, "sys_tick")) {
                    if (hasNonNullHandler(handlers, "sys_tick")) {
                        @export(exportPtr(unwrapHandler(handlers, "sys_tick")), .{
                            .name = sym_name,
                            .linkage = .weak,
                        });
                    } else if (hasNonNullHandler(handlers, "systick_default")) {
                        @export(makeSysTickStub(unwrapHandler(handlers, "systick_default")), .{
                            .name = sym_name,
                            .linkage = .weak,
                        });
                    } else {
                        @export(&defaultHandler, .{ .name = sym_name, .linkage = .weak });
                    }
                } else if (hasNonNullHandler(handlers, field_name)) {
                    @export(exportPtr(unwrapHandler(handlers, field_name)), .{
                        .name = sym_name,
                        .linkage = .weak,
                    });
                } else {
                    @export(&defaultHandler, .{ .name = sym_name, .linkage = .weak });
                }
            }
        }
    };
    _ = Emitter;
}

test "cpu1_boot copyDataBytes and zeroBssBytes handle unaligned tail bytes without truncation" {
    const std = @import("std");
    const lengths = [_]usize{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };
    for (lengths) |len| {
        var src align(4) = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB, 0xCC };
        var dst: [12]u8 align(4) = @splat(0xEE);
        copyDataBytes(&dst, &src, len);
        try std.testing.expectEqualSlices(u8, src[0..len], dst[0..len]);
        for (dst[len..]) |b| try std.testing.expectEqual(@as(u8, 0xEE), b);

        var bss: [12]u8 align(4) = @splat(0xDD);
        zeroBssBytes(&bss, len);
        for (bss[0..len]) |b| try std.testing.expectEqual(@as(u8, 0), b);
        for (bss[len..]) |b| try std.testing.expectEqual(@as(u8, 0xDD), b);
    }
}
