//! Non-Secure main entry point: launches ThreadX, watchdog supervisor, and reader workers.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const lp_opts = @import("lp_options");
const t = @import("er_types");
const reader = @import("ns_reader");

extern var g_ra8_ls_ns_bss_start: u32;
extern const g_ra8_ls_ns_bss_end: u32;
extern const g_ra8_ls_ns_stack_top: u8;
extern const g_ra8_ls_ns_run_start: u8;
extern const g_ra8_ls_ns_data_load_start: u32;
extern var g_ra8_ls_ns_data_start: u32;
extern const g_ra8_ls_ns_data_end: u32;

extern fn PendSV_Handler() callconv(.c) void;
extern fn _tx_timer_interrupt() callconv(.c) void;
extern var g_ra8_threadx_systick_ready: u32;

extern fn _tx_initialize_kernel_enter() callconv(.c) void;
extern fn _tx_thread_create(
    thread_ptr: *anyopaque,
    name: [*:0]const u8,
    entry: *const fn (c_ulong) callconv(.c) void,
    input: c_ulong,
    stack_start: *anyopaque,
    stack_size: c_ulong,
    prio: u32,
    preempt_threshold: u32,
    time_slice: c_ulong,
    auto_start: u32,
) callconv(.c) u32;
extern fn _tx_thread_sleep(ticks: c_ulong) callconv(.c) u32;

extern fn ra8_nsc_periph_init() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_wdt_start() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_wdt_refresh() callconv(.c) t.ra8_err_t;

const WdtSupCfg = extern struct {
    stack: *anyopaque,
    stack_size_bytes: u32,
    priority: u32,
    refresh_period_ms: u32,
};

extern fn ra8_wdt_supervisor_init(cfg: *const WdtSupCfg) callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_set_refresh_hook(cb: *const fn () callconv(.c) void) callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_register_thread(name: [*:0]const u8, deadline_ms: u32, out_handle: *u8) callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_start() callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_checkin(handle: u8) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_ns_setup(fb_base: u32) callconv(.c) void;

const k_ns_scb_vtor_addr: usize = 0xE000_ED08;
const k_ns_ui_thread_stack_size: usize = 16384;
const k_ns_sys_thread_stack_size: usize = 16384;
const k_ns_ui_heartbeat_frames: u32 = 60;
const k_ns_sys_heartbeat_iters: u32 = 10;
const k_ns_ui_frame_ticks: c_ulong = 16;
const k_ns_sys_poll_ticks: c_ulong = 100;
const k_ns_ui_priority: u32 = 10;
const k_ns_sys_priority: u32 = 15;
const k_ns_wdt_sup_stack_size: usize = 1024;
const k_ns_wdt_ui_deadline_ms: u32 = 500;
const k_ns_wdt_sys_deadline_ms: u32 = 1000;
const k_ns_wdt_refresh_ms: u32 = 50;
const k_ns_wdt_sup_priority: u32 = 14;
const k_ra8_wdt_sup_handle_invalid: u8 = 0xFF;

const k_tx_no_time_slice: c_ulong = 0;
const k_tx_auto_start: u32 = 1;
const k_tx_success: u32 = 0;

pub export var g_ns_ui_frames: u32 = 0;
pub export var g_ns_sys_ticks: u32 = 0;

var s_ui_thread: [256]u8 align(8) = undefined;
var s_sys_thread: [256]u8 align(8) = undefined;
var s_ui_thread_stack: [k_ns_ui_thread_stack_size]u8 align(8) = undefined;
var s_sys_thread_stack: [k_ns_sys_thread_stack_size]u8 align(8) = undefined;
var s_sup_stack: [k_ns_wdt_sup_stack_size]u8 align(8) = undefined;
var s_ui_wdt_handle: u8 = k_ra8_wdt_sup_handle_invalid;
var s_sys_wdt_handle: u8 = k_ra8_wdt_sup_handle_invalid;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn nsWdtRefresh() callconv(.c) void {
    const g = @import("er_nsc_guard").enter();
    _ = ra8_nsc_wdt_refresh();
    @import("er_nsc_guard").exit(g);
}

fn uiThreadEntry(_: c_ulong) callconv(.c) void {
    reader.nsLogEmit("UI", "UI thread started");
    reader.nsPanelSetup();
    reader.nsBacklightSetup(reader.nsNowMs());
    reader.nsTouchSetup();
    reader.nsReaderSetup();
    reader.nsRenderPage();
    er_lowpower_ns_setup(reader.nsFramebufferAddr());

    var frame: u32 = 0;
    var prev_sw1: bool = false;
    var prev_sw2: bool = false;
    while (true) {
        frame +%= 1;
        @as(*volatile u32, @volatileCast(&g_ns_ui_frames)).* = frame;

        var sw1_edge: bool = false;
        var sw2_edge: bool = false;
        var sw1_down: bool = false;
        var sw2_down: bool = false;
        reader.nsBacklightTick(&prev_sw1, &prev_sw2, &sw1_edge, &sw2_edge, &sw1_down, &sw2_down);

        var ui_activity = sw1_edge or sw2_edge;
        const now_ms = reader.nsNowMs();
        reader.nsTickZoom(now_ms);
        reader.nsPollTouch(now_ms, &ui_activity);
        reader.nsHandleLpStep(sw1_edge, sw1_down, sw2_down, &prev_sw1, &prev_sw2, ui_activity);

        _ = ra8_wdt_supervisor_checkin(s_ui_wdt_handle);
        if ((frame % k_ns_ui_heartbeat_frames) == 0) {
            reader.nsLogEmit("UI", "UI loop: frame heartbeat");
        }
        _ = _tx_thread_sleep(k_ns_ui_frame_ticks);
    }
}

