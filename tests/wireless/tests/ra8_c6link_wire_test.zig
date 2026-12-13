// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for the three pure layers under `ra8_c6link` (decode arena,
//! payload header, and TLV envelope).

const std = @import("std");
const c = @import("c");

const k_arena_bytes: usize = 2048;
const k_payload_len: u16 = 40;
const k_hdr_len_lo: usize = 2;
const k_hdr_off_lo: usize = 4;
const k_hdr_csum_lo: usize = 6;
const k_alloc_small: usize = 5;
const k_alloc_pad: usize = 8;
const k_proto_len: u16 = 7;
const k_ifnum_one: u8 = 0x10;
const k_ep_len: usize = 6;
const k_seq_lo: usize = 8;
const k_pkt_type: usize = 11;
const k_odd_extra: usize = 5;
const k_odd_slack: usize = 8;
const k_poison: u8 = 0xAA;
const k_big_len_lo: u8 = 0x40;
const k_big_len_hi: u8 = 0x06;
const k_mac_first: u8 = 1;

var s_arena: [k_arena_bytes]u8 align(16) = @splat(0);
var s_odd_arena: [k_arena_bytes + k_odd_extra]u8 = @splat(0);
var s_link: c.ra8_c6link_t = std.mem.zeroes(c.ra8_c6link_t);
var s_frame: [c.k_ra8_c6link_frame_bytes]u8 = @splat(0);

fn errCode(val: anytype) c.ra8_err_t {
    return @intCast(val);
}

fn noTransfer(ctx: ?*anyopaque, tx: [*c]const u8, rx: [*c]u8, len: u16) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = tx;
    _ = len;
    c.priv_c6link_frame_filler(rx);
    return errCode(c.k_ra8_ok);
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
    s_link = std.mem.zeroes(c.ra8_c6link_t);
    var cfg = std.mem.zeroes(c.ra8_c6link_cfg_t);
    cfg.transport.transfer = noTransfer;
    cfg.transport.handshake_active = noHandshake;
    cfg.transport.delay_ms = noDelay;
    cfg.arena = &s_arena;
    cfg.arena_bytes = @intCast(s_arena.len);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_open(&s_link, &cfg));
}

fn consumeWrappedProto(body: []const u8) !bool {
    try openTestLink();
    var env: [c.k_ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    const body_len: u16 = @intCast(body.len);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.priv_c6link_tlv_open(&env, env.len, body_len, &body_at));
    const val_off: usize = @intCast(c.k_ra8_c6link_tlv_value);
    @memcpy(env[val_off .. val_off + k_ep_len], "RPCEvt");
    @memcpy(env[body_at .. body_at + body.len], body);
    const full: u16 = body_at + body_len;
    const consumed = c.priv_c6link_rpc_consume(&s_link, &env, full);
    try std.testing.expectEqual(@as(u32, 0), s_link.arena_used);
    return consumed;
}

fn stageIfnumDefect(if_type: u8, if_num: u8, payload: []const u8) void {
    s_frame = @splat(0);
    const hdr_bytes: usize = @intCast(c.k_ra8_c6link_header_bytes);
    @memcpy(s_frame[hdr_bytes .. hdr_bytes + payload.len], payload);
    c.priv_c6link_frame_seal(&s_frame, if_type, 0, @intCast(payload.len));
    s_frame[0] = (if_type & 0x0F) | ((if_num & 0x0F) << 4);
}

// MC/DC: `(link == nullptr) || (link->arena == nullptr)`.
test "c6link arena guards" {
    try openTestLink();
    try std.testing.expect(c.priv_c6link_arena_alloc(&s_link, k_alloc_small) != null);
    try std.testing.expectEqual(@as(?*anyopaque, null), c.priv_c6link_arena_alloc(null, k_alloc_small));

    var bare = std.mem.zeroes(c.ra8_c6link_t);
    try std.testing.expectEqual(@as(?*anyopaque, null), c.priv_c6link_arena_alloc(&bare, k_alloc_small));
}

