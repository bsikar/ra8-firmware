//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMOD module start thread with writable data + constant vtable + queue +
//! app_request calls (`RA8FW-534`, `RA8FW-539`, `RA8FW-1621`).

const std = @import("std");
const rtos = @import("fw_rtos");
const rpc_rtos = @import("fw_rpc_rtos");
const module = rpc_rtos.module;
const ModuleQueue = rpc_rtos.RtosQueue(module.api);

const message_words = 2;
const message_bytes = message_words * 4;

const Report = struct {
    const base = 0x10000;
    const value: u32 = base + 1;
    const failed: u32 = base + 2;
};

const Stage = struct {
    const create: u32 = 2;
    const bind: u32 = 3;
    const send: u32 = 4;
    const receive: u32 = 5;
};

var counter: u32 = 5;

const Op = struct { apply: *const fn (u32) callconv(.c) u32 };

fn double(x: u32) callconv(.c) u32 {
    return x *% 2;
}

fn square(x: u32) callconv(.c) u32 {
    return x *% x;
}

const ops = [_]Op{ .{ .apply = double }, .{ .apply = square } };

fn fail(stage: u32, detail: u32) noreturn {
    _ = rtos.module.client.appRequest(Report.failed, stage, detail, 0);
    while (true) rtos.module.client.sleep(100);
}

fn createQueue() *anyopaque {
    return module.moduleCreateQueue(message_bytes) orelse fail(Stage.create, 1);
}

export fn demo_module_start(id: u32) callconv(.c) noreturn {
    _ = id;
    var ref: module.QueueRef = .{
        .dispatcher = module.moduleDispatcher(message_bytes),
        .queue = createQueue(),
    };
    var bound = ModuleQueue.init(ref.handle(), message_bytes) catch fail(Stage.bind, 0);
    const queue = bound.queue();

    var step: u32 = 0;
    while (true) : (step +%= 1) {
        counter = ops[step & 1].apply(counter);
        var out: [message_bytes]u8 = undefined;
        std.mem.writeInt(u32, out[0..4], counter, .little);
        std.mem.writeInt(u32, out[4..8], step, .little);
        queue.send(&out) catch fail(Stage.send, step);

        var back: [message_bytes]u8 = undefined;
        const got = queue.receive(&back) catch fail(Stage.receive, step);
        if (!got) fail(Stage.receive, step);
        _ = rtos.module.client.appRequest(
            Report.value,
            std.mem.readInt(u32, back[0..4], .little),
            std.mem.readInt(u32, back[4..8], .little),
            @intCast(queue.free()),
        );
        rtos.module.client.sleep(1);
    }
}
