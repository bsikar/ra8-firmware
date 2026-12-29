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
const header = @import("c6link_rpc_api.zig");
const rpc_wait = @import("internal/rpc_wait.zig");
const tlv = @import("internal/tlv.zig");

const c = header.c;
const schema = c6proto.schema;
const codec_rpc = c6proto.codec_rpc;

const header_bytes: usize = @intCast(c.ra8_c6link_header_bytes);
const max_payload: u16 = @intCast(c.ra8_c6link_max_payload);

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
    link.wait = .{};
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

    link.wait = .{};
    link.wait.uid = req.uid;
    link.wait.resp_id = @backingInt(resp_id);
    link.wait.take = take;
    link.wait.take_ctx = take_ctx;
    link.wait.result = Err.ok;
    link.wait.armed = true;

    var stats: c.Stats = .{};
    const pumped = pump_mod.runPump(link, @intCast(c.ra8_c6link_rpc_transfers), &stats);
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
pub fn rpcCall(
    link: ?*c.Link,
    req_v: ?*anyopaque,
    resp_id: u32,
    take: c.TakeFn,
    take_ctx: ?*anyopaque,
) c.Ra8Err {
    const handle = link orelse return Err.null_ptr;
    const req: *schema.RpcMessage = @ptrCast(@alignCast(req_v orelse return Err.null_ptr));
    return call(handle, req, @fromBackingInt(resp_id), take, take_ctx);
}

test {
    std.testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const call_abi = abi_self;
    const test_tlv_mod = @import("internal/tlv.zig");
    const test_pump_mod = @import("fw_c6link_pump.zig");

    const t_schema = c6proto.schema;
    const t_codec_rpc = c6proto.codec_rpc;

    const ok: c.Ra8Err = 0;
    const timeout: c.Ra8Err = 0x108;
    const spi_error: c.Ra8Err = 0x208;
    const invalid_size: c.Ra8Err = 0x105;
    const busy: c.Ra8Err = 0x109;
    const not_initialized: c.Ra8Err = 0x10F;
    const null_ptr: c.Ra8Err = 0x504;

    const Script = struct {
        pump_ret: c.Ra8Err = 0,
        satisfy: bool = true,
        wait_result: c.Ra8Err = 0,
        decoded_id: t_schema.RpcId = .invalid,
        decoded_uid: u32 = 0,
        pumps: usize = 0,
    };

    var script: Script = .{};

    fn pumpHook(h: *c.Link, _: u16, _: *c.Stats) u16 {
        script.pumps += 1;
        const hdr: usize = @intCast(c.ra8_c6link_header_bytes);
        if (test_tlv_mod.body(h.tx[hdr..][0..h.tx_len])) |body| {
            if (t_codec_rpc.decodeRpc(body)) |msg| {
                script.decoded_id = msg.msg_id;
                script.decoded_uid = msg.uid;
            } else |_| {}
        }
        if (script.satisfy) {
            h.wait.satisfied = true;
            h.wait.result = script.wait_result;
        }
        return script.pump_ret;
    }

    fn take(_: ?*anyopaque, _: ?*const anyopaque) c.Ra8Err {
        return ok;
    }

    fn openLink() c.Link {
        test_pump_mod.test_hook = pumpHook;
        var link: c.Link = .{};
        link.open = true;
        return link;
    }

    test "guards reject null, busy and closed link" {
        script = .{};
        var link = openLink();
        var req = t_schema.RpcMessage.initCmd(0, .wifi_start);
        try std.testing.expectEqual(null_ptr, call_abi.rpcCall(null, &req, 536, take, null));
        try std.testing.expectEqual(null_ptr, call_abi.rpcCall(&link, null, 536, take, null));
        try std.testing.expectEqual(null_ptr, call_abi.rpcCall(&link, &req, 536, null, null));

        link.wait.armed = true;
        try std.testing.expectEqual(busy, call_abi.rpcCall(&link, &req, 536, take, null));

        link.wait.armed = false;
        link.open = false;
        try std.testing.expectEqual(not_initialized, call_abi.rpcCall(&link, &req, 536, take, null));
    }

    test "encodes message, stamps uid, returns wait result, wipes tx" {
        script = .{ .wait_result = 0x321 };
        var link = openLink();
        @memset(&link.tx, 0xAA);
        var req = t_schema.RpcMessage.initCmd(0, .wifi_start);
        const rc = call_abi.call(&link, &req, .resp_wifi_start, take, null);
        try std.testing.expectEqual(@as(c.Ra8Err, 0x321), rc);
        try std.testing.expectEqual(@as(usize, 1), script.pumps);
        try std.testing.expectEqual(@as(u32, 1), req.uid);
        try std.testing.expectEqual(@as(u32, 1), script.decoded_uid);
        try std.testing.expectEqual(t_schema.RpcId.req_wifi_start, script.decoded_id);
        try std.testing.expect(std.mem.allEqual(u8, &link.tx, 0));
        try std.testing.expectEqual(@as(u16, 0), link.tx_len);
        try std.testing.expect(!link.wait.armed);
    }

    test "timeout records fault; pump error wins; oversize rejects and wipes tx" {
        script = .{ .satisfy = false };
        var link = openLink();
        var req = t_schema.RpcMessage.initCmd(0, .wifi_stop);
        try std.testing.expectEqual(timeout, call_abi.call(&link, &req, .resp_wifi_stop, take, null));
        try std.testing.expectEqual(@backingInt(t_schema.RpcId.req_wifi_stop), link.fault.rpc_id);

        script = .{ .pump_ret = spi_error, .satisfy = false };
        try std.testing.expectEqual(spi_error, call_abi.call(&link, &req, .resp_wifi_stop, take, null));

        const huge: [2000]u8 = @splat(0x55);
        var big = t_schema.RpcMessage.initCmd(0, .{ .ota_write = .{ .ota_data = &huge } });
        @memset(&link.tx, 0xBB);
        try std.testing.expectEqual(invalid_size, call_abi.call(&link, &big, .resp_ota_write, take, null));
        try std.testing.expect(std.mem.allEqual(u8, &link.tx, 0));
    }
};
