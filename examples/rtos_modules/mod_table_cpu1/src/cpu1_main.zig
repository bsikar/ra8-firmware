//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_table_cpu1, CPU1 half (`fw_rtos`, `RA8FW-1621`).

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
var ipc_pool = rtos.module.IpcQueuePool(4, 16, 8).init();

var stack: [stack_bytes]u8 align(8) = undefined;
var module_ram: [module_ram_bytes]u8 align(32) = undefined;

extern const g_ra8_ls_cpu1_txm_module_start: u8;

const Request = struct {
    const base: u32 = 0x10000;
    const value: u32 = base + 1;
    const failed: u32 = base + 2;
};

var expected: u32 = 5;

fn next(step: u32) u32 {
    expected = if (step & 1 == 0) expected *% 2 else expected *% expected;
    return expected;
}

fn onAppRequest(_: u8, request: u32, param_1: u32, param_2: u32, _: u32) i32 {
    const block = shared.block();
    switch (request) {
        Request.value => {
            if (block.reports != param_2 or param_1 != next(param_2)) block.mismatches += 1;
            if (block.reports < shared.kept) block.values[block.reports] = param_1;
            block.reports += 1;
        },
        Request.failed => {
            block.result = param_1;
            block.failed_step = shared.Step.module;
        },
        else => block.mismatches += 1,
    }
    return 0;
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

fn loadAndStart(block: *volatile shared.Block) bool {
    const blob = moduleSlice(&g_ra8_ls_cpu1_txm_module_start);
    _ = mgr.loadModuleInPlace(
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

fn manager(_: usize) void {
    const block = shared.block();
    block.signature = shared.signature;
    _ = loadAndStart(block);
    while (true) kernel.sleep(100) catch {};
}

fn cpu1Main() void {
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
    }) catch return;
    Port.initLowLevel(cpu1_hz, cfg.tick_hz) catch return;
    _ = kernel.start() catch return;
    Port.startFirstThread();
}

comptime {
    cpu1_boot.BindCpu1(cpu1Main).exportVectors();
}
