//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for `priv_c6link_rpc_consume`: unwrap one control-plane TLV payload,
//! decode it on the stack via zero-allocation `ra8_c6proto.codec_rpc`, and
//! either satisfy the outstanding wait, dispatch an event, or count it as
//! undecodable.

const ra8_c6proto = @import("ra8_c6proto");
const event = @import("fw_c6link_event.zig");
const header = @import("c6link_rpc_c.zig");

const c = header.c;
const schema = ra8_c6proto.schema;
const codec_rpc = ra8_c6proto.codec_rpc;

fn countUndecodable(link: *c.fw_c6link_t) void {
    if (link.stats) |stats| stats.*.undecodable +%= 1;
}

fn answer(link: *c.fw_c6link_t, msg: *const schema.RpcMessage) bool {
    const wait = &link.wait;
    if (!c.priv_c6link_rpc_answers(wait.armed, wait.uid, wait.resp_id, msg.uid, @backingInt(msg.msg_id))) {
        return false;
    }
    const take = wait.take orelse return false;
    wait.result = take(wait.take_ctx, msg);
    wait.satisfied = true;
    return true;
}

fn route(link: *c.fw_c6link_t, msg: *const schema.RpcMessage) bool {
    switch (msg.msg_type) {
        .event => event.dispatch(link, msg),
        .resp => return answer(link, msg),
        else => countUndecodable(link),
    }
    return false;
}

/// `priv_c6link_rpc_consume`: decode one payload and act on it; true when the
/// outstanding wait was satisfied and the pump should stop.
pub export fn priv_c6link_rpc_consume(link: ?*c.fw_c6link_t, payload: ?[*]const u8, len: u16) callconv(.c) bool {
    const handle = link orelse return false;
    const bytes = payload orelse return false;

    var proto_len: u16 = 0;
    const proto = c.priv_c6link_tlv_body(bytes, len, &proto_len);
    if (proto == null) {
        countUndecodable(handle);
        return false;
    }

    const msg = codec_rpc.decodeRpc(proto[0..proto_len]) catch {
        countUndecodable(handle);
        return false;
    };
    if (handle.stats) |stats| stats.*.rpc_in +%= 1;
    return route(handle, &msg);
}
