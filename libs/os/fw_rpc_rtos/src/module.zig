//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The RTOS queue services as code inside a module reaches them: through a
//! caller-supplied `Dispatcher` (for host unit tests) or via `moduleDispatcher`
//! forwarding over `fw_rtos` `SVC #2` (`queue_create`, `queue_send`,
//! `queue_recv`, `queue_info`).

const std = @import("std");
const builtin = @import("builtin");
const qapi = @import("api.zig");

const is_armv8m_target = builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

pub const Dispatcher = *const fn (
    request: qapi.Ulong,
    param_1: qapi.Ulong,
    param_2: qapi.Ulong,
    param_3: qapi.Ulong,
) qapi.Ulong;

pub const Request = struct {
    pub const queue_info_get: qapi.Ulong = 38;
    pub const queue_receive: qapi.Ulong = 42;
    pub const queue_send: qapi.Ulong = 43;
};

pub const Extra = struct {
    pub const enqueued = 0;
    pub const available_storage = 1;
    pub const first_suspended = 2;
    pub const suspended_count = 3;
    pub const next_queue = 4;
    pub const words = 5;
};

pub const QueueRef = struct {
    dispatcher: Dispatcher,
    queue: *anyopaque,

    pub fn handle(self: *QueueRef) qapi.Handle {
        return self;
    }
};

pub const api: qapi.Api = .{ .send = send, .receive = receive, .info_get = infoGet };

const SvcKind = enum(u32) {
    queue_send = 6,
    queue_recv = 7,
    queue_info = 13,
    queue_create = 14,
};

const SvcError = error{
    UnsupportedTarget,
};

fn invokeSvc(kind: SvcKind, arg0: u32, arg1: u32, arg2: u32) SvcError!i32 {
    if (comptime !is_armv8m_target) return error.UnsupportedTarget;
    return asm volatile ("svc #2"
        : [ret] "={r0}" (-> i32),
        : [k] "{r0}" (@backingInt(kind)),
          [a0] "{r1}" (arg0),
          [a1] "{r2}" (arg1),
          [a2] "{r3}" (arg2),
        : .{ .memory = true, .r12 = true, .lr = true });
}

/// Allocate a kernel-managed RMOD IPC queue via `SVC #2` (`SyscallKind.queue_create = 14`),
/// returning a non-null `Handle` (`qid + 1`) or `null` on failure.
pub fn moduleCreateQueue(msg_bytes: u32) ?*anyopaque {
    const qid = invokeSvc(.queue_create, msg_bytes, 0, 0) catch return null;
    if (qid < 0) return null;
    return @ptrFromInt(@as(usize, @intCast(qid)) + 1);
}

const ModuleQueueInfo = extern struct {
    enqueued: u32 = 0,
    available: u32 = 0,
};

fn mapSvcCall(kind: SvcKind, arg0: u32, arg1: u32, arg2: u32) qapi.Ulong {
    const rc = invokeSvc(kind, arg0, arg1, arg2) catch return qapi.Status.failure;
    return qapi.statusFromReturnCode(rc);
}

