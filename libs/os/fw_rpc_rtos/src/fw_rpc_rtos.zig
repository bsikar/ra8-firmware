//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Module root for `fw_rpc_rtos`: `fw_rtos` (`fw_rtos` queue ABI) queues behind the queue interface
//! `fw_rpc`'s `QueueTransport` takes.
//!
//! Freestanding, no heap and no libc. This is the only place the RPC stack
//! names the `fw_rtos` queue RTOS ABI; `fw_rpc` itself stays free of it.

pub const api = @import("api.zig");
pub const Api = api.Api;
pub const Status = api.Status;
pub const Wait = api.Wait;
pub const RtosQueue = @import("queue.zig").RtosQueue;

/// The real kernel's entry points. Referring to this is what makes an image
/// need the `fw_rtos` kernel at link time, so host tests never do.
pub const kernel = @import("kernel.zig");

/// The same three services as code inside an `fw_rtos` module reaches them:
/// through the module's kernel-call dispatcher. It needs no symbol at all.
pub const module = @import("module.zig");

test "a call goes out on one fw_rtos queue and its answer back on the other" {
    var rig: Rig(16) = .{};
    try rig.init();
    try rig.open();
    _ = try rig.call(40, 2);
    try testing.expectEqual(rpc.Step.answered, try rig.server.poll(&rig.tx));
    try testing.expectEqual(@as(u32, 42), try rig.sum());
    try testing.expectEqual(@as(u32, 1), rig.board.calls);
}

test "a frame longer than a queue message crosses in several and arrives whole" {
    var rig: Rig(16) = .{};
    try rig.init();
    try rig.client.greet(&rig.tx);
    try testing.expectEqual(@as(usize, hello_messages), rig.kernel[up].count);
    // Full messages carry six bytes; the last carries what is left.
    const first = std.mem.sliceAsBytes(rig.kernel[up].message(0));
    const last = std.mem.sliceAsBytes(rig.kernel[up].message(hello_messages - 1));
    const full = std.mem.readInt(u16, first[0..2], .little);
    const rest = std.mem.readInt(u16, last[0..2], .little);
    try testing.expectEqual(@as(u16, per_message), full);
    try testing.expectEqual(@as(u16, 16 - 2 * per_message), rest);

    _ = try rig.server.poll(&rig.tx);
    _ = try rig.client.poll(&rig.tx);
    _ = try rig.call(7, 8);
    try testing.expectEqual(@as(usize, add_messages), rig.kernel[up].count);
    _ = try rig.server.poll(&rig.tx);
    try testing.expectEqual(@as(u32, 15), try rig.sum());
    try testing.expectEqual(@as(usize, 0), rig.kernel[up].count);
    try testing.expectEqual(@as(usize, 0), rig.kernel[down].count);
}

test "a fw_rtos queue without room for the whole frame takes none of it" {
    // Seven messages deep: one request leaves three free, and the next
    // needs four.
    var rig: Rig(7) = .{};
    try rig.init();
    try rig.open();
    _ = try rig.call(1, 1);
    const sends = rig.kernel[up].sends;

    try testing.expectError(error.LinkFull, rig.call(2, 2));
    try testing.expectEqual(@as(usize, add_messages), rig.kernel[up].count);
    try testing.expectEqual(sends, rig.kernel[up].sends);
    try testing.expectEqual(@as(usize, 1), rig.client.pending.count());

    _ = try rig.server.poll(&rig.tx);
    try testing.expectEqual(@as(u32, 2), try rig.sum());
    _ = try rig.call(2, 2);
    _ = try rig.server.poll(&rig.tx);
    try testing.expectEqual(@as(u32, 4), try rig.sum());
}

