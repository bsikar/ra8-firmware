//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_c6link_call` encodes native `ra8_c6proto.schema.RpcMessage` into the
//! transmit buffer via `codec_rpc`, manages the wait slot, and wipes `tx`.

const std = @import("std");
const ra8_c6proto = @import("ra8_c6proto");
const call_abi = @import("call_abi");
const c = @import("c6link_rpc_h");

const schema = ra8_c6proto.schema;
const codec_rpc = ra8_c6proto.codec_rpc;

const ok: c.ra8_err_t = 0;
const timeout: c.ra8_err_t = 0x108;
const spi_error: c.ra8_err_t = 0x208;
const invalid_size: c.ra8_err_t = 0x105;
const busy: c.ra8_err_t = 0x109;
const null_ptr: c.ra8_err_t = 0x504;
const tlv_hdr: u16 = 4;

const Script = struct {
    issuable: c.ra8_err_t = 0,
    pump_ret: c.ra8_err_t = 0,
    satisfy: bool = true,
    wait_result: c.ra8_err_t = 0,
    decoded_id: schema.RpcId = .invalid,
    decoded_uid: u32 = 0,
    pumps: usize = 0,
};

var script: Script = .{};

export fn priv_c6link_rpc_issuable(open: bool, armed: bool, tx_len: u16) callconv(.c) c.ra8_err_t {
    if (script.issuable != ok) return script.issuable;
    return if (open and !armed and tx_len == 0) ok else busy;
}

export fn priv_c6link_tlv_open(out: [*c]u8, cap: u16, proto_len: u16, body_at: [*c]u16) callconv(.c) c.ra8_err_t {
    _ = out;
    if (@as(usize, tlv_hdr) + proto_len > cap) return invalid_size;
    body_at.* = tlv_hdr;
    return ok;
}

export fn priv_c6link_pump(link: ?*c.fw_c6link_t, max_transactions: u16, stats: ?*c.fw_c6link_stats_t) callconv(.c) c.ra8_err_t {
    _ = max_transactions;
    _ = stats;
    const h = link.?;
    script.pumps += 1;
    const start: usize = @as(usize, @intCast(c.k_ra8_c6link_header_bytes)) + tlv_hdr;
    const body_len: usize = h.tx_len - tlv_hdr;
    if (codec_rpc.decodeRpc(h.tx[start .. start + body_len])) |msg| {
        script.decoded_id = msg.msg_id;
        script.decoded_uid = msg.uid;
    } else |_| {}
    if (script.satisfy) {
        h.wait.satisfied = true;
        h.wait.result = script.wait_result;
    }
    return script.pump_ret;
}

fn take(_: ?*anyopaque, _: ?*const anyopaque) callconv(.c) c.ra8_err_t {
    return ok;
}

fn openLink() c.fw_c6link_t {
    var link = std.mem.zeroes(c.fw_c6link_t);
    link.open = true;
    return link;
}

test "guards reject null, busy and issuable errors" {
    script = .{};
    var link = openLink();
    var req = schema.RpcMessage.initCmd(0, .wifi_start);
    try std.testing.expectEqual(null_ptr, call_abi.priv_c6link_rpc_call(null, &req, 536, take, null));
    try std.testing.expectEqual(null_ptr, call_abi.priv_c6link_rpc_call(&link, null, 536, take, null));
    try std.testing.expectEqual(null_ptr, call_abi.priv_c6link_rpc_call(&link, &req, 536, null, null));

    link.wait.armed = true;
    try std.testing.expectEqual(busy, call_abi.priv_c6link_rpc_call(&link, &req, 536, take, null));

    link.wait.armed = false;
    script = .{ .issuable = 0x106 };
    try std.testing.expectEqual(@as(c.ra8_err_t, 0x106), call_abi.priv_c6link_rpc_call(&link, &req, 536, take, null));
}

test "encodes message, stamps uid, returns wait result, wipes tx" {
    script = .{ .wait_result = 0x321 };
    var link = openLink();
    @memset(&link.tx, 0xAA);
    var req = schema.RpcMessage.initCmd(0, .wifi_start);
    const rc = call_abi.call(&link, &req, .resp_wifi_start, take, null);
    try std.testing.expectEqual(@as(c.ra8_err_t, 0x321), rc);
    try std.testing.expectEqual(@as(usize, 1), script.pumps);
    try std.testing.expectEqual(@as(u32, 1), req.uid);
    try std.testing.expectEqual(@as(u32, 1), script.decoded_uid);
    try std.testing.expectEqual(schema.RpcId.req_wifi_start, script.decoded_id);
    try std.testing.expect(std.mem.allEqual(u8, &link.tx, 0));
    try std.testing.expectEqual(@as(u16, 0), link.tx_len);
    try std.testing.expect(!link.wait.armed);
}

test "timeout records fault; pump error wins; oversize rejects and wipes tx" {
    script = .{ .satisfy = false };
    var link = openLink();
    var req = schema.RpcMessage.initCmd(0, .wifi_stop);
    try std.testing.expectEqual(timeout, call_abi.call(&link, &req, .resp_wifi_stop, take, null));
    try std.testing.expectEqual(@backingInt(schema.RpcId.req_wifi_stop), link.fault.rpc_id);

    script = .{ .pump_ret = spi_error, .satisfy = false };
    try std.testing.expectEqual(spi_error, call_abi.call(&link, &req, .resp_wifi_stop, take, null));

    const huge: [2000]u8 = @splat(0x55);
    var big = schema.RpcMessage.initCmd(0, .{ .ota_write = .{ .ota_data = &huge } });
    @memset(&link.tx, 0xBB);
    try std.testing.expectEqual(invalid_size, call_abi.call(&link, &big, .resp_ota_write, take, null));
    try std.testing.expect(std.mem.allEqual(u8, &link.tx, 0));
}