/// Returns a `Dispatcher` backed by `fw_rtos` `SVC #2` syscalls for
/// queues with fixed `msg_bytes` messages.
pub fn moduleDispatcher(comptime msg_bytes: u32) Dispatcher {
    const S = struct {
        fn dispatch(request: qapi.Ulong, p1: qapi.Ulong, p2: qapi.Ulong, p3: qapi.Ulong) qapi.Ulong {
            const qid: u32 = if (p1 > 0) std.math.cast(u32, p1 - 1) orelse return qapi.Status.failure else return qapi.Status.failure;
            switch (request) {
                Request.queue_send => {
                    if (p2 == 0) return qapi.Status.failure;
                    const p2_u32 = std.math.cast(u32, p2) orelse return qapi.Status.failure;
                    return mapSvcCall(.queue_send, qid, p2_u32, msg_bytes);
                },
                Request.queue_receive => {
                    if (p2 == 0) return qapi.Status.failure;
                    const p2_u32 = std.math.cast(u32, p2) orelse return qapi.Status.failure;
                    return mapSvcCall(.queue_recv, qid, p2_u32, msg_bytes);
                },
                Request.queue_info_get => {
                    const p3_addr = std.math.cast(usize, p3) orelse return qapi.Status.failure;
                    if (p3_addr == 0 or (p3_addr % @alignOf(qapi.Ulong)) != 0) return qapi.Status.failure;
                    const extra: *[Extra.words]qapi.Ulong = @ptrFromInt(p3_addr);
                    var info = ModuleQueueInfo{};
                    const info_addr = std.math.cast(u32, @intFromPtr(&info)) orelse return qapi.Status.failure;
                    const rc = invokeSvc(.queue_info, qid, info_addr, 0) catch return qapi.Status.failure;
                    qapi.decodeReturnCode(rc) catch return qapi.Status.failure;
                    if (extra[Extra.enqueued] != 0) {
                        const ea = std.math.cast(usize, extra[Extra.enqueued]) orelse return qapi.Status.failure;
                        if ((ea % @alignOf(qapi.Ulong)) != 0) return qapi.Status.failure;
                        const out: *qapi.Ulong = @ptrFromInt(ea);
                        out.* = info.enqueued;
                    }
                    if (extra[Extra.available_storage] != 0) {
                        const aa = std.math.cast(usize, extra[Extra.available_storage]) orelse return qapi.Status.failure;
                        if ((aa % @alignOf(qapi.Ulong)) != 0) return qapi.Status.failure;
                        const out: *qapi.Ulong = @ptrFromInt(aa);
                        out.* = info.available;
                    }
                    return qapi.Status.success;
                },
                else => return qapi.Status.failure,
            }
        }
    };
    return &S.dispatch;
}

fn from(handle: qapi.Handle) *const QueueRef {
    return @ptrCast(@alignCast(handle));
}

fn word(pointer: anytype) qapi.Ulong {
    return @intCast(@intFromPtr(pointer));
}

fn send(handle: qapi.Handle, source: *anyopaque, wait: qapi.Ulong) qapi.Uint {
    const ref = from(handle);
    return @truncate(ref.dispatcher(Request.queue_send, word(ref.queue), word(source), wait));
}

fn receive(handle: qapi.Handle, destination: *anyopaque, wait: qapi.Ulong) qapi.Uint {
    const ref = from(handle);
    return @truncate(ref.dispatcher(Request.queue_receive, word(ref.queue), word(destination), wait));
}

fn infoGet(
    handle: qapi.Handle,
    name: ?*?[*:0]u8,
    enqueued: ?*qapi.Ulong,
    available_storage: ?*qapi.Ulong,
    first_suspended: ?*?*anyopaque,
    suspended_count: ?*qapi.Ulong,
    next_queue: ?*?*anyopaque,
) qapi.Uint {
    const ref = from(handle);
    var extra: [Extra.words]qapi.Ulong = undefined;
    extra[Extra.enqueued] = word(enqueued);
    extra[Extra.available_storage] = word(available_storage);
    extra[Extra.first_suspended] = word(first_suspended);
    extra[Extra.suspended_count] = word(suspended_count);
    extra[Extra.next_queue] = word(next_queue);
    return @truncate(ref.dispatcher(Request.queue_info_get, word(ref.queue), word(name), word(&extra)));
}

test "request numbers match the fw_rtos module ABI for the three services" {
    try testing.expectEqual(@as(qapi.Ulong, 38), mod_self.Request.queue_info_get);
    try testing.expectEqual(@as(qapi.Ulong, 42), mod_self.Request.queue_receive);
    try testing.expectEqual(@as(qapi.Ulong, 43), mod_self.Request.queue_send);
}

test "the handle is the reference, and the reference names the queue" {
    var bench: Bench = .{};
    try bench.init();
    try testing.expectEqual(@intFromPtr(&bench.ref), @intFromPtr(bench.ref.handle()));
    try testing.expectEqual(@intFromPtr(&bench.kernel), @intFromPtr(bench.ref.queue));
}

test "send is request 43 with the queue, the message and the wait option" {
    var bench: Bench = .{};
    try bench.init();
    var message: [test_words]u32 align(4) = .{ 0x11111111, 0x22222222 };
    // A wait of seven ticks, to see it arrive. The fake service refuses to
    // wait, and its refusal is what comes back.
    const status = mod_self.api.send(bench.ref.handle(), &message, 7);
    try testing.expectEqual(FakeStatus.wait_error, status);

    const call = dispLast();
    try testing.expectEqual(@as(usize, 1), dispCalls().len);
    try testing.expectEqual(mod_self.Request.queue_send, call.request);
    try testing.expectEqual(bench.queueWord(), call.params[0]);
    try testing.expectEqual(address(&message), call.params[1]);
    try testing.expectEqual(@as(qapi.Ulong, 7), call.params[2]);
}

