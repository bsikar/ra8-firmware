//! WDT supervisor abstraction HIL demo for EK-RA8D2 on `fw_rtos`.

const rtos = @import("fw_rtos");
const hal = @import("ra8_hal");
const wdt_sup = @import("fw_wdt_supervisor");
const board = @import("ra8_board");

const ok: u32 = 0;
const ra8_wdt_timeout_16384: u8 = 3;
const ra8_wdt_clkdiv_8192: u8 = 8;
const ra8_wdt_window_start_100: u8 = 3;
const ra8_wdt_window_end_0: u8 = 3;
const ra8_wdt_on_expiry_nmi: u8 = 0;
const ra8_wdt_sleep_stop_count: u8 = 1;
const dbgstop_wdt0_mask: u32 = 1 << 1;

const stack_bytes: u32 = 1024;
const priority_val: rtos.Priority = 5;
const sup_fw_os_priority: u32 = 2;
const worker_a_period_ms: u32 = 100;
const worker_b_period_ms: u32 = 250;
const worker_a_deadline_ms: u32 = 500;
const worker_b_deadline_ms: u32 = 750;
const sup_period_ms: u32 = 50;

const step_start: u32 = 0;
const step_wdt_init: u32 = 1;
const step_supervisor_init: u32 = 2;
const step_worker_a_reg: u32 = 3;
const step_worker_b_reg: u32 = 4;
const step_supervisor_started: u32 = 5;
const err_none: u32 = 0xFFFFFFFF;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 6,
    .max_timers = 4,
    .timer_wheel_slots = 8,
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
}

var s_sup_entry: ?*const fn () void = null;
fn supEntryTrampoline(_: ?*anyopaque) void {
    if (s_sup_entry) |f| f();
}
fn rtosMutexInit(m: *anyopaque, inherit: bool) u16 {
    return @intCast(FwOs.mutexInit(@ptrCast(@alignCast(m)), inherit));
}
fn rtosMutexDeinit(m: *anyopaque) u16 {
    return @intCast(FwOs.mutexDeinit(@ptrCast(@alignCast(m))));
}
fn rtosMutexLock(m: *anyopaque, timeout_ms: u32) u16 {
    return @intCast(FwOs.mutexLock(@ptrCast(@alignCast(m)), timeout_ms));
}
fn rtosMutexUnlock(m: *anyopaque) u16 {
    return @intCast(FwOs.mutexUnlock(@ptrCast(@alignCast(m))));
}
fn rtosThreadCreate(t: *anyopaque, entry: *const fn () void, stack: []u8, priority: u32) u16 {
    s_sup_entry = entry;
    const tcfg: rtos.fw_os_rtos.ThreadCfgC = .{
        .name = "wdt_sup",
        .entry = &supEntryTrampoline,
        .arg = null,
        .stack = stack.ptr,
        .stack_bytes = stack.len,
        .priority = priority,
    };
    return @intCast(FwOs.threadCreate(@ptrCast(@alignCast(t)), &tcfg));
}
fn rtosThreadDelete(t: *anyopaque) u16 {
    return @intCast(FwOs.threadDelete(@ptrCast(@alignCast(t))));
}
fn rtosThreadSleepMs(ms: u32) void {
    FwOs.threadSleepMs(ms);
}
fn rtosUptimeMs() u32 {
    return FwOs.uptimeMs();
}

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const WdtCfg = extern struct { timeout: u8 = 0, clock_div: u8 = 0, window_start: u8 = 0, window_end: u8 = 0, on_expiry: u8 = 0, stop_in_sleep: u8 = 0 };
fn refreshWdt() void {
    ra8_wdt_refresh_deferred();
}

const ra8_wdt_init = hal.abi.ra8_wdt_init;
const ra8_wdt_refresh_deferred = hal.abi.ra8_wdt_refresh_deferred;

var kernel: Kernel = undefined;
var thread_a_stack: [stack_bytes]u8 align(8) = undefined;
var thread_b_stack: [stack_bytes]u8 align(8) = undefined;
var sup_stack: [stack_bytes]u8 align(8) = undefined;
var handle_a: u8 = 0;
var handle_b: u8 = 0;

pub export var g_wdt_supervisor_demo_tick: u32 = 0;
pub export var g_wdt_supervisor_demo_step: u32 = step_start;
pub export var g_wdt_supervisor_demo_last_err: u32 = err_none;

