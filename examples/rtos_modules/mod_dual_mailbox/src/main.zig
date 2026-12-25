//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_dual_mailbox, M85 half (`fw_rtos`, `RA8FW-1621`).

const std = @import("std");
const rtos = @import("fw_rtos");
const shared = @import("shared.zig");
const service = @import("service.zig");
const pump = @import("pump.zig");

pub const panic = std.debug.no_panic;

pub const baud: u32 = 115_200;
pub const tick_limit: u32 = 2000;
pub const modules_line = std.fmt.comptimePrint("mod_dual_mailbox: modules ran {d} times on both cores PASS\r\n", .{shared.pass_runs});
pub const pass_line = std.fmt.comptimePrint("mod_dual_mailbox: {d} requests crossed the mailbox PASS\r\n", .{shared.pass_calls});
pub const fault_line = "mod_dual_mailbox: CPU1 module faulted, M85 ran on PASS\r\n";
pub const fail_line = "mod_dual_mailbox: FAIL\r\n";
pub const cpu1_fail_line = "mod_dual_mailbox: FAIL cpu1\r\n";

pub const stack_bytes = 2048;
pub const module_ram_bytes = 16 * 1024;
const ok: c_int = 0;

const cfg = rtos.KernelConfig{ .max_threads = 8, .max_modules = 2, .tick_hz = 1000 };
const Kernel = rtos.Kernel(cfg);
const Mgr = rtos.ModuleManager(cfg);
const Port = rtos.Armv8mPort(cfg);
const Binding = rtos.module.ModulePortBinding(cfg);
const Pool = rtos.module.IpcQueuePool(8, service.message_bytes, service.queue_depth);

var kernel: Kernel = undefined;
var mgr: Mgr = undefined;
var ipc_pool = Pool.init();
var mod_id: ?rtos.ModuleId = null;

var stack: [stack_bytes]u8 align(8) = undefined;
var module_ram: [module_ram_bytes]u8 align(32) = undefined;

extern const g_ra8_ls_txm_module_start: u8;
extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

extern fn ra8_cgc_init() u16;
extern fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) callconv(.c) u16;
extern fn ra8_board_uart_console_init(baud: u32) u16;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16;
extern fn ra8_board_uart_console_flush() u16;
extern fn ra8_cpu1_release(mram_start: *const anyopaque, stack_top: *const anyopaque) u16;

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

var attached: [2]usize = .{ 0, 0 };
var reports: u32 = 0;
var mismatches: u32 = 0;
var module_failed: bool = false;
var gone: bool = false;

fn onAppRequest(_: u8, request: u32, param_1: u32, param_2: u32, _: u32) i32 {
    switch (request) {
        service.Report.base + service.Report.attach => {
            if (param_1 == 0 or param_2 == 0) {
                _ = @atomicRmw(u32, &mismatches, .Add, 1, .release);
            } else {
                attached[1] = param_2;
                @atomicStore(usize, &attached[0], param_1, .release);
            }
        },
        service.Report.base + service.Report.value => {
            const step = @atomicLoad(u32, &reports, .monotonic);
            if (step != param_2 or param_1 != service.sumFor(param_2)) _ = @atomicRmw(u32, &mismatches, .Add, 1, .release);
            @atomicStore(u32, &reports, step + 1, .release);
        },
        service.Report.base + service.Report.failed => @atomicStore(bool, &module_failed, true, .release),
        service.Report.base + service.Report.gone => @atomicStore(bool, &gone, true, .release),
        else => _ = @atomicRmw(u32, &mismatches, .Add, 1, .release),
    }
    return 0;
}

fn pumpOnce(block: *volatile shared.Block) void {
    const up = @atomicLoad(usize, &attached[0], .acquire);
    const down_raw = attached[1];
    if (up == 0 or down_raw == 0) return;
    const down: *anyopaque = @ptrFromInt(down_raw);
    while (pump.send(&ipc_pool, @ptrFromInt(up), &block.request) or pump.take(&ipc_pool, &block.reply, down)) {}
}

fn m85Runs() u32 {
    const mid = mod_id orelse return 0;
    const tid = mgr.modules[mid].entry_thread;
    const tcb = kernel.tcbConst(tid) catch return 0;
    return @truncate(tcb.dispatch_count);
}

fn modulesRan(block: *volatile shared.Block) bool {
    if (m85Runs() < shared.pass_runs) return false;
    return block.signature == shared.signature and block.module_runs >= shared.pass_runs;
}

fn failure(block: *volatile shared.Block) ?[]const u8 {
    if (block.signature == shared.signature and block.failed_step != shared.Step.none) return cpu1_fail_line;
    if (block.cpu1_faults > 1) return cpu1_fail_line;
    if (@atomicLoad(bool, &module_failed, .acquire)) return fail_line;
    if (@atomicLoad(u32, &mismatches, .acquire) != 0) return fail_line;
    return null;
}

fn callsCrossed(block: *volatile shared.Block) bool {
    return modulesRan(block) and @atomicLoad(u32, &reports, .acquire) >= shared.pass_calls;
}

fn moduleGone(block: *volatile shared.Block) bool {
    return @atomicLoad(bool, &gone, .acquire) and block.cpu1_faults == 1;
}

fn waitUntil(block: *volatile shared.Block, ready: *const fn (*volatile shared.Block) bool, said_modules: *bool) ?[]const u8 {
    var ticks: u32 = 0;
    while (ticks < tick_limit) : (ticks += 1) {
        pumpOnce(block);
        if (!said_modules.* and modulesRan(block)) {
            say(modules_line);
            said_modules.* = true;
        }
        if (failure(block)) |line| return line;
        if (ready(block)) return null;
        kernel.sleep(1) catch {};
    }
    return fail_line;
}

fn waitAll(block: *volatile shared.Block) []const u8 {
    var said_modules = false;
    if (waitUntil(block, &callsCrossed, &said_modules)) |line| return line;
    say(pass_line);
    if (waitUntil(block, &moduleGone, &said_modules)) |line| return line;
    var after: u32 = 0;
    while (after < shared.pass_ticks) : (after += 1) {
        pumpOnce(block);
        kernel.sleep(1) catch {};
    }
    return failure(block) orelse fault_line;
}

fn manager(_: usize) void {
    const block = shared.block();
    say(if (loadAndStart()) waitAll(block) else fail_line);
    while (true) {
        pumpOnce(block);
        kernel.sleep(1) catch {};
    }
}

pub fn main() void {
    const block = shared.block();
    block.* = .{};
    asm volatile ("dsb" ::: .{ .memory = true });
    if (ra8_cgc_init() != ok) park();
    var cpu_hz: u32 = 1_000_000_000;
    if (ra8_cgc_get_clock_hz(0, &cpu_hz) != 0 or cpu_hz == 0) cpu_hz = 1_000_000_000;
    _ = ra8_board_uart_console_init(baud);
    if (ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top) != ok) {
        say(cpu1_fail_line);
        park();
    }

    Port.exportHandlers();
    Port.exportModuleFaultHandlers();
    kernel.initInPlace();
    mgr = Mgr.init(&kernel, null);
    mgr.app_request_handler = &onAppRequest;
    Binding.bind(&mgr);
    Binding.bindQueues(&ipc_pool);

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
