//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared codec-verifying pump harness for `fw_c6link` ABI tests:
//! decodes the real TLV + protobuf bytes staged in `link.tx` via `c6proto.codec_rpc`
//! and delivers scripted `schema.RpcMessage` responses to `link.wait.take`.

const c6proto = @import("c6proto");
const c = @import("c6link_rpc_h");
const lib = @import("c6link_lib");

const schema = c6proto.schema;
const codec_rpc = c6proto.codec_rpc;

pub const ok: c.Ra8Err = 0;

pub const Hook = *const fn (link: *c.Link, req: *const schema.RpcMessage, call_idx: usize) ?schema.RpcMessage;

pub const State = struct {
    calls: usize = 0,
    last_req: schema.RpcMessage = .{},
    reqs: [8]schema.RpcMessage = @splat(.{}),
    resp_ids: [8]u32 = @splat(0),
    pump_ret: c.Ra8Err = 0,
    hook: ?Hook = null,
};

pub var state: State = .{};

pub fn reset(hook: ?Hook) void {
    state = .{ .hook = hook };
    lib.pump.test_hook = pumpHook;
}

pub fn openLink() c.Link {
    var link = @import("std").mem.zeroes(c.Link);
    link.open = true;
    return link;
}

fn pumpHook(h: *c.Link, _: u16, _: *c.Stats) u16 {
    const idx = state.calls;
    state.calls += 1;
    const hdr: usize = @intCast(c.k_ra8_c6link_header_bytes);
    const body = lib.tlv.body(h.tx[hdr..][0..h.tx_len]) orelse return 0x406;
    const decoded = codec_rpc.decodeRpc(body) catch return 0x406;
    state.last_req = decoded;
    if (idx < state.reqs.len) {
        state.reqs[idx] = decoded;
        state.resp_ids[idx] = h.wait.resp_id;
    }
    if (state.pump_ret != ok) return state.pump_ret;
    if (state.hook) |fn_hook| {
        if (fn_hook(h, &decoded, idx)) |reply| {
            const take = h.wait.take orelse return ok;
            h.wait.result = take(h.wait.take_ctx, &reply);
            h.wait.satisfied = true;
        }
    }
    return ok;
}
