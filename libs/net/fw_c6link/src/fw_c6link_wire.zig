//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-layer helpers and exported framing entry points for `fw_c6link`.
//!
//! The wire layers inside work in slices; this file handles the exported C ABI
//! framing symbols for external tests and consumers.

const std = @import("std");

const caps = @import("internal/caps.zig");
const frame = @import("internal/frame.zig");
const sta_cfg = @import("internal/sta_cfg.zig");
const rx_route = @import("internal/rx_route.zig");
const field_copy = @import("internal/field_copy.zig");
const tx_admit = @import("internal/tx_admit.zig");
const wifi_init = @import("internal/wifi_init.zig");
const bare_rpc = @import("internal/bare_rpc.zig");
const sta_policy = @import("internal/sta_policy.zig");
const tlv = @import("internal/tlv.zig");

const Err = @import("abi_err.zig");

comptime {
    _ = @import("fw_c6link_arena.zig");
}

/// `priv_c6link_tlv_open`: open an envelope for a `proto_len`-byte body.
pub export fn priv_c6link_tlv_open(
    out: ?[*]u8,
    cap: u16,
    proto_len: u16,
    body_at: ?*u16,
) callconv(.c) u16 {
    const at = body_at orelse return Err.null_ptr;
    const buf = out orelse return Err.null_ptr;
    at.* = 0;

    const offset = tlv.open(buf[0..cap], proto_len) orelse return Err.invalid_size;
    at.* = offset;
    return Err.ok;
}

/// `priv_c6link_tlv_body`: find the protobuf body inside a received envelope.
pub export fn priv_c6link_tlv_body(
    payload: ?[*]const u8,
    len: u16,
    proto_len: ?*u16,
) callconv(.c) ?[*]const u8 {
    const out_len = proto_len orelse return null;
    const buf = payload orelse return null;
    out_len.* = 0;

    const found = tlv.body(buf[0..len]) orelse return null;
    out_len.* = @intCast(found.len);
    return found.ptr;
}

const Class = struct {
    pub const data: u8 = 0;
    pub const idle: u8 = 1;
    pub const malformed: u8 = 2;
    pub const bad_checksum: u8 = 3;
};

const RxView = extern struct {
    offset: u16,
    len: u16,
    if_type: u8,
    if_num: u8,
};

/// `priv_c6link_frame_filler`: write the idle filler transaction.
pub export fn priv_c6link_frame_filler(tx: ?[*]u8) callconv(.c) void {
    const buf = tx orelse return;
    frame.filler(buf[0..frame.Frame.bytes]);
}

/// `priv_c6link_frame_seal`: header a transaction whose payload is staged.
pub export fn priv_c6link_frame_seal(
    tx: ?[*]u8,
    if_type: u8,
    if_num: u8,
    len: u16,
) callconv(.c) void {
    const buf = tx orelse return;
    _ = frame.seal(buf[0..frame.Frame.bytes], if_type, if_num, len);
}

/// `priv_c6link_frame_classify`: decide what a received transaction is.
pub export fn priv_c6link_frame_classify(rx: ?[*]const u8, view: ?*RxView) callconv(.c) u8 {
    const buf = rx orelse return Class.malformed;
    const out = view orelse return Class.malformed;

    return switch (frame.classify(buf[0..frame.Frame.bytes])) {
        .idle => Class.idle,
        .malformed => Class.malformed,
        .bad_checksum => Class.bad_checksum,
        .data, .priv_init => |found| {
            out.* = .{
                .offset = found.offset,
                .len = found.len,
                .if_type = found.if_type,
                .if_num = found.if_num,
            };
            return Class.data;
        },
    };
}

/// `priv_c6link_caps`: build the host-capabilities announcement.
pub export fn priv_c6link_caps(out: ?[*]u8, cap: u8) callconv(.c) u8 {
    const buf = out orelse return 0;
    return caps.write(buf[0..cap]) orelse 0;
}

test "sta_cfg, rx_route, field_copy, tx_admit, wifi_init, bare_rpc, and sta_policy predicates" {
    const ssid = "ra8-net\x00extra";
    try std.testing.expectEqual(@as(u8, 7), sta_cfg.length(ssid[0..12]));
    try std.testing.expectEqual(@as(u8, 4), sta_cfg.length("abcd"));
    try sta_cfg.credentialsValid(7, 8);
    try std.testing.expectError(error.InvalidSize, sta_cfg.credentialsValid(0, 8));

    try std.testing.expectEqual(@as(usize, 5), field_copy.strTake(5, 16));
    try std.testing.expect(field_copy.macAcceptable(6));
    try std.testing.expect(!field_copy.macAcceptable(5));
    try std.testing.expectError(error.NotInitialized, tx_admit.admit(false, 64, 0));
    try std.testing.expectError(error.InvalidSize, tx_admit.admit(true, 0, 0));
    try std.testing.expectError(error.Busy, tx_admit.admit(true, 64, 64));
    try tx_admit.admit(true, 64, 0);

    try std.testing.expectEqual(@as(?u32, null), bare_rpc.respFor(0xFFFF_FFFF));
    try std.testing.expectEqual(@as(usize, 6), sta_policy.bssidLen(true));
    try std.testing.expectEqual(@as(usize, 0), sta_policy.bssidLen(false));
    _ = rx_route.routeFor(0);
    _ = wifi_init.cfg();
    _ = sta_policy.policy();
}
