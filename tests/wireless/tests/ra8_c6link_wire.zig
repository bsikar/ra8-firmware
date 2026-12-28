// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the three pure layers under `fw_c6link` (decode arena,
//! payload header, and TLV envelope).

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const fw_core = @import("fw_core");
const fw_c6link = @import("fw_c6link");
const fw_err = fw_core.err;

const RxView = @typeInfo(@typeInfo(@typeInfo(
    @TypeOf(fw_c6link.lib.wire.frameClassify),
).@"fn".param_types[1].?).optional.child).pointer.child;

const ArenaAllocator = @typeInfo(@typeInfo(@typeInfo(
    @TypeOf(fw_c6link.lib.arena.arenaBind),
).@"fn".param_types[0].?).optional.child).pointer.child;

const BinaryData = @typeInfo(@typeInfo(@typeInfo(
    @TypeOf(fw_c6link.lib.field.copyStr),
).@"fn".param_types[2].?).optional.child).pointer.child;

const test_arena_bytes: usize = 2048;
const payload_len: u16 = 40;
const hdr_len_lo: usize = 2;
const hdr_off_lo: usize = 4;
const hdr_csum_lo: usize = 6;
const alloc_small: usize = 5;
const alloc_pad: usize = 8;
const proto_len: u16 = 7;
const ifnum_one: u8 = 0x10;
const ep_len: usize = 6;
const seq_lo: usize = 8;
const pkt_type: usize = 11;
const odd_extra: usize = 5;
const odd_slack: usize = 8;
const poison: u8 = 0xAA;
const big_len_lo: u8 = 0x40;
const big_len_hi: u8 = 0x06;
const mac_first: u8 = 1;

var test_arena: [test_arena_bytes]u8 align(16) = @splat(0);
var odd_arena: [test_arena_bytes + odd_extra]u8 = @splat(0);
var link: fw_c6link.Link = .{};
var frame: [fw_c6link.types.ra8_c6link_frame_bytes]u8 = @splat(0);

fn errCode(val: anytype) fw_err.Err {
    return @intCast(val);
}

fn noTransfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u16) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = tx;
    _ = len;
    fw_c6link.lib.wire.frameFiller(rx);
    return errCode(fw_err.ok);
}

fn noHandshake(ctx: ?*anyopaque) callconv(.c) bool {
    _ = ctx;
    return false;
}

fn noDelay(ctx: ?*anyopaque, ms: u16) callconv(.c) void {
    _ = ctx;
    _ = ms;
}

fn openTestLink() !void {
    link = .{};
    var cfg: fw_c6link.Cfg = .{};
    cfg.transport.transfer = noTransfer;
    cfg.transport.handshake_active = noHandshake;
    cfg.transport.delay_ms = noDelay;
    cfg.arena = &test_arena;
    cfg.arena_bytes = @intCast(test_arena.len);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_open(&link, &cfg));
}

fn consumeWrappedProto(body: []const u8) !bool {
    try openTestLink();
    var env: [fw_c6link.types.ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    const body_len: u16 = @intCast(body.len);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.lib.wire.tlvOpen(&env, env.len, body_len, &body_at));
    const val_off: usize = @intCast(@as(u16, 3));
    @memcpy(env[val_off .. val_off + ep_len], "RPCEvt");
    @memcpy(env[body_at .. body_at + body.len], body);
    const full: u16 = body_at + body_len;
    const consumed = fw_c6link.lib.consume.rpcConsume(&link, &env, full);
    try std.testing.expectEqual(@as(u32, 0), link.arena_used);
    return consumed;
}

fn stageIfnumDefect(if_type: u8, if_num: u8, payload: []const u8) void {
    frame = @splat(0);
    const hdr_bytes: usize = @intCast(fw_c6link.types.ra8_c6link_header_bytes);
    @memcpy(frame[hdr_bytes .. hdr_bytes + payload.len], payload);
    fw_c6link.lib.wire.frameSeal(&frame, if_type, 0, @intCast(payload.len));
    frame[0] = (if_type & 0x0F) | ((if_num & 0x0F) << 4);
}