test "receive is request 42 with the queue, the destination and the wait option" {
    var bench: Bench = .{};
    try bench.init();
    var message: [test_words]u32 align(4) = undefined;
    const status = mod_self.api.receive(bench.ref.handle(), &message, qapi.Wait.none);
    try testing.expectEqual(qapi.Status.queue_empty, status);

    const call = dispLast();
    try testing.expectEqual(@as(usize, 1), dispCalls().len);
    try testing.expectEqual(mod_self.Request.queue_receive, call.request);
    try testing.expectEqual(bench.queueWord(), call.params[0]);
    try testing.expectEqual(address(&message), call.params[1]);
    try testing.expectEqual(qapi.Wait.none, call.params[2]);
}

test "info_get is request 38 with the queue, the name and five more in an array" {
    var bench: Bench = .{};
    try bench.init();
    var name: ?[*:0]u8 = null;
    var enqueued: qapi.Ulong = 99;
    var available: qapi.Ulong = 99;
    var suspended: qapi.Ulong = 99;
    var first: ?*anyopaque = null;
    var next: ?*anyopaque = null;
    // The fake service takes only the two counts, so it is told to answer
    // without looking; this is about where each pointer lands on the way.
    bench.kernel.force_info = qapi.Status.success;
    _ = mod_self.api.info_get(
        bench.ref.handle(),
        &name,
        &enqueued,
        &available,
        &first,
        &suspended,
        &next,
    );

    const call = dispLast();
    try testing.expectEqual(mod_self.Request.queue_info_get, call.request);
    try testing.expectEqual(bench.queueWord(), call.params[0]);
    try testing.expectEqual(address(&name), call.params[1]);
    try testing.expect(call.params[2] != 0);
    const extra = disp_last_extra;
    try testing.expectEqual(address(&enqueued), extra[0]);
    try testing.expectEqual(address(&available), extra[1]);
    try testing.expectEqual(address(&first), extra[2]);
    try testing.expectEqual(address(&suspended), extra[3]);
    try testing.expectEqual(address(&next), extra[4]);
}

test "an output nobody asked for goes to the dispatcher as zero" {
    var bench: Bench = .{};
    try bench.init();
    var enqueued: qapi.Ulong = 99;
    var available: qapi.Ulong = 99;
    const handle = bench.ref.handle();
    const status = mod_self.api.info_get(handle, null, &enqueued, &available, null, null, null);
    try testing.expectEqual(qapi.Status.success, status);
    try testing.expectEqual(@as(qapi.Ulong, 0), enqueued);
    try testing.expectEqual(@as(qapi.Ulong, test_depth), available);

    try testing.expectEqual(@as(qapi.Ulong, 0), dispLast().params[1]);
    const extra = disp_last_extra;
    try testing.expectEqual(address(&enqueued), extra[0]);
    try testing.expectEqual(address(&available), extra[1]);
    for (extra[2..]) |extra_word| try testing.expectEqual(@as(qapi.Ulong, 0), extra_word);
}

test "the status that comes back is the one the dispatcher returned" {
    var bench: Bench = .{};
    try bench.init();
    var message: [test_words]u32 align(4) = undefined;
    const handle = bench.ref.handle();
    bench.kernel.force_send = FakeStatus.deleted;
    try testing.expectEqual(FakeStatus.deleted, mod_self.api.send(handle, &message, 0));
    bench.kernel.force_receive = FakeStatus.queue_error;
    try testing.expectEqual(FakeStatus.queue_error, mod_self.api.receive(handle, &message, 0));
}

