//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! One `fw_rtos` (`fw_rtos` queue ABI) queue as an `rpc.Queue`.
//!
//! Nothing here waits: every call into `fw_rtos` is made with `Wait.none`, so
//! it is safe from a thread, from a timer and from an interrupt handler.
//!
//! The `fw_rtos` queue ABI has three answers this binding acts on. Success is success, a
//! full queue on send is `QueueFull`, and an empty queue on receive is "no
//! message". Any other status is a failure of the queue itself. It is
//! `QueueDown`, the status is kept for whoever investigates, and the binding
//! stays down until `clear`: nothing is retried and nothing is dropped
//! quietly.
//!
//! A queue must have one sender. `rpc.QueueTransport` counts the free
//! messages and then sends, and a second sender between the two would break
//! that. Give each direction of each link a queue of its own.

const std = @import("std");
const rpc = @import("fw_rpc");
const qapi = @import("api.zig");
const Queue = rpc.Queue;

/// A queue binding over the `fw_rtos` queue entry points in `api`.
pub fn RtosQueue(comptime api: qapi.Api) type {
    return struct {
        const Self = @This();

        handle: qapi.Handle,
        /// Bytes in every message: what the queue was created with.
        message_bytes: usize,
        /// The `fw_rtos` queue status that took this queue down, if one has.
        failure: ?qapi.Uint = null,

        pub const InitError = error{
            /// Not a whole number of 32-bit words between one and sixteen.
            BadMessageSize,
        };

        /// Bind a queue that already exists. `message_bytes` must be the
        /// size it was created with, in bytes: `fw_rtos` copies that much on
        /// every send and receive and has no way to be told otherwise.
        pub fn init(handle: qapi.Handle, message_bytes: usize) InitError!Self {
            if (message_bytes % qapi.Message.word_bytes != 0) return error.BadMessageSize;
            const words = message_bytes / qapi.Message.word_bytes;
            if (words < qapi.Message.min_words) return error.BadMessageSize;
            if (words > qapi.Message.max_words) return error.BadMessageSize;
            return .{ .handle = handle, .message_bytes = message_bytes };
        }

        /// The queue points at this `RtosQueue`, so it must not move.
        pub fn queue(self: *Self) Queue {
            return .{ .ctx = self, .vtable = &vtable, .message_bytes = self.message_bytes };
        }

        /// Forget a failure. The `fw_rtos` queue is not touched: flush or
        /// recreate it first, as the README describes.
        pub fn clear(self: *Self) void {
            self.failure = null;
        }

        const vtable: Queue.VTable = .{
            .send = send,
            .receive = receive,
            .waiting = waiting,
            .free = free,
        };

        /// A message as the `fw_rtos` queue ABI requires it: whole words, word-aligned. The
        /// transport's own buffers are bytes at any alignment.
        const Words = [qapi.Message.max_words]u32;

        fn from(ctx: *anyopaque) *Self {
            return @ptrCast(@alignCast(ctx));
        }

        fn fail(self: *Self, status: qapi.Uint) Queue.Error {
            self.failure = status;
            return error.QueueDown;
        }

        fn send(ctx: *anyopaque, message: []const u8) Queue.Error!void {
            const self = from(ctx);
            if (self.failure != null) return error.QueueDown;

            var words: Words = @splat(0);
            @memcpy(std.mem.asBytes(&words)[0..self.message_bytes], message);
            switch (api.send(self.handle, &words, qapi.Wait.none)) {
                qapi.Status.success => {},
                qapi.Status.queue_full => return error.QueueFull,
                else => |status| return self.fail(status),
            }
        }

        fn receive(ctx: *anyopaque, into: []u8) Queue.Error!bool {
            const self = from(ctx);
            if (self.failure != null) return error.QueueDown;

            var words: Words = undefined;
            switch (api.receive(self.handle, &words, qapi.Wait.none)) {
                qapi.Status.success => {},
                qapi.Status.queue_empty => return false,
                else => |status| return self.fail(status),
            }
            @memcpy(into, std.mem.asBytes(&words)[0..self.message_bytes]);
            return true;
        }

        const Counts = struct { waiting: qapi.Ulong, free: qapi.Ulong };

        /// Ask `fw_rtos` how full the queue is. Null, with the failure kept,
        /// if it will not say.
        fn counts(self: *Self) ?Counts {
            if (self.failure != null) return null;
            var got: Counts = .{ .waiting = 0, .free = 0 };
            const queue_ptr = self.handle;
            const status = api.info_get(queue_ptr, null, &got.waiting, &got.free, null, null, null);
            if (status == qapi.Status.success) return got;
            self.failure = status;
            return null;
        }

        /// One, not zero, when the queue is down: the caller then tries to
        /// receive and is told `QueueDown`, where a zero would read as an
        /// empty queue for ever.
        fn waiting(ctx: *anyopaque) usize {
            return if (from(ctx).counts()) |got| got.waiting else 1;
        }

        /// Likewise for a send: room is claimed, so the caller tries and is
        /// told `QueueDown`, where a zero would read as a full queue.
        fn free(ctx: *anyopaque) usize {
            return if (from(ctx).counts()) |got| got.free else std.math.maxInt(usize);
        }
    };
}