// MC/DC: `(link == nullptr) || (link->arena == nullptr)`.
test "c6link arena guards" {
    try openTestLink();
    try std.testing.expect(fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) != null);
    try std.testing.expectEqual(@as(?*anyopaque, null), fw_c6link.lib.arena.arenaAlloc(null, alloc_small));

    var bare: fw_c6link.Link = .{};
    try std.testing.expectEqual(@as(?*anyopaque, null), fw_c6link.lib.arena.arenaAlloc(&bare, alloc_small));
}

test "c6link arena bump and exhaustion" {
    try openTestLink();
    const first_raw = fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) orelse return error.OutOfMemory;
    const second_raw = fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) orelse return error.OutOfMemory;
    try std.testing.expectEqual(alloc_pad, @intFromPtr(second_raw) - @intFromPtr(first_raw));

    try std.testing.expectEqual(@as(?*anyopaque, null), fw_c6link.lib.arena.arenaAlloc(&link, test_arena_bytes));
    fw_c6link.lib.arena.arenaReset(&link);
    try std.testing.expect(fw_c6link.lib.arena.arenaAlloc(&link, test_arena_bytes) != null);

    var odd: fw_c6link.Link = .{};
    var cfg: fw_c6link.Cfg = .{};
    cfg.transport.transfer = noTransfer;
    cfg.transport.handshake_active = noHandshake;
    cfg.transport.delay_ms = noDelay;
    cfg.arena = &odd_arena;
    cfg.arena_bytes = @intCast(odd_arena.len);
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.abi.fw_c6link_open(&odd, &cfg));
    try std.testing.expectEqual(@as(?*anyopaque, null), fw_c6link.lib.arena.arenaAlloc(&odd, odd_arena.len));
    try std.testing.expect(fw_c6link.lib.arena.arenaAlloc(&odd, odd_arena.len - odd_slack) != null);

    fw_c6link.lib.arena.arenaReset(null);
    var alloc: ArenaAllocator = std.mem.zeroInit(ArenaAllocator, .{});
    fw_c6link.lib.arena.arenaBind(null, &link);
    fw_c6link.lib.arena.arenaBind(&alloc, null);
    try std.testing.expect(alloc.alloc == null);
    fw_c6link.lib.arena.arenaBind(&alloc, &link);
    try std.testing.expect(alloc.alloc != null);
}

// MC/DC: `(link == nullptr) || (pointer == nullptr) || (arena_last == 0)`.
test "c6link arena LIFO rollback" {
    try openTestLink();
    const first = fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) orelse return error.OutOfMemory;
    const second = fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) orelse return error.OutOfMemory;

    fw_c6link.lib.arena.arenaFree(&link, second);
    const again = fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@intFromPtr(second), @intFromPtr(again));

    fw_c6link.lib.arena.arenaFree(null, again);
    fw_c6link.lib.arena.arenaFree(&link, null);
    fw_c6link.lib.arena.arenaFree(&link, again);
    fw_c6link.lib.arena.arenaFree(&link, again);
    const third = fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@intFromPtr(again), @intFromPtr(third));

    fw_c6link.lib.arena.arenaFree(&link, first);
    const fourth = fw_c6link.lib.arena.arenaAlloc(&link, alloc_small) orelse return error.OutOfMemory;
    try std.testing.expect(fourth != first);
}

test "c6link filler frame" {
    @memset(&frame, poison);
    fw_c6link.lib.wire.frameFiller(&frame);

    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.max)))), frame[0]);
    try std.testing.expect(std.mem.allEqual(u8, frame[1..], 0));

    var view: RxView = std.mem.zeroInit(RxView, .{});
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 1))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );
}

