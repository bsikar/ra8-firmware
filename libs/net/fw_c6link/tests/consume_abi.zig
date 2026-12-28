//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `priv_c6link_rpc_consume` decodes real TLV + protobuf bytes via `codec_rpc`.

const std = @import("std");
const c6proto = @import("c6proto");
const lib = @import("c6link_lib");
const consume_abi = lib.consume;
const c = @import("c6link_rpc_h");

const schema = c6proto.schema;
const codec_rpc = c6proto.codec_rpc;

const Seen = struct {
    takes: usize = 0,
    emits: usize = 0,
};

var seen: Seen = .{};
var wire_buf: [256]u8 = @splat(0);
var wire_len: u16 = 0;

fn onEvent(_: ?*anyopaque, _: ?*const c.Event) callconv(.c) void {
    seen.emits += 1;
}

fn take(_: ?*anyopaque, _: ?*const anyopaque) callconv(.c) c.Ra8Err {
    seen.takes += 1;
    return 0x1234;
}

fn stageMsg(msg: *const schema.RpcMessage) !void {
    const packed_len = try codec_rpc.encodedRpcSize(msg);
    const body_at = lib.tlv.open(&wire_buf, @intCast(packed_len)) orelse return error.TlvOverflow;
    const enc = try codec_rpc.encodeRpc(msg, wire_buf[body_at..]);
    wire_len = @intCast(body_at + enc.len);
}

test "event is decoded, counted and emitted without stopping pump" {
    seen = .{};
    const msg = schema.RpcMessage.initEvent(0, .{ .esp_init = .{ .cp_reset_reason = 3 } });
    try stageMsg(&msg);
    var link = std.mem.zeroes(c.Link);
    var stats = std.mem.zeroes(c.Stats);
    link.stats = &stats;
    link.event_cb = onEvent;
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(usize, 1), seen.emits);
    try std.testing.expectEqual(@as(u32, 1), stats.rpc_in);
    try std.testing.expectEqual(@as(u32, 0), stats.undecodable);
}

test "matching response satisfies wait; foreign response does not" {
    seen = .{};
    const msg = schema.RpcMessage.initResp(9, .{ .wifi_start = .{ .resp = 0 } });
    try stageMsg(&msg);
    var link = std.mem.zeroes(c.Link);
    var stats = std.mem.zeroes(c.Stats);
    link.stats = &stats;
    link.wait = .{ .uid = 9, .resp_id = @backingInt(schema.RpcId.resp_wifi_start), .take = take, .armed = true };
    try std.testing.expect(consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(usize, 1), seen.takes);
    try std.testing.expect(link.wait.satisfied);
    try std.testing.expectEqual(@as(c.Ra8Err, 0x1234), link.wait.result);

    seen = .{};
    link.wait = .{ .uid = 99, .resp_id = @backingInt(schema.RpcId.resp_wifi_start), .take = take, .armed = true };
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(usize, 0), seen.takes);
}

test "request, corrupt protobuf, bad envelope and nulls are safe" {
    var link = std.mem.zeroes(c.Link);
    var stats = std.mem.zeroes(c.Stats);
    link.stats = &stats;

    seen = .{};
    const req = schema.RpcMessage.initCmd(1, .wifi_start);
    try stageMsg(&req);
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(u32, 1), stats.undecodable);

    seen = .{};
    const body_at = lib.tlv.open(&wire_buf, 1).?;
    wire_buf[body_at] = 0xFF;
    wire_len = body_at + 1;
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(u32, 2), stats.undecodable);

    @memset(&wire_buf, 0);
    wire_len = 8;
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(u32, 3), stats.undecodable);

    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(null, &wire_buf, 1));
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, null, 0));
}