test "responses and events keep their order across the queue" {
    var rig: Rig(32) = .{};
    try rig.init();
    try rig.open();
    _ = try rig.call(2, 3);
    try rig.server.emit(Sum, 9, .{ .sum = 100 }, &rig.tx);
    _ = try rig.server.poll(&rig.tx);
    try rig.server.emit(Sum, 9, .{ .sum = 200 }, &rig.tx);

    const before = (try rig.client.poll(&rig.tx)).?.event;
    try testing.expectEqual(@as(u32, 100), (try rpc.codec.decode(Sum, before.payload)).sum);
    try testing.expectEqual(@as(u32, 5), try rig.sum());
    const after = (try rig.client.poll(&rig.tx)).?.event;
    try testing.expectEqual(@as(u32, 200), (try rpc.codec.decode(Sum, after.payload)).sum);
    try testing.expectEqual(null, try rig.client.poll(&rig.tx));
}

test "an unexpected fw_rtos status is an error to the session, and a reset brings it back" {
    var rig: Rig(16) = .{};
    try rig.init();
    try rig.open();

    rig.kernel[up].force_send = FakeStatus.deleted;
    try testing.expectError(error.LinkDown, rig.call(1, 2));
    try testing.expectEqual(@as(usize, 0), rig.client.pending.count());
    try testing.expectEqual(FakeStatus.deleted, rig.client_queues[0].failure.?);

    // The queue would work again, but nothing is retried behind the caller.
    rig.kernel[up].force_send = null;
    const sends = rig.kernel[up].sends;
    try testing.expectError(error.LinkDown, rig.call(1, 2));
    try testing.expectError(error.LinkDown, rig.client.poll(&rig.tx));
    try testing.expectEqual(sends, rig.kernel[up].sends);

    try rig.reset();
    _ = try rig.call(20, 22);
    _ = try rig.server.poll(&rig.tx);
    try testing.expectEqual(@as(u32, 42), try rig.sum());
}

test "a queue deleted under the server is an error on the server's side" {
    var rig: Rig(16) = .{};
    try rig.init();
    try rig.open();
    _ = try rig.call(1, 2);
    rig.kernel[up].delete();
    try testing.expectError(error.LinkDown, rig.server.poll(&rig.tx));
    try testing.expectError(error.LinkDown, rig.server.poll(&rig.tx));
    try testing.expectEqual(@as(u32, 0), rig.board.calls);
}

test "a module's call reaches the resident server and its answer comes back" {
    var rig: ModRig(16) = .{};
    try rig.init();
    try rig.open();
    _ = try rig.call(40, 2);
    try testing.expectEqual(rpc.Step.answered, try rig.server.poll(&rig.tx));
    try testing.expectEqual(@as(u32, 42), try rig.sum());
    try testing.expectEqual(@as(u32, 1), rig.board.calls);
}

test "a frame longer than a queue message goes through the dispatcher once per message" {
    var rig: ModRig(16) = .{};
    try rig.init();
    try rig.client.greet(&rig.tx);
    try testing.expectEqual(@as(usize, hello_messages), rig.kernel[up].count);
    try testing.expectEqual(@as(usize, hello_messages), requests(module.Request.queue_send));

    _ = try rig.server.poll(&rig.tx);
    _ = try rig.client.poll(&rig.tx);
    _ = try rig.call(7, 8);
    try testing.expectEqual(@as(usize, add_messages), rig.kernel[up].count);
    try testing.expectEqual(
        @as(usize, hello_messages + add_messages),
        requests(module.Request.queue_send),
    );
    _ = try rig.server.poll(&rig.tx);
    try testing.expectEqual(@as(u32, 15), try rig.sum());
    try testing.expectEqual(@as(usize, 0), rig.kernel[up].count);
    try testing.expectEqual(@as(usize, 0), rig.kernel[down].count);
}