// MC/DC: `(offset != header_bytes) || (len > max_payload)`.
test "c6link frame classification" {
    var view: RxView = std.mem.zeroInit(RxView, .{});
    const hdr_bytes: usize = @intCast(fw_c6link.types.ra8_c6link_header_bytes);

    for (0..payload_len) |i| {
        frame[hdr_bytes + i] = @truncate(i + 1);
    }
    fw_c6link.lib.wire.frameSeal(&frame, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, payload_len);
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 0))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );
    try std.testing.expectEqual(@as(u16, @intCast(fw_c6link.types.ra8_c6link_header_bytes)), view.offset);
    try std.testing.expectEqual(payload_len, view.len);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial)))), view.if_type);

    frame[hdr_off_lo] = 8;
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 2))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );
    frame[hdr_off_lo] = @intCast(fw_c6link.types.ra8_c6link_header_bytes);

    frame[hdr_len_lo] = big_len_lo;
    frame[hdr_len_lo + 1] = big_len_hi;
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 2))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );

    fw_c6link.lib.wire.frameSeal(&frame, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, payload_len);
    frame[hdr_bytes] +%= 1;
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 3))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );

    const stated: u16 = @as(u16, frame[hdr_csum_lo]) | (@as(u16, frame[hdr_csum_lo + 1]) << 8);
    _ = fw_c6link.lib.wire.frameClassify(&frame, &view);
    const after: u16 = @as(u16, frame[hdr_csum_lo]) | (@as(u16, frame[hdr_csum_lo + 1]) << 8);
    try std.testing.expectEqual(stated, after);

    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 2))),
        fw_c6link.lib.wire.frameClassify(null, &view),
    );
}

test "c6link TLV round trip" {
    var buf: u8 = 0;
    var body_at: u16 = 0;
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.lib.wire.tlvOpen(null, 0, proto_len, &body_at),
    );
    try std.testing.expectEqual(
        errCode(fw_err.null_ptr),
        fw_c6link.lib.wire.tlvOpen(@ptrCast(&buf), 0, proto_len, null),
    );

    var env: [fw_c6link.types.ra8_c6link_max_payload]u8 = @splat(0);
    try std.testing.expectEqual(
        errCode(fw_err.invalid_size),
        fw_c6link.lib.wire.tlvOpen(&env, 1, proto_len, &body_at),
    );
    try std.testing.expectEqual(@as(u16, 0), body_at);

    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.lib.wire.tlvOpen(&env, env.len, proto_len, &body_at));
    try std.testing.expectEqual(@as(u16, @intCast(ra8_c6proto.SerialTlv.overhead)), body_at);
    for (0..proto_len) |i| {
        env[body_at + i] = @truncate(0x10 + i);
    }

    var got: u16 = 0;
    const body = fw_c6link.lib.wire.tlvBody(&env, body_at + proto_len, &got) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(proto_len, got);
    try std.testing.expectEqualSlices(u8, env[body_at .. body_at + proto_len], body[0..proto_len]);
}

// MC/DC: `(len < overhead) || (payload[0] != epname_tag) || (payload[data_tag] != data_tag_type)`.
test "c6link TLV rejection" {
    var env: [fw_c6link.types.ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    var got: u16 = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.lib.wire.tlvOpen(&env, env.len, proto_len, &body_at));
    const full: u16 = body_at + proto_len;

    try std.testing.expectEqual(@as(?[*]const u8, null), fw_c6link.lib.wire.tlvBody(null, full, &got));
    try std.testing.expectEqual(@as(?[*]const u8, null), fw_c6link.lib.wire.tlvBody(&env, full, null));
    try std.testing.expectEqual(
        @as(?[*]const u8, null),
        fw_c6link.lib.wire.tlvBody(&env, @as(u16, @intCast(ra8_c6proto.SerialTlv.overhead)) - 1, &got),
    );

    const type_idx: usize = @intCast(@as(u16, 0));
    env[type_idx] +%= 1;
    try std.testing.expectEqual(@as(?[*]const u8, null), fw_c6link.lib.wire.tlvBody(&env, full, &got));
    env[type_idx] -%= 1;

    const data_tag: usize = @as(usize, @intCast(@as(u16, 3))) +
        @as(usize, @intCast(ra8_c6proto.SerialTlv.ep_len));
    env[data_tag] +%= 1;
    try std.testing.expectEqual(@as(?[*]const u8, null), fw_c6link.lib.wire.tlvBody(&env, full, &got));
    env[data_tag] -%= 1;

    const len_lo: usize = @intCast(@as(u16, 1));
    env[len_lo] -%= 1;
    try std.testing.expectEqual(@as(?[*]const u8, null), fw_c6link.lib.wire.tlvBody(&env, full, &got));
    env[len_lo] +%= 1;

    try std.testing.expectEqual(@as(?[*]const u8, null), fw_c6link.lib.wire.tlvBody(&env, full - 1, &got));
    const data_len_lo: usize = data_tag + @as(usize, @intCast(@as(u16, 1)));
    env[data_len_lo] = 0;
    try std.testing.expectEqual(@as(?[*]const u8, null), fw_c6link.lib.wire.tlvBody(&env, full, &got));

    env[data_len_lo] = @intCast(proto_len);
    try std.testing.expect(fw_c6link.lib.wire.tlvBody(&env, full, &got) != null);
}