test "c6link arena bump and exhaustion" {
    try openTestLink();
    const first_raw = c.priv_c6link_arena_alloc(&s_link, k_alloc_small) orelse return error.OutOfMemory;
    const second_raw = c.priv_c6link_arena_alloc(&s_link, k_alloc_small) orelse return error.OutOfMemory;
    try std.testing.expectEqual(k_alloc_pad, @intFromPtr(second_raw) - @intFromPtr(first_raw));

    try std.testing.expectEqual(@as(?*anyopaque, null), c.priv_c6link_arena_alloc(&s_link, k_arena_bytes));
    c.priv_c6link_arena_reset(&s_link);
    try std.testing.expect(c.priv_c6link_arena_alloc(&s_link, k_arena_bytes) != null);

    var odd = std.mem.zeroes(c.ra8_c6link_t);
    var cfg = std.mem.zeroes(c.ra8_c6link_cfg_t);
    cfg.transport.transfer = noTransfer;
    cfg.transport.handshake_active = noHandshake;
    cfg.transport.delay_ms = noDelay;
    cfg.arena = &s_odd_arena;
    cfg.arena_bytes = @intCast(s_odd_arena.len);
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.ra8_c6link_open(&odd, &cfg));
    try std.testing.expectEqual(@as(?*anyopaque, null), c.priv_c6link_arena_alloc(&odd, s_odd_arena.len));
    try std.testing.expect(c.priv_c6link_arena_alloc(&odd, s_odd_arena.len - k_odd_slack) != null);

    c.priv_c6link_arena_reset(null);
    var alloc = std.mem.zeroes(c.ProtobufCAllocator);
    c.priv_c6link_arena_bind(null, &s_link);
    c.priv_c6link_arena_bind(&alloc, null);
    try std.testing.expect(alloc.alloc == null);
    c.priv_c6link_arena_bind(&alloc, &s_link);
    try std.testing.expect(alloc.alloc != null);
}

// MC/DC: `(link == nullptr) || (pointer == nullptr) || (arena_last == 0)`.
test "c6link arena LIFO rollback" {
    try openTestLink();
    const first = c.priv_c6link_arena_alloc(&s_link, k_alloc_small) orelse return error.OutOfMemory;
    const second = c.priv_c6link_arena_alloc(&s_link, k_alloc_small) orelse return error.OutOfMemory;

    c.priv_c6link_arena_free(&s_link, second);
    const again = c.priv_c6link_arena_alloc(&s_link, k_alloc_small) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@intFromPtr(second), @intFromPtr(again));

    c.priv_c6link_arena_free(null, again);
    c.priv_c6link_arena_free(&s_link, null);
    c.priv_c6link_arena_free(&s_link, again);
    c.priv_c6link_arena_free(&s_link, again);
    const third = c.priv_c6link_arena_alloc(&s_link, k_alloc_small) orelse return error.OutOfMemory;
    try std.testing.expectEqual(@intFromPtr(again), @intFromPtr(third));

    c.priv_c6link_arena_free(&s_link, first);
    const fourth = c.priv_c6link_arena_alloc(&s_link, k_alloc_small) orelse return error.OutOfMemory;
    try std.testing.expect(fourth != first);
}

test "c6link filler frame" {
    @memset(&s_frame, k_poison);
    c.priv_c6link_frame_filler(&s_frame);

    try std.testing.expectEqual(@as(u8, @intCast(c.ESP_MAX_IF)), s_frame[0]);
    try std.testing.expect(std.mem.allEqual(u8, s_frame[1..], 0));

    var view = std.mem.zeroes(c.ra8_c6link_rx_view_t);
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_idle)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );
}

// MC/DC: `(offset != header_bytes) || (len > max_payload)`.
test "c6link frame classification" {
    var view = std.mem.zeroes(c.ra8_c6link_rx_view_t);
    const hdr_bytes: usize = @intCast(c.k_ra8_c6link_header_bytes);

    for (0..k_payload_len) |i| {
        s_frame[hdr_bytes + i] = @truncate(i + 1);
    }
    c.priv_c6link_frame_seal(&s_frame, @intCast(c.ESP_SERIAL_IF), 0, k_payload_len);
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_data)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_c6link_header_bytes)), view.offset);
    try std.testing.expectEqual(k_payload_len, view.len);
    try std.testing.expectEqual(@as(u8, @intCast(c.ESP_SERIAL_IF)), view.if_type);

    s_frame[k_hdr_off_lo] = 8;
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_malformed)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );
    s_frame[k_hdr_off_lo] = @intCast(c.k_ra8_c6link_header_bytes);

    s_frame[k_hdr_len_lo] = k_big_len_lo;
    s_frame[k_hdr_len_lo + 1] = k_big_len_hi;
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_malformed)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );

    c.priv_c6link_frame_seal(&s_frame, @intCast(c.ESP_SERIAL_IF), 0, k_payload_len);
    s_frame[hdr_bytes] +%= 1;
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_bad_checksum)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );

    const stated: u16 = @as(u16, s_frame[k_hdr_csum_lo]) | (@as(u16, s_frame[k_hdr_csum_lo + 1]) << 8);
    _ = c.priv_c6link_frame_classify(&s_frame, &view);
    const after: u16 = @as(u16, s_frame[k_hdr_csum_lo]) | (@as(u16, s_frame[k_hdr_csum_lo + 1]) << 8);
    try std.testing.expectEqual(stated, after);

    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_malformed)),
        c.priv_c6link_frame_classify(null, &view),
    );
}

