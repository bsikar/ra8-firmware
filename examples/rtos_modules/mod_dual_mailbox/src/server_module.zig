//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mod_dual_server_m33's start thread (RA8FW-849): the `fw_rpc` server
//! mod_dual_mailbox's M85 module calls, as an RMOD module on CPU1.
//!
//! It creates two IPC queues, requests in and replies
//! out, and hands them to CPU1's resident image as an application request.
//! The resident image only moves queue messages between them and the mailbox
//! block (pump.zig). The module answers `add` on them once a tick, through
//! `fw_rpc_rtos`'s module Api, and reports each sum so the resident image can
//! count it in the block. Its `fault` method stores outside its MPU regions,
//! so the manager kills it (RA8FW-842).
//!
//! The server reaches its transport, and the transport its queues, through
//! constant vtables of function pointers in the module's data, so the module
//! is built through C and its start-up rebases them (RA8FW-539).

const rtos = @import("fw_rtos");
const rpc = @import("fw_rpc");
const rpc_rtos = @import("fw_rpc_rtos");
const service = @import("service.zig");
const module = rpc_rtos.module;
const ModuleQueue = rpc_rtos.RtosQueue(module.api);
const Stage = service.Stage;

fn report(request: u32, param_1: u32, param_2: u32) void {
    _ = rtos.module.client.appRequest(service.Report.base + request, param_1, param_2, 0);
}

fn fail(stage: u32, detail: u32) noreturn {
    report(service.Report.failed, stage, detail);
    while (true) rtos.module.client.sleep(100);
}

/// The server's context: how many calls it has answered.
const Answers = struct {
    count: u32 = 0,
};

fn add(context: *Answers, args: service.Add) rpc.Outcome(service.Sum) {
    const sum = args.a +% args.b;
    report(service.Report.value, sum, context.count);
    context.count +%= 1;
    return .{ .ok = .{ .value = sum } };
}

/// Store where the client asked. Behind the MPU this never returns: the
/// store takes MemManage and the manager terminates this thread. If it does
/// return, isolation did not hold, and the client hears `failed`.
fn poke(context: *Answers, args: service.Poke) rpc.Outcome(service.Sum) {
    _ = context;
    const target: *volatile u32 = @ptrFromInt(args.address);
    target.* = service.poke_value;
    return .{ .err = .failed };
}

const Server = rpc.Server(Answers, service.max_body, .{
    .{ service.Method.add, add },
    .{ service.Method.fault, poke },
});

/// Everything below must not move once bound, so it lives here.
var request_ref: module.QueueRef = undefined;
var reply_ref: module.QueueRef = undefined;
var requests: ModuleQueue = undefined;
var replies: ModuleQueue = undefined;
var tx_message: [service.message_bytes]u8 = undefined;
var rx_message: [service.message_bytes]u8 = undefined;
var wire: rpc.QueueTransport = undefined;
var answers: Answers = .{};
var server: Server = undefined;
var rx: [Server.Env.max_frame]u8 = undefined;
var tx: [Server.Env.max_frame]u8 = undefined;

fn createQueue() *anyopaque {
    return module.moduleCreateQueue(service.message_bytes) orelse fail(Stage.create, 1);
}

fn connect() void {
    const dispatcher = module.moduleDispatcher(service.message_bytes);
    request_ref = .{ .dispatcher = dispatcher, .queue = createQueue() };
    reply_ref = .{ .dispatcher = dispatcher, .queue = createQueue() };
    report(service.Report.attach, @intFromPtr(request_ref.queue), @intFromPtr(reply_ref.queue));

    requests = ModuleQueue.init(request_ref.handle(), service.message_bytes) catch fail(Stage.bind, 0);
    replies = ModuleQueue.init(reply_ref.handle(), service.message_bytes) catch fail(Stage.bind, 1);
    wire = rpc.QueueTransport.init(replies.queue(), requests.queue(), &tx_message, &rx_message) catch
        fail(Stage.bind, 2);
    server = Server.init(wire.transport(), &rx, &answers, service.caps) catch fail(Stage.bind, 3);
}

export fn demo_module_start(id: u32) callconv(.c) noreturn {
    _ = id;
    connect();
    while (true) {
        while (true) {
            const step = server.poll(&tx) catch |err| fail(Stage.poll, @intFromError(err));
            if (step == .idle) break;
        }
        rtos.module.client.sleep(1);
    }
}