fn halt() noreturn {
    while (true) asm volatile ("wfi");
}

fn bringUp() void {
    const dbgstopcr: *volatile u32 = @ptrFromInt(hal.regs.dlm.ra8_cpu_dbg_dbgstopcr_addr);
    dbgstopcr.* &= ~dbgstop_wdt0_mask;

    const wdt_cfg: WdtCfg = .{
        .timeout = ra8_wdt_timeout_16384,
        .clock_div = ra8_wdt_clkdiv_8192,
        .window_start = ra8_wdt_window_start_100,
        .window_end = ra8_wdt_window_end_0,
        .on_expiry = ra8_wdt_on_expiry_nmi,
        .stop_in_sleep = ra8_wdt_sleep_stop_count,
    };
    const err_val: *volatile u32 = &g_wdt_supervisor_demo_last_err;
    const step: *volatile u32 = &g_wdt_supervisor_demo_step;

    const err = ra8_wdt_init(&wdt_cfg);
    err_val.* = err;
    if (err != ok) halt();
    step.* = step_wdt_init;

    wdt_sup.setRtosHooks(.{
        .mutex_init = rtosMutexInit,
        .mutex_deinit = rtosMutexDeinit,
        .mutex_lock = rtosMutexLock,
        .mutex_unlock = rtosMutexUnlock,
        .thread_create = rtosThreadCreate,
        .thread_delete = rtosThreadDelete,
        .thread_sleep_ms = rtosThreadSleepMs,
        .uptime_ms = rtosUptimeMs,
    });
    const sup_cfg: wdt_sup.Cfg = .{
        .stack = &sup_stack,
        .priority = sup_fw_os_priority,
        .refresh_period_ms = sup_period_ms,
        .refresh = refreshWdt,
    };
    wdt_sup.init(sup_cfg) catch {
        err_val.* = 1;
        halt();
    };
    err_val.* = ok;
    step.* = step_supervisor_init;

    handle_a = wdt_sup.registerThread("worker_a", worker_a_deadline_ms) catch {
        err_val.* = 1;
        halt();
    };
    err_val.* = ok;
    step.* = step_worker_a_reg;

    handle_b = wdt_sup.registerThread("worker_b", worker_b_deadline_ms) catch {
        err_val.* = 1;
        halt();
    };
    err_val.* = ok;
    step.* = step_worker_b_reg;

    wdt_sup.start() catch {
        err_val.* = 1;
        halt();
    };
    err_val.* = ok;
    step.* = step_supervisor_started;
}

fn workerA(_: usize) void {
    bringUp();
    const tick: *volatile u32 = &g_wdt_supervisor_demo_tick;
    const err_val: *volatile u32 = &g_wdt_supervisor_demo_last_err;
    while (true) {
        if (wdt_sup.checkin(handle_a)) |_| {
            tick.* += 1;
        } else |_| {
            err_val.* +%= 1;
        }
        kernel.sleep(worker_a_period_ms) catch {
            err_val.* +%= 1;
        };
    }
}

fn workerB(_: usize) void {
    const err_val: *volatile u32 = &g_wdt_supervisor_demo_last_err;
    kernel.sleep(worker_b_period_ms) catch {
        err_val.* +%= 1;
    };
    while (true) {
        wdt_sup.checkin(handle_b) catch {
            err_val.* +%= 1;
        };
        kernel.sleep(worker_b_period_ms) catch {
            err_val.* +%= 1;
        };
    }
}

pub fn main() void {
    const bcfg: BringupCfg = .{};
    var bout: BringupOut = .{};
    if (board.bringup.run(@ptrCast(@alignCast(&bcfg)), @ptrCast(@alignCast(&bout))) != ok) halt();

    kernel.initInPlace();
    Port.bind(&kernel);
    FwOs.bind(&kernel);
    Port.initLowLevel(bout.cpuclk0_hz, rtos_cfg.tick_hz) catch halt();
    _ = kernel.createThread(.{ .name = "wdt_sup_a", .entry = &workerA, .priority = priority_val, .stack = &thread_a_stack }) catch halt();
    _ = kernel.createThread(.{ .name = "wdt_sup_b", .entry = &workerB, .priority = priority_val, .stack = &thread_b_stack }) catch halt();
    _ = kernel.start() catch halt();
    Port.startFirstThread();
}