// MC/DC: `(src == nullptr) || (src->data == nullptr) || (src->len != 6)`.
test "c6link binary-field copies" {
    var raw: [@as(u16, 6)]u8 = @splat(0);
    for (&raw, 0..) |*b, i| {
        b.* = @truncate(mac_first + i);
    }
    var field = BinaryData{ .len = raw.len, .data = &raw };
    var mac: fw_c6link.Mac = .{};

    try std.testing.expect(fw_c6link.lib.field.copyMac(&mac, &field));
    try std.testing.expectEqualSlices(u8, &raw, &mac.octet);
    try std.testing.expect(!fw_c6link.lib.field.copyMac(&mac, null));
    try std.testing.expect(!fw_c6link.lib.field.copyMac(null, &field));

    field.data = null;
    try std.testing.expect(!fw_c6link.lib.field.copyMac(&mac, &field));
    field.data = &raw;
    field.len = raw.len - 1;
    try std.testing.expect(!fw_c6link.lib.field.copyMac(&mac, &field));
    try std.testing.expectEqual(@as(u8, 0), mac.octet[0]);

    var text: [8]u8 = @splat(0);
    var letters: [16]u8 = undefined;
    for (&letters, 0..) |*b, i| {
        b.* = @truncate('a' + i);
    }
    const wide = BinaryData{ .len = letters.len, .data = &letters };
    try std.testing.expectEqual(@as(u8, text.len - 1), fw_c6link.lib.field.copyStr(&text, text.len, &wide));
    try std.testing.expectEqual(@as(u8, 0), text[text.len - 1]);
    try std.testing.expectEqual(@as(u8, 0), fw_c6link.lib.field.copyStr(&text, text.len, null));
    try std.testing.expectEqual(@as(u8, 0), fw_c6link.lib.field.copyStr(null, text.len, &wide));
    try std.testing.expectEqual(@as(u8, 0), fw_c6link.lib.field.copyStr(&text, 0, &wide));
}

