// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Non-Secure main entry point: launches `ra8_zig_rtos` and demo worker threads.

const rtos = @import("ra8_zig_rtos");

const k_ra8_ok: u16 = 0;
const k_ns_scb_vtor_addr: usize = 0xE000ED08;
const k_ns_cpuclk_hz: u32 = 1_000_000_000;

const k_ns_ui_thread_stack_size: usize = 2048;
const k_ns_work_thread_stack_size: usize = 2048;
const k_ns_ui_heartbeat_iters: u32 = 50;
const k_ns_work_heartbeat_iters: u32 = 10;
const k_ns_ui_sleep_ticks: u32 = 20;
const k_ns_work_sleep_ticks: u32 = 100;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 4,
    .max_timers = 4,
    .timer_wheel_slots = 8,
    .max_mutexes = 2,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);

comptime {
    Port.exportHandlers();
}

extern var g_ra8_ls_ns_bss_start: u32;
extern var g_ra8_ls_ns_bss_end: u32;
extern var g_ra8_ls_ns_stack_top: u32;
extern var g_ra8_ls_ns_run_start: u32;

extern fn ra8_nsc_log_emit(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) u16;
extern fn ra8_nsc_periph_init() callconv(.c) u16;

var s_kernel: Kernel linksection(".ns_bss") = undefined;
var s_ui_thread_stack: [k_ns_ui_thread_stack_size]u8 align(8) linksection(".ns_bss") = undefined;
var s_work_thread_stack: [k_ns_work_thread_stack_size]u8 align(8) linksection(".ns_bss") = undefined;

export fn ns_nmi_halt() linksection(".ns_text") callconv(.c) noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn uiThreadEntry(_: usize) linksection(".ns_text") void {
    _ = ra8_nsc_log_emit("UI", "UI thread started -- Simulating screen/event loop");
    var count: u32 = 0;
    while (true) {
        count +%= 1;
        if ((count % k_ns_ui_heartbeat_iters) == 0) {
            _ = ra8_nsc_log_emit("UI", "UI Loop: Refreshing screen layout...");
        }
        s_kernel.sleep(k_ns_ui_sleep_ticks) catch {};
    }
}

fn workThreadEntry(_: usize) linksection(".ns_text") void {
    _ = ra8_nsc_log_emit("WORK", "Worker thread started -- Processing background tasks");
    var count: u32 = 0;
    while (true) {
        count +%= 1;
        if ((count % k_ns_work_heartbeat_iters) == 0) {
            _ = ra8_nsc_log_emit("WORK", "Worker Loop: Reading battery & sensor state via NSC veneers");
        }
        s_kernel.sleep(k_ns_work_sleep_ticks) catch {};
    }
}

pub export fn ns_reset_handler() linksection(".ns_text") callconv(.c) noreturn {
    var dst: [*]volatile u32 = @ptrCast(&g_ra8_ls_ns_bss_start);
    const end_addr = @intFromPtr(&g_ra8_ls_ns_bss_end);
    while (@intFromPtr(dst) < end_addr) {
        dst[0] = 0;
        dst += 1;
    }
    const vtor: *volatile u32 = @ptrFromInt(k_ns_scb_vtor_addr);
    vtor.* = @intFromPtr(&g_ra8_ls_ns_run_start);

    if (ra8_nsc_periph_init() != k_ra8_ok) ns_nmi_halt();
    _ = ra8_nsc_log_emit("BOOT", "tz_threadx_demo: Non-Secure world online!");

    s_kernel = Kernel.init();
    Port.bind(&s_kernel);
    Port.initLowLevel(k_ns_cpuclk_hz, rtos_cfg.tick_hz) catch ns_nmi_halt();

    _ = s_kernel.createThread(.{
        .name = "UI Thread",
        .entry = &uiThreadEntry,
        .priority = 10,
        .stack = &s_ui_thread_stack,
    }) catch ns_nmi_halt();
    _ = s_kernel.createThread(.{
        .name = "Worker Thread",
        .entry = &workThreadEntry,
        .priority = 15,
        .stack = &s_work_thread_stack,
    }) catch ns_nmi_halt();

    _ = s_kernel.start() catch ns_nmi_halt();
    Port.startFirstThread();
}

export const g_ra8_ns_vector_table: [16]?*const anyopaque linksection(".ns_vectors") = .{
    @ptrCast(&g_ra8_ls_ns_stack_top),
    @ptrCast(&ns_reset_handler),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    null,
    null,
    null,
    @ptrCast(&Port.svcHandler),
    @ptrCast(&ns_nmi_halt),
    null,
    @ptrCast(&Port.pendsvHandler),
    @ptrCast(&Port.systickHandler),
};