test "a message size fw_rtos cannot have is refused when the binding is built" {
    var storage: [16]u32 = undefined;
    var kernel = FakeQueue.init(&storage, 1);
    for ([_]usize{ 0, 1, 2, 3, 5, 6, 7, 62, 63, 65, 68, 128 }) |bytes| {
        try testing.expectError(error.BadMessageSize, TestRtosQueue.init(kernel.handle(), bytes));
    }
    var bytes: usize = 4;
    while (bytes <= 64) : (bytes += 4) {
        const bound = try TestRtosQueue.init(kernel.handle(), bytes);
        try testing.expectEqual(bytes, bound.message_bytes);
    }
}

test "the queue reports the message size it was bound with" {
    var bench: Bench = .{};
    try bench.init();
    try testing.expectEqual(@as(usize, test_msg_bytes), bench.bound.queue().message_bytes);
}

test "a send puts the message on the fw_rtos queue, byte for byte" {
    var bench: Bench = .{};
    try bench.init();
    try bench.bound.queue().send("abcdefgh");
    try testing.expectEqual(@as(usize, 1), bench.kernel.count);
    try testing.expectEqualSlices(u8, "abcdefgh", std.mem.sliceAsBytes(bench.kernel.message(0)));
}

test "a receive takes the oldest message, byte for byte" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    try queue.send("first!!!");
    try queue.send("second!!");

    var got: [test_msg_bytes]u8 = undefined;
    try testing.expect(try queue.receive(&got));
    try testing.expectEqualSlices(u8, "first!!!", &got);
    try testing.expect(try queue.receive(&got));
    try testing.expectEqualSlices(u8, "second!!", &got);
}

test "the counts are fw_rtos's own" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    try testing.expectEqual(@as(usize, 0), queue.waiting());
    try testing.expectEqual(@as(usize, test_depth), queue.free());
    try queue.send("abcdefgh");
    try testing.expectEqual(@as(usize, 1), queue.waiting());
    try testing.expectEqual(@as(usize, test_depth - 1), queue.free());
}

test "a full queue is QueueFull: nothing is lost and the queue is not down" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    for (0..test_depth) |_| try queue.send("abcdefgh");
    try testing.expectError(error.QueueFull, queue.send("12345678"));
    try testing.expectEqual(@as(usize, test_depth), bench.kernel.count);
    try testing.expectEqual(null, bench.bound.failure);

    var got: [test_msg_bytes]u8 = undefined;
    try testing.expect(try queue.receive(&got));
    try queue.send("12345678");
}

