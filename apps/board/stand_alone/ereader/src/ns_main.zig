//! Non-Secure main entry point: launches `ra8_zig_rtos`, watchdog supervisor, and reader workers.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const lp_opts = @import("lp_options");
const t = @import("er_types");
const reader = @import("ns_reader");
const rtos = @import("ra8_zig_rtos");

extern var g_ra8_ls_ns_bss_start: u32;
extern const g_ra8_ls_ns_bss_end: u32;
extern const g_ra8_ls_ns_stack_top: u8;
extern const g_ra8_ls_ns_run_start: u8;
extern const g_ra8_ls_ns_data_load_start: u32;
extern var g_ra8_ls_ns_data_start: u32;
extern const g_ra8_ls_ns_data_end: u32;

extern fn ra8_nsc_periph_init() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_wdt_start() callconv(.c) t.ra8_err_t;
extern fn ra8_nsc_wdt_refresh() callconv(.c) t.ra8_err_t;

const WdtSupCfg = extern struct {
    stack: *anyopaque,
    stack_size_bytes: u32,
    priority: u32,
    refresh_period_ms: u32,
    refresh: ?*const fn () callconv(.c) void = null,
};

extern fn ra8_wdt_supervisor_init(cfg: *const WdtSupCfg) callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_set_refresh_hook(cb: *const fn () callconv(.c) void) callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_register_thread(name: [*:0]const u8, deadline_ms: u32, out_handle: *u8) callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_start() callconv(.c) t.ra8_err_t;
extern fn ra8_wdt_supervisor_checkin(handle: u8) callconv(.c) t.ra8_err_t;
extern fn er_lowpower_ns_setup(fb_base: u32) callconv(.c) void;

const k_ns_scb_vtor_addr: usize = 0xE000_ED08;
const k_ns_cpuclk_hz: u32 = 1_000_000_000;
const k_ns_ui_thread_stack_size: usize = 16384;
const k_ns_sys_thread_stack_size: usize = 16384;
const k_ns_ui_heartbeat_frames: u32 = 60;
const k_ns_sys_heartbeat_iters: u32 = 10;
const k_ns_ui_frame_ticks: u32 = 16;
const k_ns_sys_poll_ticks: u32 = 100;
const k_ns_ui_priority: rtos.Priority = 10;
const k_ns_sys_priority: rtos.Priority = 15;
const k_ns_wdt_sup_stack_size: usize = 1024;
const k_ns_wdt_ui_deadline_ms: u32 = 500;
const k_ns_wdt_sys_deadline_ms: u32 = 1000;
const k_ns_wdt_refresh_ms: u32 = 50;
const k_ns_wdt_sup_priority: u32 = 14;
const k_ra8_wdt_sup_handle_invalid: u8 = 0xFF;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 4,
    .max_timers = 2,
    .timer_wheel_slots = 4,
    .max_mutexes = 4,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);
const FwOs = rtos.FwOsRuntime(rtos_cfg);

comptime {
    Port.exportHandlers();
    FwOs.exportCSymbols();
}

pub export var g_ns_ui_frames: u32 = 0;
pub export var g_ns_sys_ticks: u32 = 0;

var s_kernel: Kernel = undefined;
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

fn uiThreadEntry(_: usize) void {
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
        s_kernel.sleep(k_ns_ui_frame_ticks) catch {};
    }
}

fn sysThreadEntry(_: usize) void {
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
        s_kernel.sleep(k_ns_sys_poll_ticks) catch {};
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
        .refresh = nsWdtRefresh,
    };
    if (ra8_wdt_supervisor_init(&sup_cfg) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_set_refresh_hook(nsWdtRefresh) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_register_thread("ui", k_ns_wdt_ui_deadline_ms, &s_ui_wdt_handle) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_register_thread("sys", k_ns_wdt_sys_deadline_ms, &s_sys_wdt_handle) != t.k_ra8_ok) panicHalt();
    if (ra8_wdt_supervisor_start() != t.k_ra8_ok) panicHalt();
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

    s_kernel.initInPlace();
    Port.bind(&s_kernel);
    FwOs.bind(&s_kernel);
    Port.initLowLevel(k_ns_cpuclk_hz, rtos_cfg.tick_hz) catch panicHalt();

    wdtSetup();
    _ = s_kernel.createThread(.{
        .name = "UI Thread",
        .entry = &uiThreadEntry,
        .priority = k_ns_ui_priority,
        .stack = &s_ui_thread_stack,
        .use_fp = true,
    }) catch panicHalt();
    _ = s_kernel.createThread(.{
        .name = "System Thread",
        .entry = &sysThreadEntry,
        .priority = k_ns_sys_priority,
        .stack = &s_sys_thread_stack,
        .use_fp = true,
    }) catch panicHalt();

    _ = s_kernel.start() catch panicHalt();
    Port.startFirstThread();
}

fn nmiHalt() callconv(.c) noreturn {
    panicHalt();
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
    &Port.svcHandler,
    &nmiHalt,
    null,
    &Port.pendsvHandler,
    &Port.systickHandler,
};