test "c6link TLV round trip" {
    var buf: u8 = 0;
    var body_at: u16 = 0;
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.priv_c6link_tlv_open(null, 0, k_proto_len, &body_at),
    );
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_null_ptr),
        c.priv_c6link_tlv_open(&buf, 0, k_proto_len, null),
    );

    var env: [c.k_ra8_c6link_max_payload]u8 = @splat(0);
    try std.testing.expectEqual(
        errCode(c.k_ra8_err_invalid_size),
        c.priv_c6link_tlv_open(&env, 1, k_proto_len, &body_at),
    );
    try std.testing.expectEqual(@as(u16, 0), body_at);

    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.priv_c6link_tlv_open(&env, env.len, k_proto_len, &body_at));
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_c6link_tlv_overhead)), body_at);
    for (0..k_proto_len) |i| {
        env[body_at + i] = @truncate(0x10 + i);
    }

    var got: u16 = 0;
    const body = c.priv_c6link_tlv_body(&env, body_at + k_proto_len, &got);
    try std.testing.expect(body != null);
    try std.testing.expectEqual(k_proto_len, got);
    try std.testing.expectEqualSlices(u8, env[body_at .. body_at + k_proto_len], body[0..k_proto_len]);
}

// MC/DC: `(len < overhead) || (payload[0] != epname_tag) || (payload[data_tag] != data_tag_type)`.
test "c6link TLV rejection" {
    var env: [c.k_ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    var got: u16 = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.priv_c6link_tlv_open(&env, env.len, k_proto_len, &body_at));
    const full: u16 = body_at + k_proto_len;

    try std.testing.expectEqual(@as(?[*]const u8, null), c.priv_c6link_tlv_body(null, full, &got));
    try std.testing.expectEqual(@as(?[*]const u8, null), c.priv_c6link_tlv_body(&env, full, null));
    try std.testing.expectEqual(
        @as(?[*]const u8, null),
        c.priv_c6link_tlv_body(&env, @as(u16, @intCast(c.k_ra8_c6link_tlv_overhead)) - 1, &got),
    );

    const type_idx: usize = @intCast(c.k_ra8_c6link_tlv_type);
    env[type_idx] +%= 1;
    try std.testing.expectEqual(@as(?[*]const u8, null), c.priv_c6link_tlv_body(&env, full, &got));
    env[type_idx] -%= 1;

    const data_tag: usize = @as(usize, @intCast(c.k_ra8_c6link_tlv_value)) +
        @as(usize, @intCast(c.k_ra8_c6link_tlv_ep_len));
    env[data_tag] +%= 1;
    try std.testing.expectEqual(@as(?[*]const u8, null), c.priv_c6link_tlv_body(&env, full, &got));
    env[data_tag] -%= 1;

    const len_lo: usize = @intCast(c.k_ra8_c6link_tlv_len_lo);
    env[len_lo] -%= 1;
    try std.testing.expectEqual(@as(?[*]const u8, null), c.priv_c6link_tlv_body(&env, full, &got));
    env[len_lo] +%= 1;

    try std.testing.expectEqual(@as(?[*]const u8, null), c.priv_c6link_tlv_body(&env, full - 1, &got));
    const data_len_lo: usize = data_tag + @as(usize, @intCast(c.k_ra8_c6link_tlv_len_lo));
    env[data_len_lo] = 0;
    try std.testing.expectEqual(@as(?[*]const u8, null), c.priv_c6link_tlv_body(&env, full, &got));

    env[data_len_lo] = @intCast(k_proto_len);
    try std.testing.expect(c.priv_c6link_tlv_body(&env, full, &got) != null);
}

