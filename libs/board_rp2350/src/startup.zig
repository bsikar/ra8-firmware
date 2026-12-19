//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RP2350 Armv8-M (Cortex-M33) startup, vector table, Picobin IMAGE_DEF block,
//! FPU enable, `.data`/`.bss` relocation, and fault trap defaults (RA8FW-1828).
//!
//! Pure freestanding Zig: zero `.S` assembly files, zero C headers.

const std = @import("std");
const builtin = @import("builtin");

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

/// RP2350 system memory constants matching `ld/rp2350.ld`.
pub const mem = struct {
    pub const flash_base: u32 = 0x1000_0000;
    pub const flash_size: u32 = 4 * 1024 * 1024;
    pub const sram_base: u32 = 0x2000_0000;
    pub const sram_size: u32 = 512 * 1024;
    pub const peripheral_base: u32 = 0x4000_0000;
    pub const peripheral_size: u32 = 0x1000_0000;
    pub const sio_base: u32 = 0xD000_0000;
    pub const scs_vtor: usize = 0xE000_ED08;
    pub const scs_cpacr: usize = 0xE000_ED88;
    /// Full access to CP10 and CP11 (single-precision FPU).
    pub const cpacr_fpu_full: u32 = (0x3 << 20) | (0x3 << 22);
};

/// RP2350 Cortex-M33 vector table slot count: 16 core exceptions + 52 IRQs.
pub const core_vector_count: usize = 16;
pub const external_irq_count: usize = 52;
pub const total_vector_count: usize = core_vector_count + external_irq_count;

pub const VectorHandler = *const fn () callconv(.c) void;

/// Cortex-M33 architectural vector table layout (aligned to 256 bytes for VTOR).
pub const VectorTable = extern struct {
    initial_sp: usize,
    reset: ?VectorHandler,
    nmi: ?VectorHandler,
    hard_fault: ?VectorHandler,
    mem_manage: ?VectorHandler,
    bus_fault: ?VectorHandler,
    usage_fault: ?VectorHandler,
    secure_fault: ?VectorHandler,
    reserved_8: usize = 0,
    reserved_9: usize = 0,
    reserved_10: usize = 0,
    sv_call: ?VectorHandler,
    debug_mon: ?VectorHandler,
    reserved_13: usize = 0,
    pend_sv: ?VectorHandler,
    sys_tick: ?VectorHandler,
    irqs: [external_irq_count]?VectorHandler = @splat(null),
};

comptime {
    if (@sizeOf(VectorTable) != total_vector_count * @sizeOf(usize)) {
        @compileError("VectorTable size must equal 68 pointer-sized entries");
    }
}

/// RP2350 Picobin `IMAGE_DEF` metadata block (RP2350 Datasheet Ch. 5.9).
/// Marks an Arm Cortex-M33 Secure executable so the bootrom accepts the image.
pub const PicobinImageDef = extern struct {
    header: u32 = 0xFFFF_DED3,
    /// ITEM_1BS_IMAGE_TYPE: EXE | ARM | SECURE | RP2350 (0x1021_0142).
    image_type_item: u32 = 0x1021_0142,
    /// ITEM_1BS_LAST: block size = 1 word (0x0000_01FF).
    last_item: u32 = 0x0000_01FF,
    /// Relative pointer to next block (0 = self-loop, single-block chain).
    next_block_rel: u32 = 0x0000_0000,
    footer: u32 = 0xAB12_3579,
};

comptime {
    std.debug.assert(@sizeOf(PicobinImageDef) == 20);
}

/// Validate a Picobin IMAGE_DEF block's magic framing words.
pub fn validateImageDef(def: PicobinImageDef) bool {
    return def.header == 0xFFFF_DED3 and
        def.footer == 0xAB12_3579 and
        (def.last_item & 0xFF) == 0xFF;
}

/// Pure host-testable `.data` copy + `.bss` zero helper.
pub fn initMemorySegments(data_dst: []u8, data_src: []const u8, bss: []u8) void {
    const copy_len = @min(data_dst.len, data_src.len);
    for (0..copy_len) |i| {
        data_dst[i] = data_src[i];
    }
    for (bss) |*slot| {
        slot.* = 0;
    }
}

/// Default spin-halt handler for unhandled exceptions/IRQs.
pub fn defaultTrapHandler() callconv(.c) void {
    while (true) {
        if (comptime is_cortex_m33) {
            asm volatile ("wfi");
        } else {
            break;
        }
    }
}

