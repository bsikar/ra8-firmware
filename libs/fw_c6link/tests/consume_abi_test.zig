//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `priv_c6link_rpc_consume` decodes real protobuf bytes via `codec_rpc`.

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const consume_abi = @import("consume_abi");
const c = @import("c6link_rpc_h");

const schema = ra8_c6proto.schema;
const codec_rpc = ra8_c6proto.codec_rpc;

const Seen = struct {
    envelope_ok: bool = true,
    answers: bool = false,
    takes: usize = 0,
    emits: usize = 0,
    answers_args: [5]u32 = .{ 0, 0, 0, 0, 0 },
};

var seen: Seen = .{};
var wire_buf: [256]u8 = @splat(0);
var wire_len: u16 = 0;

export fn priv_c6link_tlv_body(payload: [*c]const u8, len: u16, proto_len: [*c]u16) callconv(.c) [*c]const u8 {
    _ = payload;
    _ = len;
    if (!seen.envelope_ok) return null;
    proto_len.* = wire_len;
    return &wire_buf;
}

export fn priv_c6link_rpc_answers(armed: bool, wait_uid: u32, wait_resp_id: u32, msg_uid: u32, msg_id: u32) callconv(.c) bool {
    seen.answers_args = .{ @intFromBool(armed), wait_uid, wait_resp_id, msg_uid, msg_id };
    return seen.answers;
}

export fn priv_c6link_emit(link: ?*c.fw_c6link_t, ev: ?*const c.fw_c6link_event_t) callconv(.c) void {
    _ = link;
    _ = ev;
    seen.emits += 1;
}

fn take(_: ?*anyopaque, _: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    seen.takes += 1;
    return 0x1234;
}

fn stageMsg(msg: *const schema.RpcMessage) !void {
    const enc = try codec_rpc.encodeRpc(msg, &wire_buf);
    wire_len = @intCast(enc.len);
}

test "event is decoded, counted and emitted without stopping pump" {
    seen = .{};
    const msg = schema.RpcMessage.initEvent(0, .{ .esp_init = .{ .cp_reset_reason = 3 } });
    try stageMsg(&msg);
    var link = std.mem.zeroes(c.fw_c6link_t);
    var stats = std.mem.zeroes(c.fw_c6link_stats_t);
    link.stats = &stats;
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(usize, 1), seen.emits);
    try std.testing.expectEqual(@as(u32, 1), stats.rpc_in);
    try std.testing.expectEqual(@as(u32, 0), stats.undecodable);
}

test "matching response satisfies wait; foreign response does not" {
    seen = .{ .answers = true };
    const msg = schema.RpcMessage.initResp(9, .{ .wifi_start = .{ .resp = 0 } });
    try stageMsg(&msg);
    var link = std.mem.zeroes(c.fw_c6link_t);
    var stats = std.mem.zeroes(c.fw_c6link_stats_t);
    link.stats = &stats;
    link.wait = .{ .uid = 9, .resp_id = @backingInt(schema.RpcId.resp_wifi_start), .take = take, .armed = true };
    try std.testing.expect(consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(usize, 1), seen.takes);
    try std.testing.expect(link.wait.satisfied);
    try std.testing.expectEqual(@as(c.ra8_err_t, 0x1234), link.wait.result);
    const want = [5]u32{ 1, 9, @backingInt(schema.RpcId.resp_wifi_start), 9, @backingInt(schema.RpcId.resp_wifi_start) };
    try std.testing.expectEqual(want, seen.answers_args);

    seen = .{ .answers = false };
    link.wait = .{ .uid = 9, .take = take, .armed = true };
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(usize, 0), seen.takes);
}

test "request, corrupt protobuf, bad envelope and nulls are safe" {
    var link = std.mem.zeroes(c.fw_c6link_t);
    var stats = std.mem.zeroes(c.fw_c6link_stats_t);
    link.stats = &stats;

    seen = .{};
    const req = schema.RpcMessage.initCmd(1, .wifi_start);
    try stageMsg(&req);
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(u32, 1), stats.undecodable);

    seen = .{};
    wire_buf[0] = 0xFF;
    wire_len = 1;
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(u32, 2), stats.undecodable);

    seen = .{ .envelope_ok = false };
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, &wire_buf, wire_len));
    try std.testing.expectEqual(@as(u32, 3), stats.undecodable);

    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(null, &wire_buf, 1));
    try std.testing.expect(!consume_abi.priv_c6link_rpc_consume(&link, null, 0));
}
