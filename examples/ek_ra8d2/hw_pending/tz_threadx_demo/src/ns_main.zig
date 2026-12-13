// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Non-Secure main entry point: launches ThreadX and demo worker threads.

const k_ra8_ok: u16 = 0;
const k_ns_scb_vtor_addr: usize = 0xE000ED08;

const k_ns_ui_thread_stack_size: usize = 2048;
const k_ns_work_thread_stack_size: usize = 2048;
const k_ns_ui_heartbeat_iters: u32 = 50;
const k_ns_work_heartbeat_iters: u32 = 10;
const k_ns_ui_sleep_ticks: u32 = 20;
const k_ns_work_sleep_ticks: u32 = 100;

const TX_AUTO_START: u32 = 1;
const TX_NO_TIME_SLICE: u32 = 0;

const TX_THREAD = extern struct { raw: [44]u32 = @splat(0) };

comptime {
    if (@sizeOf(TX_THREAD) != 176) @compileError("TX_THREAD size");
}

extern var g_ra8_ls_ns_bss_start: u32;
extern var g_ra8_ls_ns_bss_end: u32;
extern var g_ra8_ls_ns_stack_top: u32;
extern var g_ra8_ls_ns_run_start: u32;
extern var g_ra8_threadx_systick_ready: u32;

extern fn PendSV_Handler() callconv(.c) void;
extern fn _tx_timer_interrupt() callconv(.c) void;
extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_sleep(timer_ticks: u32) callconv(.c) u32;
extern fn _txe_thread_create(
    thread: *TX_THREAD,
    name: [*]const u8,
    entry: *const fn (u32) callconv(.c) void,
    input: u32,
    stack_start: *anyopaque,
    stack_size: u32,
    prio: u32,
    preempt: u32,
    time_slice: u32,
    auto_start: u32,
    cb_size: u32,
) callconv(.c) u32;

extern fn ra8_nsc_log_emit(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) u16;
extern fn ra8_nsc_periph_init() callconv(.c) u16;

var s_ui_thread: TX_THREAD linksection(".ns_bss") = undefined;
var s_work_thread: TX_THREAD linksection(".ns_bss") = undefined;
var s_ui_thread_stack: [k_ns_ui_thread_stack_size]u8 align(8) linksection(".ns_bss") = undefined;
var s_work_thread_stack: [k_ns_work_thread_stack_size]u8 align(8) linksection(".ns_bss") = undefined;

export fn ns_systick_handler() linksection(".ns_text") callconv(.c) void {
    const ready: *const volatile u32 = &g_ra8_threadx_systick_ready;
    if (ready.* != 0) _tx_timer_interrupt();
}

export fn ns_nmi_halt() linksection(".ns_text") callconv(.c) noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn uiThreadEntry(_: u32) linksection(".ns_text") callconv(.c) void {
    _ = ra8_nsc_log_emit("UI", "UI thread started -- Simulating screen/event loop");
    var count: u32 = 0;
    while (true) {
        count +%= 1;
        if ((count % k_ns_ui_heartbeat_iters) == 0) {
            _ = ra8_nsc_log_emit("UI", "UI Loop: Refreshing screen layout...");
        }
        _ = _tx_thread_sleep(k_ns_ui_sleep_ticks);
    }
}

fn workThreadEntry(_: u32) linksection(".ns_text") callconv(.c) void {
    _ = ra8_nsc_log_emit("WORK", "Worker thread started -- Processing background tasks");
    var count: u32 = 0;
    while (true) {
        count +%= 1;
        if ((count % k_ns_work_heartbeat_iters) == 0) {
            _ = ra8_nsc_log_emit("WORK", "Worker Loop: Reading battery & sensor state via NSC veneers");
        }
        _ = _tx_thread_sleep(k_ns_work_sleep_ticks);
    }
}

pub export fn tx_application_define(_: ?*anyopaque) linksection(".ns_text") callconv(.c) void {
    _ = _txe_thread_create(&s_ui_thread, "UI Thread", uiThreadEntry, 0, &s_ui_thread_stack, @intCast(s_ui_thread_stack.len), 10, 10, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TX_THREAD));
    _ = _txe_thread_create(&s_work_thread, "Worker Thread", workThreadEntry, 0, &s_work_thread_stack, @intCast(s_work_thread_stack.len), 15, 15, TX_NO_TIME_SLICE, TX_AUTO_START, @sizeOf(TX_THREAD));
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
    _tx_initialize_kernel_enter();
    ns_nmi_halt();
}

export const g_ra8_ns_vector_table: [16]?*const anyopaque align(8) linksection(".ns_vectors") = .{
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
    @ptrCast(&ns_nmi_halt),
    @ptrCast(&ns_nmi_halt),
    null,
    @ptrCast(&PendSV_Handler),
    @ptrCast(&ns_systick_handler),
};