/// Enable Cortex-M33 FPU coprocessors CP10/CP11 via `SCB.CPACR`.
pub fn enableFpu() void {
    if (comptime is_cortex_m33) {
        const cpacr: *volatile u32 = @ptrFromInt(mem.scs_cpacr);
        cpacr.* |= mem.cpacr_fpu_full;
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

/// Install the vector table address into `SCB.VTOR`.
pub fn setVtor(table_addr: u32) void {
    if (comptime is_cortex_m33) {
        const vtor: *volatile u32 = @ptrFromInt(mem.scs_vtor);
        vtor.* = table_addr;
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

/// Target-only startup binder: emits `.vector_table`, `.picobin_block`, and
/// `Reset_Handler` wired to the caller-provided `entry_fn` and optional
/// `sv_call`/`pend_sv`/`sys_tick` handlers.
pub fn BindStartup(comptime cfg: struct {
    entry_fn: fn () noreturn,
    sv_call: ?VectorHandler = null,
    pend_sv: ?VectorHandler = null,
    sys_tick: ?VectorHandler = null,
}) type {
    return struct {
        extern var __stack_top: u8;
        extern var __data_load: u8;
        extern var __data_start: u8;
        extern var __data_end: u8;
        extern var __bss_start: u8;
        extern var __bss_end: u8;

        pub export const picobin_image_def: PicobinImageDef linksection(".picobin_block") = .{};

        /// Exported linker entry point (`ENTRY(Reset_Handler)`).
        pub export fn Reset_Handler() callconv(.c) noreturn {
            if (comptime is_cortex_m33) {
                const data_start: [*]u8 = @ptrCast(&__data_start);
                const data_end: [*]u8 = @ptrCast(&__data_end);
                const data_load: [*]const u8 = @ptrCast(&__data_load);
                const data_len = @intFromPtr(data_end) - @intFromPtr(data_start);

                const bss_start: [*]u8 = @ptrCast(&__bss_start);
                const bss_end: [*]u8 = @ptrCast(&__bss_end);
                const bss_len = @intFromPtr(bss_end) - @intFromPtr(bss_start);

                initMemorySegments(data_start[0..data_len], data_load[0..data_len], bss_start[0..bss_len]);
                enableFpu();
            }
            cfg.entry_fn();
        }

        /// Concrete Cortex-M33 vector table record filled with linker symbol
        /// addresses (placed in `.vector_table` on freestanding Thumb targets).
        pub const HardwareVectors = extern struct {
            initial_sp: *const anyopaque,
            reset: VectorHandler,
            nmi: VectorHandler,
            hard_fault: VectorHandler,
            mem_manage: VectorHandler,
            bus_fault: VectorHandler,
            usage_fault: VectorHandler,
            secure_fault: VectorHandler,
            reserved_8: usize = 0,
            reserved_9: usize = 0,
            reserved_10: usize = 0,
            sv_call: VectorHandler,
            debug_mon: VectorHandler,
            reserved_13: usize = 0,
            pend_sv: VectorHandler,
            sys_tick: VectorHandler,
            irqs: [external_irq_count]VectorHandler,
        };

        pub fn exportVectors() void {
            if (comptime is_cortex_m33) {
                const S = struct {
                    export const rp2350_vectors: HardwareVectors linksection(".vector_table") = .{
                        .initial_sp = &__stack_top,
                        .reset = @ptrCast(&Reset_Handler),
                        .nmi = &defaultTrapHandler,
                        .hard_fault = &defaultTrapHandler,
                        .mem_manage = &defaultTrapHandler,
                        .bus_fault = &defaultTrapHandler,
                        .usage_fault = &defaultTrapHandler,
                        .secure_fault = &defaultTrapHandler,
                        .sv_call = cfg.sv_call orelse &defaultTrapHandler,
                        .debug_mon = &defaultTrapHandler,
                        .pend_sv = cfg.pend_sv orelse &defaultTrapHandler,
                        .sys_tick = cfg.sys_tick orelse &defaultTrapHandler,
                        .irqs = @splat(&defaultTrapHandler),
                    };
                };
                _ = &S.rp2350_vectors;
                _ = &picobin_image_def;
            }
        }
    };
}

// --- tests ---

test "Picobin IMAGE_DEF framing is valid and 20 bytes" {
    const def: PicobinImageDef = .{};
    try std.testing.expect(validateImageDef(def));
    try std.testing.expectEqual(@as(usize, 20), @sizeOf(PicobinImageDef));
    var bad = def;
    bad.header = 0;
    try std.testing.expect(!validateImageDef(bad));
}

test "VectorTable layout matches Cortex-M33 architectural slots" {
    try std.testing.expectEqual(@as(usize, 68 * @sizeOf(usize)), @sizeOf(VectorTable));
    try std.testing.expectEqual(@as(usize, 1 * @sizeOf(usize)), @offsetOf(VectorTable, "reset"));
    try std.testing.expectEqual(@as(usize, 11 * @sizeOf(usize)), @offsetOf(VectorTable, "sv_call"));
    try std.testing.expectEqual(@as(usize, 14 * @sizeOf(usize)), @offsetOf(VectorTable, "pend_sv"));
    try std.testing.expectEqual(@as(usize, 15 * @sizeOf(usize)), @offsetOf(VectorTable, "sys_tick"));
    try std.testing.expectEqual(@as(usize, 16 * @sizeOf(usize)), @offsetOf(VectorTable, "irqs"));
}

test "initMemorySegments copies .data and zeroes .bss" {
    const src = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    var dst = [_]u8{ 0, 0, 0, 0 };
    var bss = [_]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE };
    initMemorySegments(&dst, &src, &bss);
    try std.testing.expectEqualSlices(u8, &src, &dst);
    for (bss) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