test "a bound queue sends and receives through the dispatcher, without waiting" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    try queue.send("abcdefgh");
    try testing.expectEqualSlices(u8, "abcdefgh", std.mem.sliceAsBytes(bench.kernel.message(0)));
    try testing.expectEqual(@as(usize, 1), queue.waiting());
    try testing.expectEqual(@as(usize, test_depth - 1), queue.free());

    var got: [test_msg_bytes]u8 = undefined;
    try testing.expect(try queue.receive(&got));
    try testing.expectEqualSlices(u8, "abcdefgh", &got);

    // Nothing reached the fake kernel except through the dispatcher, and
    // every send and receive carried Wait.none.
    const requests = [_]qapi.Ulong{
        mod_self.Request.queue_send,
        mod_self.Request.queue_info_get,
        mod_self.Request.queue_info_get,
        mod_self.Request.queue_receive,
    };
    try testing.expectEqual(requests.len, dispCalls().len);
    for (requests, dispCalls()) |request, call| {
        try testing.expectEqual(request, call.request);
        try testing.expectEqual(bench.queueWord(), call.params[0]);
    }
    try testing.expectEqual(qapi.Wait.none, dispCalls()[0].params[2]);
    try testing.expectEqual(qapi.Wait.none, dispCalls()[3].params[2]);
}

test "a full queue is QueueFull and an empty one is no message, as on the resident side" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    var got: [test_msg_bytes]u8 = @splat(0x7E);
    try testing.expect(!try queue.receive(&got));
    for (got) |byte| try testing.expectEqual(@as(u8, 0x7E), byte);

    for (0..test_depth) |_| try queue.send("abcdefgh");
    try testing.expectError(error.QueueFull, queue.send("12345678"));
    try testing.expectEqual(@as(usize, test_depth), bench.kernel.count);
    try testing.expectEqual(null, bench.bound.failure);
}

test "any other status takes the queue down and the dispatcher is not asked again" {
    var bench: Bench = .{};
    try bench.init();
    const queue = bench.bound.queue();
    bench.kernel.force_send = FakeStatus.deleted;
    try testing.expectError(error.QueueDown, queue.send("abcdefgh"));
    try testing.expectEqual(FakeStatus.deleted, bench.bound.failure.?);

    bench.kernel.force_send = null;
    const asked = dispCalls().len;
    var got: [test_msg_bytes]u8 = undefined;
    try testing.expectError(error.QueueDown, queue.send("abcdefgh"));
    try testing.expectError(error.QueueDown, queue.receive(&got));
    try testing.expect(queue.waiting() != 0);
    try testing.expectEqual(asked, dispCalls().len);

    bench.bound.clear();
    try queue.send("abcdefgh");
}

test "moduleCreateQueue returns null and moduleDispatcher fails cleanly on host" {
    try testing.expectEqual(@as(?*anyopaque, null), mod_self.moduleCreateQueue(8));
    const disp = mod_self.moduleDispatcher(8);
    try testing.expectEqual(@as(qapi.Ulong, qapi.Status.failure), disp(mod_self.Request.queue_send, 0, 0, 0));
    try testing.expectEqual(@as(qapi.Ulong, qapi.Status.failure), disp(999, 1, 0, 0));
}

test "a request the manager does not serve takes the queue down too" {
    var bench: Bench = .{};
    try bench.init();
    // A dispatcher that serves nothing: every request is Status.failure.
    const Deaf = struct {
        fn dispatch(_: qapi.Ulong, _: qapi.Ulong, _: qapi.Ulong, _: qapi.Ulong) qapi.Ulong {
            return disp_not_available;
        }
    };
    bench.ref.dispatcher = Deaf.dispatch;
    try testing.expectError(error.QueueDown, bench.bound.queue().send("abcdefgh"));
    try testing.expectEqual(disp_not_available, bench.bound.failure.?);
}

const testing = std.testing;
const rpc = @import("fw_rpc");
const rpc_rtos = @import("fw_rpc_rtos.zig");
const mod_self = @This();
const RtosQueue = rpc_rtos.RtosQueue(mod_self.api);
const test_words = 2;
const test_msg_bytes = test_words * 4;
const test_depth = 4;
const Bench = struct {
    storage: [test_depth * test_words]u32 = undefined,
    kernel: FakeQueue = undefined,
    ref: mod_self.QueueRef = undefined,
    bound: RtosQueue = undefined,

    fn init(self: *Bench) !void {
        dispClear();
        self.kernel = FakeQueue.init(&self.storage, test_words);
        self.ref = .{ .dispatcher = dispDispatch, .queue = self.kernel.handle() };
        self.bound = try RtosQueue.init(self.ref.handle(), test_msg_bytes);
    }

    /// The opaque queue as the word the dispatcher should be given.
    fn queueWord(self: *Bench) qapi.Ulong {
        return @intCast(@intFromPtr(self.kernel.handle()));
    }
};

fn address(pointer: anytype) qapi.Ulong {
    return @intCast(@intFromPtr(pointer));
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