test "an empty queue is no message, and the buffer is left alone" {
    var bench: Bench = .{};
    try bench.init();
    var got: [test_msg_bytes]u8 = @splat(0x7E);
    try testing.expect(!try bench.bound.queue().receive(&got));
    for (got) |byte| try testing.expectEqual(@as(u8, 0x7E), byte);
    try testing.expectEqual(null, bench.bound.failure);
}

test "any other status on send takes the queue down and is not retried" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    bench.kernel.force_send = FakeStatus.deleted;

    try testing.expectError(error.QueueDown, queue.send("abcdefgh"));
    try testing.expectEqual(FakeStatus.deleted, bench.bound.failure.?);
    try testing.expectEqual(@as(usize, 1), bench.kernel.sends);
    try testing.expectEqual(@as(usize, 0), bench.kernel.count);

    // fw_rtos would take the next one. The binding does not ask.
    bench.kernel.force_send = null;
    var got: [test_msg_bytes]u8 = undefined;
    try testing.expectError(error.QueueDown, queue.send("abcdefgh"));
    try testing.expectError(error.QueueDown, queue.receive(&got));
    try testing.expectEqual(@as(usize, 1), bench.kernel.sends);
    try testing.expectEqual(@as(usize, 0), bench.kernel.receives);
}

test "any other status on receive takes the queue down and hands nothing over" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    try queue.send("abcdefgh");
    bench.kernel.force_receive = FakeStatus.queue_error;

    var got: [test_msg_bytes]u8 = @splat(0x7E);
    try testing.expectError(error.QueueDown, queue.receive(&got));
    for (got) |byte| try testing.expectEqual(@as(u8, 0x7E), byte);
    try testing.expectEqual(FakeStatus.queue_error, bench.bound.failure.?);
    try testing.expectEqual(@as(usize, 1), bench.kernel.count);
}

test "a deleted queue is down from whichever call finds it first" {
    var bench: Bench = .{};
    try bench.init();
    bench.kernel.delete();
    try testing.expectError(error.QueueDown, bench.bound.queue().send("abcdefgh"));
    try testing.expectEqual(FakeStatus.queue_error, bench.bound.failure.?);
}

test "a count fw_rtos refuses to give is reported by the next send or receive" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    bench.kernel.force_info = FakeStatus.queue_error;

    // Neither count reads as "nothing to do", so the caller goes on to
    // the call that can tell it what happened.
    try testing.expect(queue.free() != 0);
    try testing.expect(queue.waiting() != 0);
    try testing.expectEqual(@as(usize, 1), bench.kernel.infos);
    var got: [test_msg_bytes]u8 = undefined;
    try testing.expectError(error.QueueDown, queue.send("abcdefgh"));
    try testing.expectError(error.QueueDown, queue.receive(&got));
    try testing.expectEqual(@as(usize, 0), bench.kernel.sends);
}

test "clear forgets the failure once the queue has been dealt with" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    bench.kernel.force_send = FakeStatus.deleted;
    try testing.expectError(error.QueueDown, queue.send("abcdefgh"));

    bench.kernel.force_send = null;
    bench.bound.clear();
    try testing.expectEqual(null, bench.bound.failure);
    try queue.send("abcdefgh");
    try testing.expectEqual(@as(usize, 1), queue.waiting());
}

test "every call into fw_rtos is made without waiting" {
    // The fake answers a wait option other than Wait.none with
    // wait error, which the binding would turn into QueueDown.
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    var got: [test_msg_bytes]u8 = undefined;
    try queue.send("abcdefgh");
    try testing.expect(try queue.receive(&got));
    try testing.expect(!try queue.receive(&got));
    try testing.expectEqual(null, bench.bound.failure);
}

test "fw_rtos is handed whole aligned test_words, whatever the caller's buffer" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    var odd: [test_msg_bytes + 1]u8 align(4) = undefined;
    @memcpy(odd[1..], "abcdefgh");

    try queue.send(odd[1..]);
    @memset(&odd, 0);
    try testing.expect(try queue.receive(odd[1..]));
    try testing.expectEqualSlices(u8, "abcdefgh", odd[1..]);
    try testing.expectEqual(null, bench.bound.failure);
}

