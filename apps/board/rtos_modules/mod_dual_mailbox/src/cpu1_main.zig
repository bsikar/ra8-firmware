//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_dual_mailbox, CPU1 half (`fw_rtos`, `RA8FW-1621`).

const std = @import("std");
const cpu1_boot = @import("cpu1_boot");
const rtos = @import("fw_rtos");
const rpc = @import("fw_rpc");
const rpc_tx = @import("fw_rpc_rtos");
const shared = @import("shared.zig");
const service = @import("service.zig");
const pump = @import("pump.zig");

pub const cpu1_hz: u32 = 250_000_000;
pub const stack_bytes = 2048;
pub const module_ram_bytes = 16 * 1024;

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

extern const g_ra8_ls_cpu1_txm_module_start: u8;

fn poolSend(ctx: *anyopaque, qid: u32, src: [*]const u8, len: u32) i32 {
    const p: *Pool = @ptrCast(@alignCast(ctx));
    return p.send(qid, src, len);
}
fn poolRecv(ctx: *anyopaque, qid: u32, dst: [*]u8, len: u32) i32 {
    const p: *Pool = @ptrCast(@alignCast(ctx));
    return p.receive(qid, dst, len);
}
fn poolInfo(ctx: *anyopaque, qid: u32, enq: *u32, avail: *u32) i32 {
    const p: *Pool = @ptrCast(@alignCast(ctx));
    var info = rtos.module.QueueInfo{};
    const rc = p.infoGet(qid, &info);
    enq.* = info.enqueued;
    avail.* = info.available;
    return rc;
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

var faults: u32 = 0;

fn faulted(_: rtos.ModuleId, _: rtos.ThreadId, _: *const rtos.module_loader.FaultInfo) void {
    _ = @atomicRmw(u32, &faults, .Add, 1, .seq_cst);
    shared.block().cpu1_faults += 1;
}

var attached: [2]usize = .{ 0, 0 };

fn onAppRequest(_: u8, request: u32, param_1: u32, param_2: u32, _: u32) i32 {
    const block = shared.block();
    switch (request) {
        service.Report.base + service.Report.attach => {
            if (param_1 == 0 or param_2 == 0) {
                block.result = 1;
                block.failed_step = shared.Step.attach;
            } else {
                attached[1] = param_2;
                @atomicStore(usize, &attached[0], param_1, .release);
            }
        },
        service.Report.base + service.Report.value => block.answered += 1,
        service.Report.base + service.Report.failed => {
            block.result = param_1;
            block.failed_step = shared.Step.module;
        },
        else => {},
    }
    return 0;
}

fn awaitQueues(block: *volatile shared.Block) bool {
    var ticks: u32 = 0;
    while (@atomicLoad(usize, &attached[0], .acquire) == 0) : (ticks += 1) {
        if (ticks == service.patience_ticks) {
            block.failed_step = shared.Step.attach;
            block.result = 1;
            return false;
        }
        kernel.sleep(1) catch {};
    }
    return true;
}

fn pumpOnce(block: *volatile shared.Block) void {
    const rx_raw = @atomicLoad(usize, &attached[0], .acquire);
    const tx_raw = attached[1];
    if (rx_raw == 0 or tx_raw == 0) return;
    while (pump.take(&ipc_pool, &block.request, @ptrFromInt(rx_raw))) {}
    while (pump.send(&ipc_pool, @ptrFromInt(tx_raw), &block.reply)) {}
}

const KernelQueue = rpc_tx.TxQueue(rpc_tx.kernel.api);
var gone_handle: ?*anyopaque = null;
var gone: KernelQueue = undefined;
var gone_tx_message: [service.message_bytes]u8 = undefined;
var gone_rx_message: [service.message_bytes]u8 = undefined;
var gone_wire: rpc.QueueTransport = undefined;
var gone_frame: [rpc.frame.maxSize(rpc.Fault)]u8 = undefined;
var refused_first = false;

fn bindGone(block: *volatile shared.Block) bool {
    const qid = ipc_pool.create(service.message_bytes);
    if (qid < 0) {
        block.failed_step = shared.Step.queue;
        block.result = 1;
        return false;
    }
    gone_handle = @ptrFromInt(@as(usize, @intCast(qid + 1)));
    gone = KernelQueue.init(gone_handle.?, service.message_bytes) catch {
        block.failed_step = shared.Step.queue;
        block.result = 1;
        return false;
    };
    gone_wire = rpc.QueueTransport.init(gone.queue(), gone.queue(), &gone_tx_message, &gone_rx_message) catch {
        block.failed_step = shared.Step.queue;
        block.result = 2;
        return false;
    };
    return true;
}

fn refuse(block: *volatile shared.Block) bool {
    const fault: rpc.Fault = .{ .code = @fromBackingInt(@intCast(service.module_gone)) };
    rpc.link.post(gone_wire.transport(), rpc.Fault, rpc.Kind.fault, fault, &gone_frame) catch |err| {
        block.result = @intFromError(err);
        block.failed_step = shared.Step.refuse;
        return false;
    };
    return true;
}

fn answerGone(block: *volatile shared.Block) bool {
    if (!refused_first) {
        if (!refuse(block)) return false;
        refused_first = true;
    }
    while (pump.discard(&block.request)) {
        if (!refuse(block)) return false;
    }
    while (pump.send(&ipc_pool, gone_handle.?, &block.reply)) {}
    return true;
}

fn tick(block: *volatile shared.Block) bool {
    if (@atomicLoad(u32, &faults, .acquire) == 0) {
        pumpOnce(block);
        return true;
    }
    return answerGone(block);
}

fn runCount() u32 {
    const mid = mod_id orelse return 0;
    const tid = mgr.modules[mid].entry_thread;
    const tcb = kernel.tcbConst(tid) catch return 0;
    return @truncate(tcb.dispatch_count);
}

fn manager(_: usize) void {
    const block = shared.block();
    block.signature = shared.signature;
    if (loadAndStart(block) and awaitQueues(block) and bindGone(block)) {
        while (true) {
            block.signature = shared.signature;
            block.module_runs = runCount();
            if (!tick(block)) break;
            kernel.sleep(1) catch {};
        }
    }
    while (true) kernel.sleep(100) catch {};
}

fn cpu1Main() void {
    Port.exportHandlers();
    Port.exportModuleFaultHandlers();
    rpc_tx.kernel.bind(.{
        .ctx = &ipc_pool,
        .send = &poolSend,
        .receive = &poolRecv,
        .info_get = &poolInfo,
    }, service.message_bytes);
    kernel.initInPlace();
    mgr = Mgr.init(&kernel, null);
    mgr.fault_callback = &faulted;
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
