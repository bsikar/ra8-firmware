//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_rpc_m33's start thread (RA8FW-544): an RMOD module that calls a
//! service in the resident image through `fw_rpc` and checks every answer.
//!
//! It creates two IPC queues, one each way, and hands
//! them to the resident image as an application request. Over them it runs
//! an `fw_rpc` client on a `QueueTransport`, each queue bound through
//! `fw_rpc_rtos`'s module Api, which reaches the kernel through the module's
//! dispatcher. It greets the server, then calls `add` once a tick and
//! reports each sum.
//!
//! The client reaches its transport, and the transport its queues, through
//! constant vtables of function pointers. Those words are in the module's
//! data, so the module is built through C and its start-up rebases them
//! (RA8FW-539); `zig build rtos-module-check` holds them to the records.

const rtos = @import("fw_rtos");
const rpc = @import("fw_rpc");
const rpc_rtos = @import("fw_rpc_rtos");
const service = @import("service.zig");
const module = rpc_rtos.module;
const ModuleQueue = rpc_rtos.RtosQueue(module.api);
const Client = rpc.Client(service.in_flight, service.max_body);
const Stage = service.Stage;
var up_ref: module.QueueRef = undefined;
var down_ref: module.QueueRef = undefined;
var up: ModuleQueue = undefined;
var down: ModuleQueue = undefined;
var tx_message: [service.message_bytes]u8 = undefined;
var rx_message: [service.message_bytes]u8 = undefined;
var wire: rpc.QueueTransport = undefined;
var client: Client = undefined;
var rx: [Client.Env.max_frame]u8 = undefined;
var tx: [Client.Env.max_frame]u8 = undefined;

fn report(request: u32, param_1: u32, param_2: u32) void {
    _ = rtos.module.client.appRequest(service.Report.base + request, param_1, param_2, 0);
}

fn fail(stage: u32, detail: u32) noreturn {
    report(service.Report.failed, stage, detail);
    while (true) rtos.module.client.sleep(100);
}

fn errorCode(err: anyerror) u32 {
    return @intFromError(err);
}

fn createQueue() *anyopaque {
    return module.moduleCreateQueue(service.message_bytes) orelse fail(Stage.create, 1);
}

fn connect() void {
    const dispatcher = module.moduleDispatcher(service.message_bytes);
    up_ref = .{ .dispatcher = dispatcher, .queue = createQueue() };
    down_ref = .{ .dispatcher = dispatcher, .queue = createQueue() };
    report(service.Report.attach, @intFromPtr(up_ref.queue), @intFromPtr(down_ref.queue));

    up = ModuleQueue.init(up_ref.handle(), service.message_bytes) catch fail(Stage.bind, 0);
    down = ModuleQueue.init(down_ref.handle(), service.message_bytes) catch fail(Stage.bind, 1);
    wire = rpc.QueueTransport.init(up.queue(), down.queue(), &tx_message, &rx_message) catch
        fail(Stage.bind, 2);
    client = Client.init(wire.transport(), &rx, service.caps) catch fail(Stage.bind, 3);
}

/// The next thing the server sends, waiting a tick at a time.
fn next() Client.Incoming {
    var ticks: u32 = 0;
    while (ticks < service.patience_ticks) : (ticks += 1) {
        const got = client.poll(&tx) catch |err| fail(Stage.poll, errorCode(err));
        if (got) |incoming| return incoming;
        rtos.module.client.sleep(1);
    }
    fail(Stage.timeout, 0);
}

fn greet() void {
    client.greet(&tx) catch |err| fail(Stage.greet, errorCode(err));
    if (next() != .ready) fail(Stage.greet, 0);
}

/// Call `add` for `step` and return the sum the server answered.
fn add(step: u32) u32 {
    const args = service.argsFor(step);
    const id = client.call(service.Add, service.Method.add, args, step, &tx) catch |err|
        fail(Stage.call, errorCode(err));
    const response = switch (next()) {
        .response => |response| response,
        else => fail(Stage.reply, step),
    };
    if (response.id != id or response.waiter != step) fail(Stage.reply, step);
    const bytes = switch (response.result) {
        .ok => |bytes| bytes,
        .err => |code| fail(Stage.refused, @backingInt(code)),
    };
    const sum = rpc.codec.decode(service.Sum, bytes) catch |err| fail(Stage.reply, errorCode(err));
    return sum.value;
}

export fn demo_module_start(id: u32) callconv(.c) noreturn {
    _ = id;
    connect();
    greet();
    var step: u32 = 0;
    while (true) : (step +%= 1) {
        const sum = add(step);
        if (sum != service.sumFor(step)) fail(Stage.wrong, step);
        report(service.Report.value, sum, step);
        rtos.module.client.sleep(1);
    }
}