test "the largest fw_rtos message goes through whole" {
    var storage: [2 * 16]u32 = undefined;
    var kernel = FakeQueue.init(&storage, 16);
    var bound = try TestRtosQueue.init(kernel.handle(), 64);
    var sent: [64]u8 = undefined;
    for (&sent, 0..) |*byte, i| byte.* = @intCast(i);

    try bound.queue().send(&sent);
    var got: [64]u8 = undefined;
    try testing.expect(try bound.queue().receive(&got));
    try testing.expectEqualSlices(u8, &sent, &got);
}

test "kernel binding handles large host pointer handles without intCast panic" {
    const rtos_rpc = @import("fw_rpc_rtos.zig");
    const Stub = struct {
        last_qid: u32 = 0,
        fn sendFn(ctx: *anyopaque, qid: u32, _: [*]const u8, _: u32) i32 {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.last_qid = qid;
            return qapi.ReturnCode.failed;
        }
        fn recvFn(_: *anyopaque, _: u32, _: [*]u8, _: u32) i32 {
            return qapi.ReturnCode.failed;
        }
        fn infoFn(_: *anyopaque, _: u32, _: *u32, _: *u32) i32 {
            return qapi.ReturnCode.failed;
        }
    };
    var stub: Stub = .{};
    const prev_vt = rtos_rpc.kernel.bound_vtable;
    defer rtos_rpc.kernel.bound_vtable = prev_vt;
    rtos_rpc.kernel.bind(.{
        .ctx = &stub,
        .send = &Stub.sendFn,
        .receive = &Stub.recvFn,
        .info_get = &Stub.infoFn,
    }, 8);

    var dummy: u64 = 0;
    const status = rtos_rpc.kernel.api.send(&dummy, &dummy, rtos_rpc.Wait.none);
    try testing.expectEqual(rtos_rpc.Status.failure, status);
    if (@sizeOf(usize) > 4 and @intFromPtr(&dummy) > std.math.maxInt(u32)) {
        try testing.expectEqual(std.math.maxInt(u32), stub.last_qid);
    }
}

test "api.decodeReturnCode and statusFromReturnCode map all status cases" {
    try qapi.decodeReturnCode(qapi.ReturnCode.ok);
    try testing.expectError(error.QueueEmpty, qapi.decodeReturnCode(qapi.ReturnCode.queue_empty));
    try testing.expectError(error.QueueFull, qapi.decodeReturnCode(qapi.ReturnCode.queue_full));
    try testing.expectError(error.Failed, qapi.decodeReturnCode(qapi.ReturnCode.failed));
    try testing.expectEqual(qapi.Status.success, qapi.statusFromReturnCode(qapi.ReturnCode.ok));
    try testing.expectEqual(qapi.Status.queue_empty, qapi.statusFromReturnCode(qapi.ReturnCode.queue_empty));
    try testing.expectEqual(qapi.Status.queue_full, qapi.statusFromReturnCode(qapi.ReturnCode.queue_full));
    try testing.expectEqual(qapi.Status.failure, qapi.statusFromReturnCode(qapi.ReturnCode.failed));
}

const testing = std.testing;
const TestRtosQueue = RtosQueue(fake_api);
const test_words = 2;
const test_msg_bytes = test_words * 4;
const test_depth = 4;
const Bench = struct {
    storage: [test_depth * test_words]u32 = undefined,
    kernel: FakeQueue = undefined,
    bound: TestRtosQueue = undefined,

    fn init(self: *Bench) !void {
        self.kernel = FakeQueue.init(&self.storage, test_words);
        self.bound = try TestRtosQueue.init(self.kernel.handle(), test_msg_bytes);
    }
};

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
