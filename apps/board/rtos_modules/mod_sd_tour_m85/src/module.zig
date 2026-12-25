//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMOD Module Manager half of mod_sd_tour_m85 (`RA8FW-1621`).

const rtos = @import("fw_rtos");
const backend = @import("backend.zig");

pub const tick_limit: u32 = 1000;
pub const module_ram_bytes = 32 * 1024;
pub const cfg = rtos.KernelConfig{ .max_threads = 8, .max_modules = 4, .tick_hz = 1000 };
pub const Kernel = rtos.Kernel(cfg);
pub const Mgr = rtos.ModuleManager(cfg);
pub const Port = rtos.Armv8mPort(cfg);
pub const Binding = rtos.module.ModulePortBinding(cfg);

pub const Fail = error{ manager, load, start, run, stop, unload, pool, leak, exit };

pub var kernel: Kernel = undefined;
pub var mgr: Mgr = undefined;
var module_ram: [module_ram_bytes]u8 align(32) = undefined;

fn rtosSleep(ticks: u32) void {
    kernel.sleep(ticks) catch {};
}

fn rtosTicks() u32 {
    return @truncate(kernel.tickCount());
}

pub fn init() Fail!void {
    Port.exportHandlers();
    Port.exportModuleFaultHandlers();
    kernel.initInPlace();
    mgr = Mgr.init(&kernel, null);
    mgr.app_request_handler = &backend.onAppRequest;
    Binding.bind(&mgr);
    backend.setOsOps(&rtosSleep, &rtosTicks);
}

pub fn poolFree() Fail!u32 {
    var used: u32 = 0;
    for (mgr.modules) |m| {
        if (m.active) used += m.data_size + m.stack_size;
    }
    if (used > module_ram_bytes) return error.pool;
    return @as(u32, module_ram_bytes) - used;
}

pub fn tour(_: [*:0]const u8, payload: []const u8) Fail!u32 {
    const before = try poolFree();
    const mid = mgr.loadModuleInPlace(
        payload,
        @intFromPtr(payload.ptr),
        &module_ram,
        @intFromPtr(&module_ram),
        rtos.grant.Capabilities.all_standard,
        false,
    ) catch return error.load;
    var cleaned = false;
    errdefer if (!cleaned) {
        mgr.stopModule(mid) catch {};
        mgr.unloadModule(mid) catch {};
        backend.deregistered();
    };
    const held = try poolFree();
    const span = mgr.moduleRamSpan(mid) orelse return error.load;
    backend.registered(span.start, span.end);
    backend.markStart();
    mgr.startModule(mid) catch return error.start;
    const tid = mgr.modules[mid].entry_thread;
    const code = backend.waitExit(tick_limit) orelse return error.exit;
    const tcb = kernel.tcbConst(tid) catch return error.run;
    if (tcb.dispatch_count == 0) return error.run;
    mgr.stopModule(mid) catch return error.stop;
    mgr.unloadModule(mid) catch return error.unload;
    backend.deregistered();
    cleaned = true;
    const after = try poolFree();
    if (held >= before or after != before) return error.leak;
    return code;
}
