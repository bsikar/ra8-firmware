//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMOD Module Manager half of mod_sd_hello_m85 (`RA8FW-1621`).

const rtos = @import("fw_rtos");

pub const pass_runs: u32 = 10;
pub const pass_ticks: u32 = 10;
pub const tick_limit: u32 = 1000;
pub const module_ram_bytes = 32 * 1024;
pub const stack_bytes = 4096;

pub const Fail = error{ manager, load, start, run, stop, unload, notify, fault, pool, leak };

pub const cfg = rtos.KernelConfig{ .max_threads = 8, .max_modules = 4, .tick_hz = 1000 };
pub const Kernel = rtos.Kernel(cfg);
pub const Mgr = rtos.ModuleManager(cfg);
pub const Port = rtos.Armv8mPort(cfg);
pub const Binding = rtos.module.ModulePortBinding(cfg);

pub var kernel: Kernel = undefined;
pub var mgr: Mgr = undefined;

var module_ram: [module_ram_bytes]u8 align(32) = undefined;
var faults: u32 = 0;
var own_module: bool = false;
var expected_mid: rtos.ModuleId = 0xFF;
var seen: Kill = .{};

pub const Kill = struct {
    address: u32 = 0,
    status: u32 = 0,
    pc: u32 = 0,
};

fn waitRuns(mid: rtos.ModuleId) bool {
    const tid = mgr.modules[mid].entry_thread;
    var ticks: u32 = 0;
    while (ticks < tick_limit) : (ticks += 1) {
        const tcb = kernel.tcbConst(tid) catch return false;
        if (tcb.dispatch_count >= pass_runs) return true;
        kernel.sleep(1) catch {};
    }
    return false;
}

fn faulted(mid: rtos.ModuleId, _: rtos.ThreadId, info: *const rtos.module_loader.FaultInfo) void {
    seen = .{ .address = info.mmfar, .status = info.cfsr, .pc = info.pc };
    @atomicStore(bool, &own_module, mid == expected_mid, .seq_cst);
    _ = @atomicRmw(u32, &faults, .Add, 1, .seq_cst);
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

pub fn init() Fail!void {
    Port.exportHandlers();
    Port.exportModuleFaultHandlers();
    kernel.initInPlace();
    mgr = Mgr.init(&kernel, null);
    mgr.fault_callback = &faulted;
    Binding.bind(&mgr);
}

pub fn poolFree() Fail!u32 {
    var used: u32 = 0;
    for (mgr.modules) |m| {
        if (m.active) used += m.data_size + m.stack_size;
    }
    if (used > module_ram_bytes) return error.pool;
    return @as(u32, module_ram_bytes) - used;
}

pub const Cycle = struct {
    before: u32,
    loaded: u32,
    after: u32,

    pub fn held(self: Cycle) u32 {
        return self.before - self.loaded;
    }
};

pub fn hello(payload: []const u8) Fail!Cycle {
    const before = try poolFree();
    const mid = mgr.loadModuleInPlace(
        payload,
        @intFromPtr(payload.ptr),
        &module_ram,
        @intFromPtr(&module_ram),
        rtos.grant.Capabilities.all_standard,
        true,
    ) catch return error.load;
    var cleaned = false;
    errdefer if (!cleaned) {
        mgr.stopModule(mid) catch {};
        mgr.unloadModule(mid) catch {};
    };
    const loaded = try poolFree();
    if (!waitRuns(mid)) return error.run;
    mgr.stopModule(mid) catch return error.stop;
    mgr.unloadModule(mid) catch return error.unload;
    cleaned = true;
    const after = try poolFree();
    if (loaded >= before or after != before) return error.leak;
    return .{ .before = before, .loaded = loaded, .after = after };
}

pub fn fault(payload: []const u8) Fail!Kill {
    if (@atomicLoad(u32, &faults, .seq_cst) != 0) return error.fault;
    const before = try poolFree();
    expected_mid = mgr.loadModuleInPlace(
        payload,
        @intFromPtr(payload.ptr),
        &module_ram,
        @intFromPtr(&module_ram),
        rtos.grant.Capabilities.all_standard,
        true,
    ) catch return error.load;
    if (!outlivedFault()) return error.fault;
    mgr.stopModule(expected_mid) catch {};
    mgr.unloadModule(expected_mid) catch return error.unload;
    if (try poolFree() != before) return error.leak;
    return seen;
}