test "every request the module made named one of its two queues" {
    var rig: ModRig(16) = .{};
    try rig.init();
    try rig.open();
    _ = try rig.call(1, 2);
    _ = try rig.server.poll(&rig.tx);
    _ = try rig.sum();

    const to_server: usize = @intFromPtr(rig.kernel[up].handle());
    const to_client: usize = @intFromPtr(rig.kernel[down].handle());
    try testing.expect(dispCalls().len > 0);
    for (dispCalls()) |made| {
        const queue: usize = @intCast(made.params[0]);
        switch (made.request) {
            // The module only ever sends up and receives down.
            module.Request.queue_send => try testing.expectEqual(to_server, queue),
            module.Request.queue_receive => try testing.expectEqual(to_client, queue),
            module.Request.queue_info_get => try testing.expect(
                queue == to_server or queue == to_client,
            ),
            else => return error.TestUnexpectedResult,
        }
    }
}

test "a queue without room for the module's whole frame takes none of it" {
    var rig: ModRig(7) = .{};
    try rig.init();
    try rig.open();
    _ = try rig.call(1, 1);
    const sent = requests(module.Request.queue_send);

    try testing.expectError(error.LinkFull, rig.call(2, 2));
    try testing.expectEqual(@as(usize, add_messages), rig.kernel[up].count);
    try testing.expectEqual(sent, requests(module.Request.queue_send));
    try testing.expectEqual(@as(usize, 1), rig.client.pending.count());
}

test "an unexpected status from the dispatcher is an error to the module's session" {
    var rig: ModRig(16) = .{};
    try rig.init();
    try rig.open();
    rig.kernel[up].force_send = FakeStatus.deleted;
    try testing.expectError(error.LinkDown, rig.call(1, 2));
    try testing.expectEqual(FakeStatus.deleted, rig.client_queues[0].failure.?);

    rig.kernel[up].force_send = null;
    const asked = dispCalls().len;
    try testing.expectError(error.LinkDown, rig.call(1, 2));
    try testing.expectEqual(asked, dispCalls().len);
}

const std = @import("std");
const testing = std.testing;
const rpc = @import("fw_rpc");
const rpc_rtos = @This();
const qapi = api;
const mod_self = module;
const SessionRtosQueue = RtosQueue(fake_api);
const ModuleQueue = RtosQueue(module.api);
const ResidentQueue = RtosQueue(fake_api);
const max_body = 32;
const Env = rpc.Envelope(max_body);
const Add = struct { a: u32, b: u32 };
const Sum = struct { sum: u32 };
const Board = struct { calls: u32 = 0 };
const method_add = 1;

fn add(board: *Board, args: Add) rpc.Outcome(Sum) {
    board.calls += 1;
    return .{ .ok = .{ .sum = args.a +% args.b } };
}

const Client = rpc.Client(2, max_body);
const Server = rpc.Server(Board, max_body, .{.{ method_add, add }});

/// Two-word messages: a two-byte length and six bytes of the stream.
const test_words = 2;
const test_msg_bytes = test_words * 4;
const per_message = test_msg_bytes - 2;
/// A hello is 16 bytes and an add request 24.
const hello_messages = 3;
const add_messages = 4;

/// Which queue carries which direction. Each has one sender.
const up = 0;
const down = 1;

