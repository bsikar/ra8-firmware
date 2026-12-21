//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared codec-verifying `priv_c6link_pump` harness for `fw_c6link` ABI tests:
//! decodes the real protobuf bytes staged in `link.tx` via `ra8_c6proto.codec_rpc`
//! and delivers scripted `schema.RpcMessage` responses to `link.wait.take`.

const ra8_c6proto = @import("ra8_c6proto");
const c = @import("c6link_rpc_h");

const schema = ra8_c6proto.schema;
const codec_rpc = ra8_c6proto.codec_rpc;

pub const tlv_hdr: u16 = 4;
pub const ok: c.ra8_err_t = 0;
pub const busy: c.ra8_err_t = 0x109;
pub const invalid_size: c.ra8_err_t = 0x105;

pub const Hook = *const fn (link: *c.fw_c6link_t, req: *const schema.RpcMessage, call_idx: usize) ?schema.RpcMessage;

pub const State = struct {
    calls: usize = 0,
    last_req: schema.RpcMessage = .{},
    reqs: [8]schema.RpcMessage = @splat(.{}),
    resp_ids: [8]u32 = @splat(0),
    fault_id: u32 = 0,
    fault_resp: i32 = 0,
    verdict: c.ra8_err_t = 0,
    pump_ret: c.ra8_err_t = 0,
    hook: ?Hook = null,
};

pub var state: State = .{};

pub fn reset(hook: ?Hook) void {
    state = .{ .hook = hook };
}

pub fn openLink() c.fw_c6link_t {
    var link = @import("std").mem.zeroes(c.fw_c6link_t);
    link.open = true;
    return link;
}

comptime {
    _ = exports;
}

pub const exports = struct {
    pub export fn priv_c6link_rpc_issuable(open: bool, armed: bool, tx_len: u16) callconv(.c) c.ra8_err_t {
        return if (open and !armed and tx_len == 0) ok else busy;
    }

    pub export fn priv_c6link_tlv_open(_: [*c]u8, cap: u16, proto_len: u16, body_at: [*c]u16) callconv(.c) c.ra8_err_t {
        if (@as(usize, tlv_hdr) + proto_len > cap) return invalid_size;
        body_at.* = tlv_hdr;
        return ok;
    }

    pub export fn priv_c6link_resp(_: ?*c.fw_c6link_t, rpc_id: u32, resp: i32) callconv(.c) c.ra8_err_t {
        state.fault_id = rpc_id;
        state.fault_resp = resp;
        if (state.verdict != 0) return state.verdict;
        return if (resp == 0) ok else 0x406;
    }

    pub export fn priv_c6link_pump(link: ?*c.fw_c6link_t, _: u16, _: ?*c.fw_c6link_stats_t) callconv(.c) c.ra8_err_t {
        const h = link.?;
        const idx = state.calls;
        state.calls += 1;
        const start: usize = @as(usize, @intCast(c.k_ra8_c6link_header_bytes)) + tlv_hdr;
        const body_len: usize = h.tx_len - tlv_hdr;
        const decoded = codec_rpc.decodeRpc(h.tx[start .. start + body_len]) catch return 0x406;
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
};
