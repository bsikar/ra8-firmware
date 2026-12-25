//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_reload_cpu1, CPU1 half (`fw_rtos`, `RA8FW-1621`).

const std = @import("std");
const cpu1_boot = @import("cpu1_boot");
const rtos = @import("fw_rtos");
const shared = @import("shared.zig");

pub const cpu1_hz: u32 = 250_000_000;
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

extern const g_ra8_ls_cpu1_txm_module_start: u8;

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

fn loadAndStart(block: *volatile shared.Block) bool {
    const blob = moduleSlice(&g_ra8_ls_cpu1_txm_module_start);
    mod_id = mgr.loadModuleInPlace(
        blob,
        @intFromPtr(&g_ra8_ls_cpu1_txm_module_start),
        &module_ram,
        @intFromPtr(&module_ram),
        rtos.grant.Capabilities.all_standard,
        true,
    ) catch {
        block.failed_step = shared.Step.load;
        block.result = 1;
        return false;
    };
    return true;
}

fn stopAndUnload(block: *volatile shared.Block) bool {
    const mid = mod_id orelse return false;
    mgr.stopModule(mid) catch {
        block.failed_step = shared.Step.stop;
        block.result = 1;
        return false;
    };
    mgr.unloadModule(mid) catch {
        block.failed_step = shared.Step.unload;
        block.result = 1;
        return false;
    };
    mod_id = null;
    return true;
}

fn startRunCount() u32 {
    const mid = mod_id orelse return 0;
    const tid = mgr.modules[mid].entry_thread;
    const tcb = kernel.tcbConst(tid) catch return 0;
    return @truncate(tcb.dispatch_count);
}

fn waitRuns(block: *volatile shared.Block) void {
    while (true) {
        const runs = startRunCount();
        block.module_runs = runs;
        if (runs >= shared.pass_runs) return;
        kernel.sleep(1) catch {};
    }
}

fn beginRound(block: *volatile shared.Block, round: u32) void {
    block.module_runs = 0;
    asm volatile ("dmb" ::: .{ .memory = true });
    block.round = round;
}

fn roundTrip(block: *volatile shared.Block) bool {
    beginRound(block, 1);
    if (!loadAndStart(block)) return false;
    waitRuns(block);
    if (!stopAndUnload(block)) return false;
    beginRound(block, 2);
    if (!loadAndStart(block)) return false;
    waitRuns(block);
    return true;
}

fn manager(_: usize) void {
    const block = shared.block();
    block.signature = shared.signature;
    _ = roundTrip(block);
    while (true) kernel.sleep(100) catch {};
}

fn cpu1Main() void {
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
    }) catch return;
    Port.initLowLevel(cpu1_hz, cfg.tick_hz) catch return;
    _ = kernel.start() catch return;
    Port.startFirstThread();
}

comptime {
    cpu1_boot.BindCpu1(cpu1Main).exportVectors();
}