/// Both ends over two fake `fw_rtos` queues of `depth` messages. Set up in
/// place: the ends hold pointers into it.
fn Rig(comptime depth: usize) type {
    return struct {
        const Self = @This();

        storage: [2][depth * test_words]u32 = undefined,
        kernel: [2]FakeQueue = undefined,
        /// Each end binds both queues: the one it sends on, then the one it
        /// receives from.
        client_queues: [2]SessionRtosQueue = undefined,
        server_queues: [2]SessionRtosQueue = undefined,
        scratch: [4][test_msg_bytes]u8 = undefined,
        links: [2]rpc.QueueTransport = undefined,
        board: Board = .{},
        client_rx: [Env.max_frame]u8 = undefined,
        server_rx: [Env.max_frame]u8 = undefined,
        tx: [Env.max_frame]u8 = undefined,
        client: Client = undefined,
        server: Server = undefined,

        fn init(self: *Self) !void {
            self.* = .{};
            for (&self.kernel, &self.storage) |*kq, *storage| {
                kq.* = FakeQueue.init(storage, test_words);
            }
            const up_handle = self.kernel[up].handle();
            const down_handle = self.kernel[down].handle();
            self.client_queues = .{
                try SessionRtosQueue.init(up_handle, test_msg_bytes),
                try SessionRtosQueue.init(down_handle, test_msg_bytes),
            };
            self.server_queues = .{
                try SessionRtosQueue.init(down_handle, test_msg_bytes),
                try SessionRtosQueue.init(up_handle, test_msg_bytes),
            };
            const Link = rpc.QueueTransport;
            self.links[0] = try Link.init(
                self.client_queues[0].queue(),
                self.client_queues[1].queue(),
                &self.scratch[0],
                &self.scratch[1],
            );
            self.links[1] = try Link.init(
                self.server_queues[0].queue(),
                self.server_queues[1].queue(),
                &self.scratch[2],
                &self.scratch[3],
            );
            try self.start();
        }

        fn start(self: *Self) !void {
            self.client = try Client.init(self.links[0].transport(), &self.client_rx, 1);
            self.server = try Server.init(self.links[1].transport(), &self.server_rx, &self.board, 2);
        }

        fn open(self: *Self) !void {
            try self.client.greet(&self.tx);
            try testing.expectEqual(rpc.Step.greeted, try self.server.poll(&self.tx));
            try testing.expectEqual(@as(u32, 2), (try self.client.poll(&self.tx)).?.ready);
        }

        /// The reset the README describes: empty both `fw_rtos` queues, clear
        /// every binding and transport, and start both sessions again.
        fn reset(self: *Self) !void {
            for (&self.kernel) |*kq| {
                kq.head = 0;
                kq.count = 0;
            }
            for (&self.client_queues, &self.server_queues) |*near, *far| {
                near.clear();
                far.clear();
            }
            for (&self.links) |*link| link.reset();
            try self.start();
            try self.open();
        }

        fn call(self: *Self, a: u32, b: u32) !u32 {
            return self.client.call(Add, method_add, .{ .a = a, .b = b }, 0, &self.tx);
        }

        fn sum(self: *Self) !u32 {
            const response = (try self.client.poll(&self.tx)).?.response;
            return (try rpc.codec.decode(Sum, response.result.ok)).sum;
        }
    };
}

fn ModRig(comptime depth: usize) type {
    return struct {
        const Self = @This();

        storage: [2][depth * test_words]u32 = undefined,
        kernel: [2]FakeQueue = undefined,
        /// The module's references to the two queues.
        refs: [2]module.QueueRef = undefined,
        client_queues: [2]ModuleQueue = undefined,
        server_queues: [2]ResidentQueue = undefined,
        scratch: [4][test_msg_bytes]u8 = undefined,
        links: [2]rpc.QueueTransport = undefined,
        board: Board = .{},
        client_rx: [Env.max_frame]u8 = undefined,
        server_rx: [Env.max_frame]u8 = undefined,
        tx: [Env.max_frame]u8 = undefined,
        client: Client = undefined,
        server: Server = undefined,

        fn init(self: *Self) !void {
            self.* = .{};
            dispClear();
            for (&self.kernel, &self.storage, &self.refs) |*kq, *storage, *ref| {
                kq.* = FakeQueue.init(storage, test_words);
                ref.* = .{ .dispatcher = dispDispatch, .queue = kq.handle() };
            }
            self.client_queues = .{
                try ModuleQueue.init(self.refs[up].handle(), test_msg_bytes),
                try ModuleQueue.init(self.refs[down].handle(), test_msg_bytes),
            };
            self.server_queues = .{
                try ResidentQueue.init(self.kernel[down].handle(), test_msg_bytes),
                try ResidentQueue.init(self.kernel[up].handle(), test_msg_bytes),
            };
            const Link = rpc.QueueTransport;
            self.links[0] = try Link.init(
                self.client_queues[0].queue(),
                self.client_queues[1].queue(),
                &self.scratch[0],
                &self.scratch[1],
            );
            self.links[1] = try Link.init(
                self.server_queues[0].queue(),
                self.server_queues[1].queue(),
                &self.scratch[2],
                &self.scratch[3],
            );
            self.client = try Client.init(self.links[0].transport(), &self.client_rx, 1);
            self.server = try Server.init(self.links[1].transport(), &self.server_rx, &self.board, 2);
        }

        fn open(self: *Self) !void {
            try self.client.greet(&self.tx);
            try testing.expectEqual(rpc.Step.greeted, try self.server.poll(&self.tx));
            try testing.expectEqual(@as(u32, 2), (try self.client.poll(&self.tx)).?.ready);
        }

        fn call(self: *Self, a: u32, b: u32) !u32 {
            return self.client.call(Add, method_add, .{ .a = a, .b = b }, 0, &self.tx);
        }

        fn sum(self: *Self) !u32 {
            const response = (try self.client.poll(&self.tx)).?.response;
            return (try rpc.codec.decode(Sum, response.result.ok)).sum;
        }
    };
}

