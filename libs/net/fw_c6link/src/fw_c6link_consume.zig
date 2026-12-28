//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Control-plane RPC consumer: unwrap one TLV payload, decode it on the stack
//! via zero-allocation `c6proto.codec_rpc`, and either satisfy the outstanding
//! wait, dispatch an event, or count it as undecodable.

const builtin = @import("builtin");
const c6proto = @import("c6proto");
const event = @import("fw_c6link_event.zig");
const header = @import("c6link_rpc_c.zig");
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

/// `priv_c6link_rpc_consume`: C ABI wrapper over `consume`.
pub export fn priv_c6link_rpc_consume(link: ?*c.Link, payload: ?[*]const u8, len: u16) callconv(.c) bool {
    const handle = link orelse return false;
    const bytes = payload orelse return false;
    return consume(handle, bytes[0..len]);
}