fn sysThreadEntry(_: c_ulong) callconv(.c) void {
    reader.nsLogEmit("SYS", "System thread started (storage + supervisor)");
    reader.nsSysMountAndOpenSd();

    var tick: u32 = 0;
    var screen_off_lp_latched: bool = false;
    while (true) {
        tick +%= 1;
        @as(*volatile u32, @volatileCast(&g_ns_sys_ticks)).* = tick;
        _ = ra8_wdt_supervisor_checkin(s_sys_wdt_handle);
        if ((tick % k_ns_sys_heartbeat_iters) == 0) {
            reader.nsLogEmit("SYS", "System heartbeat: supervisor loop");
        }
        reader.nsSysIdleStep(&screen_off_lp_latched);
        _ = _tx_thread_sleep(k_ns_sys_poll_ticks);
    }
}

fn wdtSetup() void {
    const g = @import("er_nsc_guard").enter();
    const wdt_err = ra8_nsc_wdt_start();
    @import("er_nsc_guard").exit(g);
    if (wdt_err != t.k_ra8_ok) panicHalt();

    const sup_cfg: WdtSupCfg = .{
        .stack = @as(*anyopaque, @ptrCast(&s_sup_stack)),
        .stack_size_bytes = @as(u32, k_ns_wdt_sup_stack_size),
        .priority = k_ns_wdt_sup_priority,
        .refresh_period_ms = k_ns_wdt_refresh_ms,
    };
    if (ra8_wdt_supervisor_init(&sup_cfg) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_set_refresh_hook(nsWdtRefresh) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_register_thread("ui", k_ns_wdt_ui_deadline_ms, &s_ui_wdt_handle) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_register_thread("sys", k_ns_wdt_sys_deadline_ms, &s_sys_wdt_handle) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_start() != t.k_ra8_ok) panicHalt();
}

pub export fn tx_application_define(_: ?*anyopaque) callconv(.c) void {
    wdtSetup();
    if (_tx_thread_create(&s_ui_thread, "UI Thread", uiThreadEntry, 0, &s_ui_thread_stack, k_ns_ui_thread_stack_size, k_ns_ui_priority, k_ns_ui_priority, k_tx_no_time_slice, k_tx_auto_start) != k_tx_success) {
        panicHalt();
    }
    if (_tx_thread_create(&s_sys_thread, "System Thread", sysThreadEntry, 0, &s_sys_thread_stack, k_ns_sys_thread_stack_size, k_ns_sys_priority, k_ns_sys_priority, k_tx_no_time_slice, k_tx_auto_start) != k_tx_success) {
        panicHalt();
    }
}

pub export fn ns_reset_handler() callconv(.c) noreturn {
    if (lp_opts.ns_xip) {
        var off: usize = 0;
        const dst_base = @intFromPtr(&g_ra8_ls_ns_data_start);
        const dst_end = @intFromPtr(&g_ra8_ls_ns_data_end);
        const src_base = @intFromPtr(&g_ra8_ls_ns_data_load_start);
        while (dst_base + off < dst_end) : (off += 4) {
            const dst: *volatile u32 = @ptrFromInt(dst_base + off);
            const src: *const volatile u32 = @ptrFromInt(src_base + off);
            dst.* = src.*;
        }
    }

    var addr = @intFromPtr(&g_ra8_ls_ns_bss_start);
    const bss_end = @intFromPtr(&g_ra8_ls_ns_bss_end);
    while (addr < bss_end) : (addr += 4) {
        const p: *volatile u32 = @ptrFromInt(addr);
        p.* = 0;
    }

    const vtor: *volatile u32 = @ptrFromInt(k_ns_scb_vtor_addr);
    vtor.* = @truncate(@intFromPtr(&g_ra8_ls_ns_run_start));

    if (ra8_nsc_periph_init() != t.k_ra8_ok) panicHalt();
    reader.nsLogEmit("BOOT", "ra8d2-ereader: Non-Secure world online");
    _tx_initialize_kernel_enter();
    panicHalt();
}

fn nmiHalt() callconv(.c) noreturn {
    panicHalt();
}

fn sysTickHandler() callconv(.c) void {
    if (@as(*volatile u32, @volatileCast(&g_ra8_threadx_systick_ready)).* != 0) {
        _tx_timer_interrupt();
    }
}

pub export const g_ra8_ns_vector_table: [16]?*const anyopaque linksection(".ns_vectors") = .{
    &g_ra8_ls_ns_stack_top,
    &ns_reset_handler,
    &nmiHalt,
    &nmiHalt,
    &nmiHalt,
    &nmiHalt,
    &nmiHalt,
    &nmiHalt,
    null,
    null,
    null,
    &nmiHalt,
    &nmiHalt,
    null,
    &PendSV_Handler,
    &sysTickHandler,
};
