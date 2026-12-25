//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_manager_m85: CPU0 RMOD Module Manager (`fw_rtos`, `RA8FW-1621`).

const std = @import("std");
const rtos = @import("fw_rtos");

pub const panic = std.debug.no_panic;

pub const baud: u32 = 115_200;
pub const pass_runs: u32 = 10;
pub const tick_limit: u32 = 1000;
pub const pass_line = std.fmt.comptimePrint("mod_manager_m85: module ran {d} times PASS\r\n", .{pass_runs});
pub const fail_line = "mod_manager_m85: FAIL\r\n";

pub const stack_bytes = 2048;
pub const module_ram_bytes = 16 * 1024;

const cfg = rtos.KernelConfig{ .max_threads = 8, .max_modules = 2, .tick_hz = 1000 };
const Kernel = rtos.Kernel(cfg);
const Mgr = rtos.ModuleManager(cfg);
const Port = rtos.Armv8mPort(cfg);
const Binding = rtos.module.ModulePortBinding(cfg);

var kernel: Kernel = undefined;
var mgr: Mgr = undefined;
var mod_id: ?rtos.ModuleId = null;

var stack: [stack_bytes]u8 align(8) = undefined;
var module_ram: [module_ram_bytes]u8 align(32) = undefined;

extern const g_ra8_ls_txm_module_start: u8;

extern fn ra8_cgc_init() u16;
extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) callconv(.c) u16;
extern fn ra8_board_uart_console_init(baud: u32) u16;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16;
extern fn ra8_board_uart_console_flush() u16;

fn say(line: []const u8) void {
    _ = ra8_board_uart_console_write(line.ptr, line.len);
    _ = ra8_board_uart_console_flush();
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

fn moduleSlice(base: *const anyopaque) []const u8 {
    const ptr: [*]const u8 = @ptrCast(base);
    const hdr_size = @sizeOf(rtos.module.ModuleHeader);
    const hdr = std.mem.bytesToValue(rtos.module.ModuleHeader, ptr[0..hdr_size]);
    const reloc_bytes = std.math.mul(usize, @as(usize, hdr.reloc_count), @sizeOf(rtos.module.RelocEntry)) catch return ptr[0..hdr_size];
    const with_relocs = std.math.add(usize, hdr_size, reloc_bytes) catch return ptr[0..hdr_size];
    const with_code = std.math.add(usize, with_relocs, @as(usize, hdr.code_size)) catch return ptr[0..hdr_size];
    const total = std.math.add(usize, with_code, @as(usize, hdr.data_size)) catch return ptr[0..hdr_size];
    return ptr[0..total];
}

fn loadAndStart() bool {
    const blob = moduleSlice(&g_ra8_ls_txm_module_start);
    mod_id = mgr.loadModuleInPlace(
        blob,
        @intFromPtr(&g_ra8_ls_txm_module_start),
        &module_ram,
        @intFromPtr(&module_ram),
        rtos.grant.Capabilities.all_standard,
        true,
    ) catch return false;
    return true;
}

fn startRunCount() u64 {
    const mid = mod_id orelse return 0;
    const tid = mgr.modules[mid].entry_thread;
    const tcb = kernel.tcbConst(tid) catch return 0;
    return tcb.dispatch_count;
}

fn waitRuns() bool {
    var ticks: u32 = 0;
    while (ticks < tick_limit) : (ticks += 1) {
        if (startRunCount() >= pass_runs) return true;
        kernel.sleep(1) catch {};
    }
    return false;
}

fn manager(_: usize) void {
    say(if (loadAndStart() and waitRuns()) pass_line else fail_line);
    while (true) kernel.sleep(tick_limit) catch {};
}

pub fn main() void {
    if (ra8_cgc_init() != 0) park();
    var cpu_hz: u32 = 1_000_000_000;
    if (ra8_cgc_get_clock_hz(0, &cpu_hz) != 0 or cpu_hz == 0) cpu_hz = 1_000_000_000;
    _ = ra8_board_uart_console_init(baud);

    Port.exportHandlers();
    Port.exportModuleFaultHandlers();
    kernel.initInPlace();
    mgr = Mgr.init(&kernel, null);
    Binding.bind(&mgr);

    _ = kernel.createThread(.{
        .name = "module manager",
        .entry = &manager,
        .priority = rtos.config.prio_high,
        .stack = &stack,
        .auto_start = true,
    }) catch {
        say(fail_line);
        park();
    };
    Port.initLowLevel(cpu_hz, cfg.tick_hz) catch park();
    _ = kernel.start() catch park();
    Port.startFirstThread();
}
