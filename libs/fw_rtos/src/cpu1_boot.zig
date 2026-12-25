//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party Cortex-M33 (CPU1) vector table, SRAM data/bss setup, FPU
//! enable, and reset handler for dual-core EK-RA8D2 apps using `fw_rtos`
//! (`RA8FW-1621`).

pub const ticks_per_second: u32 = 1000;

extern var g_ra8_ls_cpu1_stack_top: u8;
extern var g_ra8_ls_cpu1_data_start: u8;
extern var g_ra8_ls_cpu1_data_end: u8;
extern const g_ra8_ls_cpu1_data_load: u8;
extern var g_ra8_ls_cpu1_bss_start: u8;
extern var g_ra8_ls_cpu1_bss_end: u8;

export fn ra8_cpu1_default_handler() callconv(.c) void {
    while (true) asm volatile ("wfi");
}

extern fn NMI_Handler() callconv(.c) void;
extern fn HardFault_Handler() callconv(.c) void;
extern fn MemManage_Handler() callconv(.c) void;
extern fn BusFault_Handler() callconv(.c) void;
extern fn UsageFault_Handler() callconv(.c) void;
extern fn SVC_Handler() callconv(.c) void;
extern fn DebugMon_Handler() callconv(.c) void;
extern fn PendSV_Handler() callconv(.c) void;
extern fn SysTick_Handler() callconv(.c) void;

fn initMemory() void {
    const data: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_start));
    const load: [*]const volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_load));
    const data_start_addr = @intFromPtr(data);
    const data_end_addr = @intFromPtr(&g_ra8_ls_cpu1_data_end);
    if (data_end_addr > data_start_addr) {
        const data_words = (data_end_addr - data_start_addr) / 4;
        for (0..data_words) |i| data[i] = load[i];
    }
    const bss: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_bss_start));
    const bss_start_addr = @intFromPtr(bss);
    const bss_end_addr = @intFromPtr(&g_ra8_ls_cpu1_bss_end);
    if (bss_end_addr > bss_start_addr) {
        const bss_words = (bss_end_addr - bss_start_addr) / 4;
        for (0..bss_words) |i| bss[i] = 0;
    }
}

/// Comptime CPU1 startup binder: emits `.cpu1_vectors`, weak exception
/// handlers, and `cpu1_reset_handler` calling `entry_fn` directly (no
/// `extern fn ra8_cpu1_main()` linker seam).
pub fn BindCpu1(comptime entry_fn: anytype) type {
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
                    const weak_names = [_][]const u8{
                        "NMI_Handler",
                        "HardFault_Handler",
                        "MemManage_Handler",
                        "BusFault_Handler",
                        "UsageFault_Handler",
                        "SVC_Handler",
                        "DebugMon_Handler",
                        "PendSV_Handler",
                        "SysTick_Handler",
                    };
                    for (weak_names) |sym| {
                        @export(&ra8_cpu1_default_handler, .{ .name = sym, .linkage = .weak });
                    }
                    @export(&resetHandler, .{ .name = "cpu1_reset_handler" });
                }
                export const _vectors linksection(".cpu1_vectors") = [16]?*const anyopaque{
                    &g_ra8_ls_cpu1_stack_top,
                    @ptrCast(&resetHandler),
                    @ptrCast(&NMI_Handler),
                    @ptrCast(&HardFault_Handler),
                    @ptrCast(&MemManage_Handler),
                    @ptrCast(&BusFault_Handler),
                    @ptrCast(&UsageFault_Handler),
                    @ptrCast(&ra8_cpu1_default_handler),
                    null,
                    null,
                    null,
                    @ptrCast(&SVC_Handler),
                    @ptrCast(&DebugMon_Handler),
                    null,
                    @ptrCast(&PendSV_Handler),
                    @ptrCast(&SysTick_Handler),
                };
            };
            _ = &Emitter._vectors;
        }
    };
}
