//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_rpc_cpu1, CPU1 half (`fw_rtos`, `RA8FW-1621`).

const std = @import("std");
const cpu1_boot = @import("cpu1_boot");
const rtos = @import("fw_rtos");
const rpc = @import("fw_rpc");
const rpc_tx = @import("fw_rpc_rtos");
const shared = @import("shared.zig");
const service = @import("service.zig");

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
    const hdr = std.mem.bytesToValue(rtos.module.ModuleHeader, ptr[0..@sizeOf(rtos.module.ModuleHeader)]);
    const total = @sizeOf(rtos.module.ModuleHeader) +
        @as(usize, hdr.reloc_count) * @sizeOf(rtos.module.RelocEntry) +
        @as(usize, hdr.code_size) +
        @as(usize, hdr.data_size);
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

var attached: [2]usize = .{ 0, 0 };

fn onAppRequest(_: u8, request: u32, param_1: u32, param_2: u32, _: u32) i32 {
    const block = shared.block();
    switch (request) {
        service.Report.base + service.Report.attach => {
            attached[1] = param_2;
            @atomicStore(usize, &attached[0], param_1, .release);
        },
        service.Report.base + service.Report.value => {
            const right = block.reports == param_2 and param_1 == service.sumFor(param_2);
            if (!right) block.mismatches += 1;
            if (block.reports < shared.kept) block.values[block.reports] = param_1;
            block.reports += 1;
        },
        service.Report.base + service.Report.failed => {
            block.result = param_1;
            block.failed_step = shared.Step.module;
        },
        else => block.mismatches += 1,
    }
    return 0;
}

const KernelQueue = rpc_tx.TxQueue(rpc_tx.kernel.api);
const Answers = struct { block: *volatile shared.Block };

fn add(context: *Answers, args: service.Add) rpc.Outcome(service.Sum) {
    context.block.answered += 1;
    return .{ .ok = .{ .value = args.a +% args.b } };
}

const Server = rpc.Server(Answers, service.max_body, .{.{ service.Method.add, add }});

var up: KernelQueue = undefined;
var down: KernelQueue = undefined;
var tx_message: [service.message_bytes]u8 = undefined;
var rx_message: [service.message_bytes]u8 = undefined;
var wire: rpc.QueueTransport = undefined;
var answers: Answers = undefined;
var server: Server = undefined;
var rx: [Server.Env.max_frame]u8 = undefined;
var tx: [Server.Env.max_frame]u8 = undefined;

fn bind(block: *volatile shared.Block) bool {
    var ticks: u32 = 0;
    while (@atomicLoad(usize, &attached[0], .acquire) == 0) : (ticks += 1) {
        if (ticks == service.patience_ticks) {
            block.failed_step = shared.Step.attach;
            return false;
        }
        kernel.sleep(1) catch {};
    }
    const up_addr = @atomicLoad(usize, &attached[0], .acquire);
    const down_addr = attached[1];
    if (up_addr == 0 or down_addr == 0) {
        block.result = 1;
        block.failed_step = shared.Step.attach;
        return false;
    }
    up = KernelQueue.init(@ptrFromInt(up_addr), service.message_bytes) catch |err| {
        block.result = @intFromError(err);
        block.failed_step = shared.Step.attach;
        return false;
    };
    down = KernelQueue.init(@ptrFromInt(down_addr), service.message_bytes) catch |err| {
        block.result = @intFromError(err);
        block.failed_step = shared.Step.attach;
        return false;
    };
    wire = rpc.QueueTransport.init(down.queue(), up.queue(), &tx_message, &rx_message) catch |err| {
        block.result = @intFromError(err);
        block.failed_step = shared.Step.attach;
        return false;
    };
    answers = .{ .block = block };
    server = Server.init(wire.transport(), &rx, &answers, service.caps) catch |err| {
        block.result = @intFromError(err);
        block.failed_step = shared.Step.attach;
        return false;
    };
    return true;
}

fn serve(block: *volatile shared.Block) void {
    while (true) {
        while (true) {
            const step = server.poll(&tx) catch |err| {
                block.result = @intFromError(err);
                block.failed_step = shared.Step.server;
                return;
            };
            if (step == .idle) break;
        }
        kernel.sleep(1) catch {};
    }
}

fn manager(_: usize) void {
    const block = shared.block();
    block.signature = shared.signature;
    if (loadAndStart(block) and bind(block)) serve(block);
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