// MC/DC: `(src == nullptr) || (src->data == nullptr) || (src->len != 6)`.
test "c6link binary-field copies" {
    var raw: [c.k_ra8_c6link_mac_bytes]u8 = @splat(0);
    for (&raw, 0..) |*b, i| {
        b.* = @truncate(k_mac_first + i);
    }
    var field = c.ProtobufCBinaryData{ .len = raw.len, .data = &raw };
    var mac = std.mem.zeroes(c.ra8_c6link_mac_t);

    try std.testing.expect(c.priv_c6link_copy_mac(&mac, &field));
    try std.testing.expectEqualSlices(u8, &raw, &mac.octet);
    try std.testing.expect(!c.priv_c6link_copy_mac(&mac, null));
    try std.testing.expect(!c.priv_c6link_copy_mac(null, &field));

    field.data = null;
    try std.testing.expect(!c.priv_c6link_copy_mac(&mac, &field));
    field.data = &raw;
    field.len = raw.len - 1;
    try std.testing.expect(!c.priv_c6link_copy_mac(&mac, &field));
    try std.testing.expectEqual(@as(u8, 0), mac.octet[0]);

    var text: [8]u8 = @splat(0);
    var letters: [16]u8 = undefined;
    for (&letters, 0..) |*b, i| {
        b.* = @truncate('a' + i);
    }
    const wide = c.ProtobufCBinaryData{ .len = letters.len, .data = &letters };
    try std.testing.expectEqual(@as(u8, text.len - 1), c.priv_c6link_copy_str(&text, text.len, &wide));
    try std.testing.expectEqual(@as(u8, 0), text[text.len - 1]);
    try std.testing.expectEqual(@as(u8, 0), c.priv_c6link_copy_str(&text, text.len, null));
    try std.testing.expectEqual(@as(u8, 0), c.priv_c6link_copy_str(null, text.len, &wide));
    try std.testing.expectEqual(@as(u8, 0), c.priv_c6link_copy_str(&text, 0, &wide));
}

test "c6link wire octets against protocol literals" {
    s_frame = @splat(0);
    const hdr_bytes: usize = @intCast(c.k_ra8_c6link_header_bytes);
    @memset(s_frame[hdr_bytes .. hdr_bytes + k_payload_len], 1);
    c.priv_c6link_frame_seal(&s_frame, @intCast(c.ESP_SERIAL_IF), 1, k_payload_len);

    const if_byte: u8 = @as(u8, @intCast(c.ESP_SERIAL_IF)) | k_ifnum_one;
    try std.testing.expectEqual(if_byte, s_frame[0]);
    try std.testing.expectEqual(@as(u8, 0), s_frame[1]);
    try std.testing.expectEqual(@as(u8, k_payload_len), s_frame[k_hdr_len_lo]);
    try std.testing.expectEqual(@as(u8, 0), s_frame[k_hdr_len_lo + 1]);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_c6link_header_bytes)), s_frame[k_hdr_off_lo]);
    try std.testing.expectEqual(@as(u8, 0), s_frame[k_hdr_off_lo + 1]);

    const expect: u16 = @as(u16, if_byte) + k_payload_len +
        @as(u16, @intCast(c.k_ra8_c6link_header_bytes)) + k_payload_len;
    try std.testing.expectEqual(@as(u8, @truncate(expect)), s_frame[k_hdr_csum_lo]);
    try std.testing.expectEqual(@as(u8, @truncate(expect >> 8)), s_frame[k_hdr_csum_lo + 1]);
    try std.testing.expectEqual(@as(u8, 0), s_frame[k_seq_lo]);
    try std.testing.expectEqual(@as(u8, 0), s_frame[k_seq_lo + 1]);
    try std.testing.expectEqual(@as(u8, 0), s_frame[k_pkt_type]);

    var env: [c.k_ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.priv_c6link_tlv_open(&env, env.len, k_proto_len, &body_at));
    const val_off: usize = @intCast(c.k_ra8_c6link_tlv_value);
    const data_at: usize = val_off + k_ep_len;
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_c6link_tlv_t_epname)), env[0]);
    try std.testing.expectEqual(@as(u8, k_ep_len), env[1]);
    try std.testing.expectEqual(@as(u8, 0), env[2]);
    try std.testing.expectEqualStrings("RPCRsp", env[val_off .. val_off + k_ep_len]);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_c6link_tlv_t_data)), env[data_at]);
    try std.testing.expectEqual(@as(u8, k_proto_len), env[data_at + 1]);
    try std.testing.expectEqual(@as(u8, 0), env[data_at + 2]);
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_c6link_tlv_overhead)), body_at);
}