test "c6link wire octets against protocol literals" {
    frame = @splat(0);
    const hdr_bytes: usize = @intCast(fw_c6link.types.ra8_c6link_header_bytes);
    @memset(frame[hdr_bytes .. hdr_bytes + payload_len], 1);
    fw_c6link.lib.wire.frameSeal(&frame, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 1, payload_len);

    const if_byte: u8 = @as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial)))) | ifnum_one;
    try std.testing.expectEqual(if_byte, frame[0]);
    try std.testing.expectEqual(@as(u8, 0), frame[1]);
    try std.testing.expectEqual(@as(u8, payload_len), frame[hdr_len_lo]);
    try std.testing.expectEqual(@as(u8, 0), frame[hdr_len_lo + 1]);
    try std.testing.expectEqual(@as(u8, @intCast(fw_c6link.types.ra8_c6link_header_bytes)), frame[hdr_off_lo]);
    try std.testing.expectEqual(@as(u8, 0), frame[hdr_off_lo + 1]);

    const expect: u16 = @as(u16, if_byte) + payload_len +
        @as(u16, @intCast(fw_c6link.types.ra8_c6link_header_bytes)) + payload_len;
    try std.testing.expectEqual(@as(u8, @truncate(expect)), frame[hdr_csum_lo]);
    try std.testing.expectEqual(@as(u8, @truncate(expect >> 8)), frame[hdr_csum_lo + 1]);
    try std.testing.expectEqual(@as(u8, 0), frame[seq_lo]);
    try std.testing.expectEqual(@as(u8, 0), frame[seq_lo + 1]);
    try std.testing.expectEqual(@as(u8, 0), frame[pkt_type]);

    var env: [fw_c6link.types.ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.lib.wire.tlvOpen(&env, env.len, proto_len, &body_at));
    const val_off: usize = @intCast(@as(u16, 3));
    const data_at: usize = val_off + ep_len;
    try std.testing.expectEqual(@as(u8, @intCast(@as(u16, 0x01))), env[0]);
    try std.testing.expectEqual(@as(u8, ep_len), env[1]);
    try std.testing.expectEqual(@as(u8, 0), env[2]);
    try std.testing.expectEqualStrings("RPCRsp", env[val_off .. val_off + ep_len]);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u16, 0x02))), env[data_at]);
    try std.testing.expectEqual(@as(u8, proto_len), env[data_at + 1]);
    try std.testing.expectEqual(@as(u8, 0), env[data_at + 2]);
    try std.testing.expectEqual(@as(u16, @intCast(ra8_c6proto.SerialTlv.overhead)), body_at);
}

// MC/DC: `c6link_frame_seal`, `c6link_frame_classify`, and `RPCEvt` TLV naming.
test "c6link wire guard vectors" {
    var view: RxView = std.mem.zeroInit(RxView, .{});

    frame = @splat(0);
    fw_c6link.lib.wire.frameSeal(&frame, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, payload_len);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial)))), frame[0]);
    fw_c6link.lib.wire.frameSeal(null, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, payload_len);
    frame = @splat(0);
    fw_c6link.lib.wire.frameSeal(&frame, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, @as(u16, @intCast(fw_c6link.types.ra8_c6link_max_payload)) + 1);
    try std.testing.expectEqual(@as(u8, 0), frame[0]);
    fw_c6link.lib.wire.frameFiller(null);

    fw_c6link.lib.wire.frameSeal(&frame, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 0, payload_len);
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 0))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 2))),
        fw_c6link.lib.wire.frameClassify(null, &view),
    );
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 2))),
        fw_c6link.lib.wire.frameClassify(&frame, null),
    );

    var env: [fw_c6link.types.ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    var got: u16 = 0;
    try std.testing.expectEqual(errCode(fw_err.ok), fw_c6link.lib.wire.tlvOpen(&env, env.len, proto_len, &body_at));
    const full: u16 = body_at + proto_len;
    const val_off: usize = @intCast(@as(u16, 3));
    @memcpy(env[val_off .. val_off + ep_len], "RPCEvt");
    try std.testing.expect(fw_c6link.lib.wire.tlvBody(&env, full, &got) != null);
    try std.testing.expectEqual(proto_len, got);

    const hollow = BinaryData{ .len = ep_len, .data = null };
    var text: [8]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 0), fw_c6link.lib.field.copyStr(&text, text.len, &hollow));
    try std.testing.expectEqual(@as(u8, 0), text[0]);
}

// MC/DC: `(out == nullptr) || (cap < k_ra8_c6link_caps_bytes)` in `c6link_caps`.
test "c6link caps guard vectors" {
    frame = @splat(0);
    const caps_bytes: u8 = @intCast(@as(u8, 17));
    try std.testing.expectEqual(caps_bytes, fw_c6link.lib.wire.capsAbi(&frame, caps_bytes));
    try std.testing.expectEqual(@as(u8, @intCast(ra8_c6proto.PrivInit.event_init)), frame[0]);
    try std.testing.expectEqual(@as(u8, 0), fw_c6link.lib.wire.capsAbi(null, caps_bytes));
    try std.testing.expectEqual(@as(u8, 0), fw_c6link.lib.wire.capsAbi(&frame, caps_bytes - 1));
}

