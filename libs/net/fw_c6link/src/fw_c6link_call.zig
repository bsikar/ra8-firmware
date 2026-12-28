//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Encode a `c6proto.schema.RpcMessage` directly into the link transmit
//! buffer via `c6proto.codec_rpc`, arm the single wait slot, and pump
//! until the response arrives or the transfer budget runs out.

const std = @import("std");
const c6proto = @import("c6proto");
const Err = @import("abi_err.zig");
const pump_mod = @import("fw_c6link_pump.zig");
const header = @import("c6link_rpc_c.zig");
const rpc_wait = @import("internal/rpc_wait.zig");
const tlv = @import("internal/tlv.zig");

const c = header.c;
const schema = c6proto.schema;
const codec_rpc = c6proto.codec_rpc;

const header_bytes: usize = @intCast(c.k_ra8_c6link_header_bytes);
const max_payload: u16 = @intCast(c.k_ra8_c6link_max_payload);

fn stage(link: *c.Link, req: *const schema.RpcMessage) c.Ra8Err {
    link.tx_len = 0;
    const packed_len = codec_rpc.encodedRpcSize(req) catch return Err.invalid_size;
    if (packed_len > max_payload) return Err.invalid_size;

    const payload = link.tx[header_bytes..][0..max_payload];
    const body_at = tlv.open(payload, @intCast(packed_len)) orelse return Err.invalid_size;
    const start: usize = @intCast(body_at);
    const out = link.tx[header_bytes + start .. header_bytes + start + packed_len];
    const encoded = codec_rpc.encodeRpc(req, out) catch return Err.validation_failed;
    if (encoded.len != packed_len) return Err.validation_failed;

    link.tx_len = @intCast(start + packed_len);
    link.tx_if = @intCast(c.ESP_SERIAL_IF);
    return Err.ok;
}

fn clear(link: *c.Link) void {
    link.wait = std.mem.zeroes(c.Wait);
    link.tx_len = 0;
    std.crypto.secureZero(u8, &link.tx);
}

/// Idiomatic Zig helper: stamp `req.uid`, encode, pump, and wipe tx buffer.
pub fn call(
    link: *c.Link,
    req: *schema.RpcMessage,
    resp_id: schema.RpcId,
    take: c.TakeFn,
    take_ctx: ?*anyopaque,
) c.Ra8Err {
    if (take == null) return Err.null_ptr;
    rpc_wait.issuable(
        link.open,
        .{ .uid = link.wait.uid, .resp_id = link.wait.resp_id, .armed = link.wait.armed },
        link.tx_len,
    ) catch |e| return switch (e) {
        error.NotInitialized => Err.not_initialized,
        error.Busy => Err.busy,
    };

    link.next_uid +%= 1;
    req.uid = link.next_uid;
    const staged = stage(link, req);
    if (staged != Err.ok) {
        std.crypto.secureZero(u8, &link.tx);
        return staged;
    }

    link.wait = std.mem.zeroes(c.Wait);
    link.wait.uid = req.uid;
    link.wait.resp_id = @backingInt(resp_id);
    link.wait.take = take;
    link.wait.take_ctx = take_ctx;
    link.wait.result = Err.ok;
    link.wait.armed = true;

    var stats = std.mem.zeroes(c.Stats);
    const pumped = pump_mod.runPump(link, @intCast(c.k_ra8_c6link_rpc_transfers), &stats);
    const got = link.wait.satisfied;
    const result = link.wait.result;
    clear(link);

    if (pumped != Err.ok) return pumped;
    if (!got) {
        link.fault.rpc_id = @backingInt(req.msg_id);
        link.fault.resp = 0;
        return Err.timeout;
    }
    return result;
}

/// C ABI wrapper for `call`; `req_v` points to a `c6proto.schema.RpcMessage`.
pub export fn priv_c6link_rpc_call(
    link: ?*c.Link,
    req_v: ?*anyopaque,
    resp_id: u32,
    take: c.TakeFn,
    take_ctx: ?*anyopaque,
) callconv(.c) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const req: *schema.RpcMessage = @ptrCast(@alignCast(req_v orelse return Err.null_ptr));
    return call(handle, req, @fromBackingInt(resp_id), take, take_ctx);
}