// MC/DC: `priv_c6link_frame_seal`, `priv_c6link_frame_classify`, and `RPCEvt` TLV naming.
test "c6link wire guard vectors" {
    var view = std.mem.zeroes(c.ra8_c6link_rx_view_t);

    s_frame = @splat(0);
    c.priv_c6link_frame_seal(&s_frame, @intCast(c.ESP_SERIAL_IF), 0, k_payload_len);
    try std.testing.expectEqual(@as(u8, @intCast(c.ESP_SERIAL_IF)), s_frame[0]);
    c.priv_c6link_frame_seal(null, @intCast(c.ESP_SERIAL_IF), 0, k_payload_len);
    s_frame = @splat(0);
    c.priv_c6link_frame_seal(&s_frame, @intCast(c.ESP_SERIAL_IF), 0, @as(u16, @intCast(c.k_ra8_c6link_max_payload)) + 1);
    try std.testing.expectEqual(@as(u8, 0), s_frame[0]);
    c.priv_c6link_frame_filler(null);

    c.priv_c6link_frame_seal(&s_frame, @intCast(c.ESP_SERIAL_IF), 0, k_payload_len);
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_data)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_malformed)),
        c.priv_c6link_frame_classify(null, &view),
    );
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_malformed)),
        c.priv_c6link_frame_classify(&s_frame, null),
    );

    var env: [c.k_ra8_c6link_max_payload]u8 = @splat(0);
    var body_at: u16 = 0;
    var got: u16 = 0;
    try std.testing.expectEqual(errCode(c.k_ra8_ok), c.priv_c6link_tlv_open(&env, env.len, k_proto_len, &body_at));
    const full: u16 = body_at + k_proto_len;
    const val_off: usize = @intCast(c.k_ra8_c6link_tlv_value);
    @memcpy(env[val_off .. val_off + k_ep_len], "RPCEvt");
    try std.testing.expect(c.priv_c6link_tlv_body(&env, full, &got) != null);
    try std.testing.expectEqual(k_proto_len, got);

    const hollow = c.ProtobufCBinaryData{ .len = k_ep_len, .data = null };
    var text: [8]u8 = @splat(0);
    try std.testing.expectEqual(@as(u8, 0), c.priv_c6link_copy_str(&text, text.len, &hollow));
    try std.testing.expectEqual(@as(u8, 0), text[0]);
}

// MC/DC: `(out == nullptr) || (cap < k_ra8_c6link_caps_bytes)` in `priv_c6link_caps`.
test "c6link caps guard vectors" {
    s_frame = @splat(0);
    const caps_bytes: u8 = @intCast(c.k_ra8_c6link_caps_bytes);
    try std.testing.expectEqual(caps_bytes, c.priv_c6link_caps(&s_frame, caps_bytes));
    try std.testing.expectEqual(@as(u8, @intCast(c.ESP_PRIV_EVENT_INIT)), s_frame[0]);
    try std.testing.expectEqual(@as(u8, 0), c.priv_c6link_caps(null, caps_bytes));
    try std.testing.expectEqual(@as(u8, 0), c.priv_c6link_caps(&s_frame, caps_bytes - 1));
}