test "c6link protobuf-c UB regression vectors" {
    const tag5_cont = [5]u8{ 0x88, 0x80, 0x80, 0x80, 0xC0 };
    try std.testing.expect(!try consumeWrappedProto(&tag5_cont));
    try std.testing.expectError(error.UnexpectedEof, ra8_c6proto.codec_rpc.decodeRpc(&tag5_cont));

    const tag5_fin = [6]u8{ 0x88, 0x80, 0x80, 0x80, 0x40, 0x00 };
    _ = try consumeWrappedProto(&tag5_fin);
    _ = ra8_c6proto.codec_rpc.decodeRpc(&tag5_fin) catch {};

    const rpc_empty_packed = [9]u8{ 0x08, 0x03, 0x10, 0x01, 0xE2, 0x30, 0x02, 0x22, 0x00 };
    _ = try consumeWrappedProto(&rpc_empty_packed);
    _ = try ra8_c6proto.codec_rpc.decodeRpc(&rpc_empty_packed);

    const rpc_empty_submsg = [7]u8{ 0x08, 0x01, 0x10, 0x01, 0x9A, 0x10, 0x00 };
    _ = try consumeWrappedProto(&rpc_empty_submsg);
    _ = try ra8_c6proto.codec_rpc.decodeRpc(&rpc_empty_submsg);

    const fuzz_zero_hdr = [2]u8{ 0x00, 0x00 };
    try std.testing.expect(!try consumeWrappedProto(&fuzz_zero_hdr));
}

// MC/DC (RA8FW-276): 6-condition `privInitDefect` tolerance matrix.
test "c6link RA8FW-276 PRIV INIT tolerance MC/DC" {
    const valid_init = [14]u8{
        @intCast(ra8_c6proto.PrivInit.event_init),
        12,
        @intCast(@as(u32, 0x12)),
        1,
        0x0D,
        @intCast(@as(u32, 0x11)),
        1,
        0x60,
        @intCast(@as(u32, 0x17)),
        4,
        11,
        12,
        2,
        0,
    };
    var view: RxView = std.mem.zeroInit(RxView, .{});

    stageIfnumDefect(@intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 1, &valid_init);
    const before = frame;
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 0))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );
    try std.testing.expectEqual(@as(u16, @intCast(fw_c6link.types.ra8_c6link_header_bytes)), view.offset);
    try std.testing.expectEqual(@as(u16, valid_init.len), view.len);
    try std.testing.expectEqual(@as(u8, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv)))), view.if_type);
    try std.testing.expectEqual(@as(u8, 1), view.if_num);
    try std.testing.expectEqualSlices(u8, &before, &frame);

    stageIfnumDefect(@intCast(@as(u32, @backingInt(ra8_c6proto.IfType.serial))), 1, &valid_init);
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 3))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );

    fw_c6link.lib.wire.frameSeal(&frame, @intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 0, valid_init.len);
    frame[hdr_csum_lo] +%= 1;
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 3))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );

    const short_evt = [1]u8{@intCast(ra8_c6proto.PrivInit.event_init)};
    stageIfnumDefect(@intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 1, &short_evt);
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 3))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );

    const bad_opcode = [2]u8{ 0x23, 0 };
    stageIfnumDefect(@intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 1, &bad_opcode);
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 3))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );

    const trunc_tlv = [5]u8{
        @intCast(ra8_c6proto.PrivInit.event_init),
        3,
        @intCast(@as(u32, 0x17)),
        4,
        11,
    };
    stageIfnumDefect(@intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 1, &trunc_tlv);
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 3))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );

    stageIfnumDefect(@intCast(@as(u32, @backingInt(ra8_c6proto.IfType.priv))), 2, &valid_init);
    frame[@as(usize, @intCast(fw_c6link.types.ra8_c6link_header_bytes)) + 4] ^= 0x01;
    try std.testing.expectEqual(
        @as(u8, @intCast(@as(u8, 3))),
        fw_c6link.lib.wire.frameClassify(&frame, &view),
    );
}