/// How many of the requests so far were `request`.
fn requests(request: rpc_rtos.api.Ulong) usize {
    var total: usize = 0;
    for (dispCalls()) |call| total += @intFromBool(call.request == request);
    return total;
}

const FakeStatus = struct {
    const deleted: qapi.Uint = 0x01;
    const ptr_error: qapi.Uint = 0x03;
    const wait_error: qapi.Uint = 0x04;
    const queue_error: qapi.Uint = 0x09;
};

const fake_valid_id = 0x5155_4555;

const FakeQueue = struct {
    id: u32 = fake_valid_id,
    storage: []u32,
    words: usize,
    head: usize = 0,
    count: usize = 0,
    force_send: ?qapi.Uint = null,
    force_receive: ?qapi.Uint = null,
    force_info: ?qapi.Uint = null,
    sends: usize = 0,
    receives: usize = 0,
    infos: usize = 0,

    fn init(storage: []u32, word_count: usize) FakeQueue {
        return .{ .storage = storage, .words = word_count };
    }

    fn handle(self: *FakeQueue) qapi.Handle {
        return self;
    }

    fn depth(self: *const FakeQueue) usize {
        return self.storage.len / self.words;
    }

    fn message(self: *FakeQueue, offset: usize) []u32 {
        const index = (self.head + offset) % self.depth();
        return self.storage[index * self.words ..][0..self.words];
    }

    fn delete(self: *FakeQueue) void {
        self.id = 0;
    }
};

const fake_api: qapi.Api = .{ .send = fakeSend, .receive = fakeReceive, .info_get = fakeInfoGet };

fn fakeFrom(queue: qapi.Handle) *FakeQueue {
    return @ptrCast(@alignCast(queue));
}

fn fakeCheck(self: *FakeQueue, msg: *anyopaque, wait: qapi.Ulong) qapi.Uint {
    if (self.id != fake_valid_id) return FakeStatus.queue_error;
    if (@intFromPtr(msg) % @alignOf(u32) != 0) return FakeStatus.ptr_error;
    if (wait != qapi.Wait.none) return FakeStatus.wait_error;
    return qapi.Status.success;
}

fn fakeSend(queue: qapi.Handle, source: *anyopaque, wait: qapi.Ulong) qapi.Uint {
    const self = fakeFrom(queue);
    self.sends += 1;
    if (self.force_send) |status| return status;
    const checked = fakeCheck(self, source, wait);
    if (checked != qapi.Status.success) return checked;
    if (self.count == self.depth()) return qapi.Status.queue_full;

    const src_words: [*]const u32 = @ptrCast(@alignCast(source));
    @memcpy(self.message(self.count), src_words[0..self.words]);
    self.count += 1;
    return qapi.Status.success;
}