test "c6link protobuf-c UB regression vectors" {
    const k_tag5_cont = [5]u8{ 0x88, 0x80, 0x80, 0x80, 0xC0 };
    try std.testing.expect(!try consumeWrappedProto(&k_tag5_cont));
    try std.testing.expectEqual(@as(?*c.Rpc, null), c.rpc__unpack(null, k_tag5_cont.len, &k_tag5_cont));

    const k_tag5_fin = [6]u8{ 0x88, 0x80, 0x80, 0x80, 0x40, 0x00 };
    _ = try consumeWrappedProto(&k_tag5_fin);
    const big_tag_rpc = c.rpc__unpack(null, k_tag5_fin.len, &k_tag5_fin);
    try std.testing.expect(big_tag_rpc != null);
    c.rpc__free_unpacked(big_tag_rpc, null);

    const k_rpc_empty_packed = [9]u8{ 0x08, 0x03, 0x10, 0x01, 0xE2, 0x30, 0x02, 0x22, 0x00 };
    const k_packed_zero = [2]u8{ 0x22, 0x00 };
    _ = try consumeWrappedProto(&k_rpc_empty_packed);
    const ev = c.rpc__event__sta_itwt_suspend__unpack(null, k_packed_zero.len, &k_packed_zero);
    try std.testing.expect(ev != null);
    try std.testing.expectEqual(@as(usize, 0), ev.*.n_actual_suspend_time_ms);
    try std.testing.expect(ev.*.actual_suspend_time_ms == null);
    c.rpc__event__sta_itwt_suspend__free_unpacked(ev, null);

    const k_rpc_empty_submsg = [7]u8{ 0x08, 0x01, 0x10, 0x01, 0x9A, 0x10, 0x00 };
    _ = try consumeWrappedProto(&k_rpc_empty_submsg);
    const mode_req = c.rpc__req__get_mode__unpack(null, 0, &k_packed_zero);
    try std.testing.expect(mode_req != null);
    c.rpc__req__get_mode__free_unpacked(mode_req, null);

    const k_fuzz_zero_hdr = [2]u8{ 0x00, 0x00 };
    try std.testing.expect(!try consumeWrappedProto(&k_fuzz_zero_hdr));
}

// MC/DC (RA8FW-276): 6-condition `privInitDefect` tolerance matrix.
test "c6link RA8FW-276 PRIV INIT tolerance MC/DC" {
    const k_valid_init = [14]u8{
        @intCast(c.ESP_PRIV_EVENT_INIT),
        12,
        @intCast(c.ESP_PRIV_FIRMWARE_CHIP_ID),
        1,
        0x0D,
        @intCast(c.ESP_PRIV_CAPABILITY),
        1,
        0x60,
        @intCast(c.ESP_PRIV_FIRMWARE_VERSION),
        4,
        11,
        12,
        2,
        0,
    };
    var view = std.mem.zeroes(c.ra8_c6link_rx_view_t);

    stageIfnumDefect(@intCast(c.ESP_PRIV_IF), 1, &k_valid_init);
    const before = s_frame;
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_data)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_c6link_header_bytes)), view.offset);
    try std.testing.expectEqual(@as(u16, k_valid_init.len), view.len);
    try std.testing.expectEqual(@as(u8, @intCast(c.ESP_PRIV_IF)), view.if_type);
    try std.testing.expectEqual(@as(u8, 1), view.if_num);
    try std.testing.expectEqualSlices(u8, &before, &s_frame);

    stageIfnumDefect(@intCast(c.ESP_SERIAL_IF), 1, &k_valid_init);
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_bad_checksum)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );

    c.priv_c6link_frame_seal(&s_frame, @intCast(c.ESP_PRIV_IF), 0, k_valid_init.len);
    s_frame[k_hdr_csum_lo] +%= 1;
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_bad_checksum)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );

    const short_evt = [1]u8{@intCast(c.ESP_PRIV_EVENT_INIT)};
    stageIfnumDefect(@intCast(c.ESP_PRIV_IF), 1, &short_evt);
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_bad_checksum)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );

    const k_bad_opcode = [2]u8{ 0x23, 0 };
    stageIfnumDefect(@intCast(c.ESP_PRIV_IF), 1, &k_bad_opcode);
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_bad_checksum)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );

    const k_trunc_tlv = [5]u8{
        @intCast(c.ESP_PRIV_EVENT_INIT),
        3,
        @intCast(c.ESP_PRIV_FIRMWARE_VERSION),
        4,
        11,
    };
    stageIfnumDefect(@intCast(c.ESP_PRIV_IF), 1, &k_trunc_tlv);
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_bad_checksum)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );

    stageIfnumDefect(@intCast(c.ESP_PRIV_IF), 2, &k_valid_init);
    s_frame[@as(usize, @intCast(c.k_ra8_c6link_header_bytes)) + 4] ^= 0x01;
    try std.testing.expectEqual(
        @as(c.ra8_c6link_frame_class_t, @intCast(c.k_ra8_c6link_frame_bad_checksum)),
        c.priv_c6link_frame_classify(&s_frame, &view),
    );
}
