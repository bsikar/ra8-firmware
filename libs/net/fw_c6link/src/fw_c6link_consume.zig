//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Control-plane RPC consumer: unwrap one TLV payload, decode it on the stack
//! via zero-allocation `c6proto.codec_rpc`, and either satisfy the outstanding
//! wait, dispatch an event, or count it as undecodable.

const builtin = @import("builtin");
const c6proto = @import("c6proto");
const event = @import("fw_c6link_event.zig");
const header = @import("c6link_rpc_api.zig");
const rpc_wait = @import("internal/rpc_wait.zig");
const tlv = @import("internal/tlv.zig");

const c = header.c;
const schema = c6proto.schema;
const codec_rpc = c6proto.codec_rpc;

pub const TestHook = *const fn (link: *c.Link, payload: []const u8) bool;
pub var test_hook: ?TestHook = null;

fn countUndecodable(link: *c.Link) void {
    if (link.stats) |stats| stats.*.undecodable +%= 1;
}

fn answer(link: *c.Link, msg: *const schema.RpcMessage) bool {
    const wait = &link.wait;
    if (!rpc_wait.answers(
        .{ .uid = wait.uid, .resp_id = wait.resp_id, .armed = wait.armed },
        .{ .uid = msg.uid, .msg_id = @backingInt(msg.msg_id) },
    )) {
        return false;
    }
    const take = wait.take orelse return false;
    wait.result = take(wait.take_ctx, msg);
    wait.satisfied = true;
    return true;
}

fn route(link: *c.Link, msg: *const schema.RpcMessage) bool {
    switch (msg.msg_type) {
        .event => event.dispatch(link, msg),
        .resp => return answer(link, msg),
        else => countUndecodable(link),
    }
    return false;
}

/// Direct Zig entry point: decode one control-plane payload slice and act on it.
pub fn consume(link: *c.Link, payload: []const u8) bool {
    if (comptime builtin.is_test) {
        if (test_hook) |hook| return hook(link, payload);
    }
    const proto = tlv.body(payload) orelse {
        countUndecodable(link);
        return false;
    };
    const msg = codec_rpc.decodeRpc(proto) catch {
        countUndecodable(link);
        return false;
    };
    if (link.stats) |stats| stats.*.rpc_in +%= 1;
    return route(link, &msg);
}

/// `rpcConsume`: C ABI wrapper over `consume`.
pub fn rpcConsume(link: ?*c.Link, payload: ?[*]const u8, len: u16) bool {
    const handle = link orelse return false;
    const bytes = payload orelse return false;
    return consume(handle, bytes[0..len]);
}

test {
    @import("std").testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const std = @import("std");
    const consume_abi = abi_self;
    const test_tlv_mod = @import("internal/tlv.zig");

    const t_schema = c6proto.schema;
    const t_codec_rpc = c6proto.codec_rpc;

    const Seen = struct {
        takes: usize = 0,
        emits: usize = 0,
    };

    var seen: Seen = .{};
    var wire_buf: [256]u8 = @splat(0);
    var wire_len: u16 = 0;

    fn onEvent(_: ?*anyopaque, _: ?*const c.Event) void {
        seen.emits += 1;
    }

    fn take(_: ?*anyopaque, _: ?*const anyopaque) c.Ra8Err {
        seen.takes += 1;
        return 0x1234;
    }

    fn stageMsg(msg: *const t_schema.RpcMessage) !void {
        const packed_len = try t_codec_rpc.encodedRpcSize(msg);
        const body_at = test_tlv_mod.open(&wire_buf, @intCast(packed_len)) orelse return error.TlvOverflow;
        const enc = try t_codec_rpc.encodeRpc(msg, wire_buf[body_at..]);
        wire_len = @intCast(body_at + enc.len);
    }

    test "event is decoded, counted and emitted without stopping pump" {
        consume_abi.test_hook = null;
        seen = .{};
        const msg = t_schema.RpcMessage.initEvent(0, .{ .esp_init = .{ .cp_reset_reason = 3 } });
        try stageMsg(&msg);
        var link: c.Link = .{};
        var stats: c.Stats = .{};
        link.stats = &stats;
        link.event_cb = onEvent;
        try std.testing.expect(!consume_abi.rpcConsume(&link, &wire_buf, wire_len));
        try std.testing.expectEqual(@as(usize, 1), seen.emits);
        try std.testing.expectEqual(@as(u32, 1), stats.rpc_in);
        try std.testing.expectEqual(@as(u32, 0), stats.undecodable);
    }

    test "matching response satisfies wait; foreign response does not" {
        consume_abi.test_hook = null;
        seen = .{};
        const msg = t_schema.RpcMessage.initResp(9, .{ .wifi_start = .{ .resp = 0 } });
        try stageMsg(&msg);
        var link: c.Link = .{};
        var stats: c.Stats = .{};
        link.stats = &stats;
        link.wait = .{ .uid = 9, .resp_id = @backingInt(t_schema.RpcId.resp_wifi_start), .take = take, .armed = true };
        try std.testing.expect(consume_abi.rpcConsume(&link, &wire_buf, wire_len));
        try std.testing.expectEqual(@as(usize, 1), seen.takes);
        try std.testing.expect(link.wait.satisfied);
        try std.testing.expectEqual(@as(c.Ra8Err, 0x1234), link.wait.result);

        seen = .{};
        link.wait = .{ .uid = 99, .resp_id = @backingInt(t_schema.RpcId.resp_wifi_start), .take = take, .armed = true };
        try std.testing.expect(!consume_abi.rpcConsume(&link, &wire_buf, wire_len));
        try std.testing.expectEqual(@as(usize, 0), seen.takes);
    }

    test "request, corrupt protobuf, bad envelope and nulls are safe" {
        consume_abi.test_hook = null;
        var link: c.Link = .{};
        var stats: c.Stats = .{};
        link.stats = &stats;

        seen = .{};
        const req = t_schema.RpcMessage.initCmd(1, .wifi_start);
        try stageMsg(&req);
        try std.testing.expect(!consume_abi.rpcConsume(&link, &wire_buf, wire_len));
        try std.testing.expectEqual(@as(u32, 1), stats.undecodable);

        seen = .{};
        const body_at = test_tlv_mod.open(&wire_buf, 1).?;
        wire_buf[body_at] = 0xFF;
        wire_len = body_at + 1;
        try std.testing.expect(!consume_abi.rpcConsume(&link, &wire_buf, wire_len));
        try std.testing.expectEqual(@as(u32, 2), stats.undecodable);

        @memset(&wire_buf, 0);
        wire_len = 8;
        try std.testing.expect(!consume_abi.rpcConsume(&link, &wire_buf, wire_len));
        try std.testing.expectEqual(@as(u32, 3), stats.undecodable);

        try std.testing.expect(!consume_abi.rpcConsume(null, &wire_buf, 1));
        try std.testing.expect(!consume_abi.rpcConsume(&link, null, 0));
    }
};