fn fakeReceive(queue: qapi.Handle, destination: *anyopaque, wait: qapi.Ulong) qapi.Uint {
    const self = fakeFrom(queue);
    self.receives += 1;
    if (self.force_receive) |status| return status;
    const checked = fakeCheck(self, destination, wait);
    if (checked != qapi.Status.success) return checked;
    if (self.count == 0) return qapi.Status.queue_empty;

    const dst_words: [*]u32 = @ptrCast(@alignCast(destination));
    @memcpy(dst_words[0..self.words], self.message(0));
    self.head = (self.head + 1) % self.depth();
    self.count -= 1;
    return qapi.Status.success;
}

fn fakeInfoGet(
    queue: qapi.Handle,
    name: ?*?[*:0]u8,
    enqueued: ?*qapi.Ulong,
    available_storage: ?*qapi.Ulong,
    first_suspended: ?*?*anyopaque,
    suspended_count: ?*qapi.Ulong,
    next_queue: ?*?*anyopaque,
) qapi.Uint {
    const self = fakeFrom(queue);
    self.infos += 1;
    if (self.force_info) |status| return status;
    if (self.id != fake_valid_id) return FakeStatus.queue_error;
    std.debug.assert(name == null and first_suspended == null);
    std.debug.assert(suspended_count == null and next_queue == null);
    enqueued.?.* = @intCast(self.count);
    available_storage.?.* = @intCast(self.depth() - self.count);
    return qapi.Status.success;
}
const disp_not_available: qapi.Uint = 0x1D;
const DispCall = struct { request: qapi.Ulong, params: [3]qapi.Ulong };
const disp_capacity = 64;
var disp_log: [disp_capacity]DispCall = undefined;
var disp_count: usize = 0;
var disp_last_extra: [mod_self.Extra.words]qapi.Ulong = undefined;

fn dispClear() void {
    disp_count = 0;
}

fn dispCalls() []const DispCall {
    return disp_log[0..@min(disp_count, disp_capacity)];
}

fn dispLast() DispCall {
    return disp_log[disp_count - 1];
}

fn dispPointer(comptime T: type, raw: qapi.Ulong) T {
    return @ptrFromInt(@as(usize, @intCast(raw)));
}

fn dispDispatch(
    request: qapi.Ulong,
    param_1: qapi.Ulong,
    param_2: qapi.Ulong,
    param_3: qapi.Ulong,
) qapi.Ulong {
    if (disp_count < disp_capacity) disp_log[disp_count] = .{
        .request = request,
        .params = .{ param_1, param_2, param_3 },
    };
    disp_count += 1;

    const queue = dispPointer(qapi.Handle, param_1);
    switch (request) {
        mod_self.Request.queue_send => {
            return fake_api.send(queue, dispPointer(*anyopaque, param_2), param_3);
        },
        mod_self.Request.queue_receive => {
            return fake_api.receive(queue, dispPointer(*anyopaque, param_2), param_3);
        },
        mod_self.Request.queue_info_get => {
            const extra = dispPointer(*const [mod_self.Extra.words]qapi.Ulong, param_3);
            disp_last_extra = extra.*;
            return fake_api.info_get(
                queue,
                dispPointer(?*?[*:0]u8, param_2),
                dispPointer(?*qapi.Ulong, extra[mod_self.Extra.enqueued]),
                dispPointer(?*qapi.Ulong, extra[mod_self.Extra.available_storage]),
                dispPointer(?*?*anyopaque, extra[mod_self.Extra.first_suspended]),
                dispPointer(?*qapi.Ulong, extra[mod_self.Extra.suspended_count]),
                dispPointer(?*?*anyopaque, extra[mod_self.Extra.next_queue]),
            );
        },
        else => return disp_not_available,
    }
}
