//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_fault_m85: CPU0 RMOD fault-isolation verification (`RA8FW-1621`).

const std = @import("std");
const rtos = @import("fw_rtos");

pub const panic = std.debug.no_panic;

pub const baud: u32 = 115_200;
pub const pass_ticks: u32 = 10;
pub const tick_limit: u32 = 1000;
pub const pass_line = std.fmt.comptimePrint("mod_fault_m85: module faulted, manager ran {d} more ticks PASS\r\n", .{pass_ticks});
pub const fail_line = "mod_fault_m85: FAIL\r\n";

pub const stack_bytes = 2048;
pub const module_ram_bytes = 16 * 1024;

const cfg = rtos.KernelConfig{ .max_threads = 8, .max_modules = 2, .tick_hz = 1000 };
const Kernel = rtos.Kernel(cfg);
const Mgr = rtos.ModuleManager(cfg);
const Port = rtos.Armv8mPort(cfg);
const Binding = rtos.module.ModulePortBinding(cfg);

var kernel: Kernel = undefined;
var mgr: Mgr = undefined;
var loaded_mid: rtos.ModuleId = 0xFF;

var stack: [stack_bytes]u8 align(8) = undefined;
var module_ram: [module_ram_bytes]u8 align(32) = undefined;

var faults: u32 = 0;
var own_module: bool = false;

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

fn faulted(mid: rtos.ModuleId, _: rtos.ThreadId, _: *const rtos.module_loader.FaultInfo) void {
    @atomicStore(bool, &own_module, mid == loaded_mid, .seq_cst);
    _ = @atomicRmw(u32, &faults, .Add, 1, .seq_cst);
}

fn loadAndStart() bool {
    mgr.fault_callback = &faulted;
    const blob = moduleSlice(&g_ra8_ls_txm_module_start);
    loaded_mid = mgr.loadModuleInPlace(
        blob,
        @intFromPtr(&g_ra8_ls_txm_module_start),
        &module_ram,
        @intFromPtr(&module_ram),
        rtos.grant.Capabilities.all_standard,
        true,
    ) catch return false;
    return true;
}

fn outlivedFault() bool {
    var ticks: u32 = 0;
    while (ticks < tick_limit) : (ticks += 1) {
        if (@atomicLoad(u32, &faults, .seq_cst) != 0) break;
        kernel.sleep(1) catch {};
    } else return false;
    var after: u32 = 0;
    while (after < pass_ticks) : (after += 1) kernel.sleep(1) catch {};
    return @atomicLoad(bool, &own_module, .seq_cst);
}

fn manager(_: usize) void {
    say(if (loadAndStart() and outlivedFault()) pass_line else fail_line);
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
