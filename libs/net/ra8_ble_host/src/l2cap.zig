//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bluetooth Core v5.3/v5.4 L2CAP framing, fixed LE channels (ATT 0x0004,
//! LE Signaling 0x0005, SMP 0x0006), and LE Credit-Based Connection-Oriented
//! Channels (CoC) with bounded static state (zero heap allocation).

const std = @import("std");
const types = @import("types.zig");

const BleError = types.BleError;

/// Fixed LE L2CAP Channel Identifiers (Vol 3 Part A Section 2.1).
pub const Cid = struct {
    pub const null_cid: u16 = 0x0000;
    pub const att: u16 = 0x0004;
    pub const le_signaling: u16 = 0x0005;
    pub const smp: u16 = 0x0006;
    pub const dynamic_min: u16 = 0x0040;
    pub const dynamic_max: u16 = 0x007F;
};

/// L2CAP LE Signaling Command Codes (Vol 3 Part A Section 4).
pub const SigCode = struct {
    pub const command_reject: u8 = 0x01;
    pub const disconnection_req: u8 = 0x06;
    pub const disconnection_rsp: u8 = 0x07;
    pub const conn_param_update_req: u8 = 0x12;
    pub const conn_param_update_rsp: u8 = 0x13;
    pub const le_credit_conn_req: u8 = 0x14;
    pub const le_credit_conn_rsp: u8 = 0x15;
    pub const flow_control_credit_ind: u8 = 0x16;
};

pub const RejectReason = enum(u16) {
    command_not_understood = 0x0000,
    signaling_mtu_exceeded = 0x0001,
    invalid_cid = 0x0002,
};

pub const LeCreditResult = enum(u16) {
    success = 0x0000,
    psm_not_supported = 0x0002,
    no_resources = 0x0004,
    insufficient_authentication = 0x0005,
    insufficient_authorization = 0x0006,
    insufficient_enc_key_size = 0x0007,
    insufficient_encryption = 0x0008,
    invalid_source_cid = 0x0009,
    source_cid_already_allocated = 0x000A,
    unacceptable_parameters = 0x000B,
};

pub const Frame = struct {
    cid: u16,
    payload: []const u8,
};

/// Encode a basic L2CAP frame `[len_lo][len_hi][cid_lo][cid_hi][payload...]`.
pub fn encodeFrame(out: []u8, cid: u16, payload: []const u8) BleError![]const u8 {
    if (payload.len > std.math.maxInt(u16)) return error.InvalidLength;
    const total = 4 + payload.len;
    if (out.len < total) return error.BufferTooSmall;
    types.writeU16Le(out[0..2], @intCast(payload.len));
    types.writeU16Le(out[2..4], cid);
    if (payload.len > 0) @memcpy(out[4..total], payload);
    return out[0..total];
}

/// Decode a basic L2CAP frame.
pub fn decodeFrame(raw: []const u8) BleError!Frame {
    if (raw.len < 4) return error.Truncated;
    const plen: usize = types.readU16Le(raw[0..2]);
    const cid = types.readU16Le(raw[2..4]);
    if (raw.len != 4 + plen) return error.InvalidLength;
    return .{
        .cid = cid,
        .payload = raw[4 .. 4 + plen],
    };
}

/// Decoded L2CAP LE Signaling PDU.
pub const SignalPdu = struct {
    identifier: u8,
    body: Body,

    pub const Body = union(enum) {
        command_reject: struct {
            reason: u16,
            data_len: u8 = 0,
            data: [4]u8 = .{ 0, 0, 0, 0 },
        },
        disconnection_req: struct {
            dcid: u16,
            scid: u16,
        },
        disconnection_rsp: struct {
            dcid: u16,
            scid: u16,
        },
        conn_param_update_req: struct {
            interval_min: u16,
            interval_max: u16,
            latency: u16,
            timeout: u16,
        },
        conn_param_update_rsp: struct {
            result: u16,
        },
        le_credit_conn_req: struct {
            le_psm: u16,
            scid: u16,
            mtu: u16,
            mps: u16,
            initial_credits: u16,
        },
        le_credit_conn_rsp: struct {
            dcid: u16,
            mtu: u16,
            mps: u16,
            initial_credits: u16,
            result: u16,
        },
        flow_control_credit_ind: struct {
            cid: u16,
            credits: u16,
        },
        unknown: struct {
            code: u8,
            data: []const u8,
        },
    };
};

pub fn decodeSignal(payload: []const u8) BleError!SignalPdu {
    if (payload.len < 4) return error.Truncated;
    const code = payload[0];
    const id = payload[1];
    if (id == 0) return error.InvalidPdu;
    const len: usize = types.readU16Le(payload[2..4]);
    if (payload.len != 4 + len) return error.InvalidLength;
    const d = payload[4 .. 4 + len];

    const body: SignalPdu.Body = switch (code) {
        SigCode.command_reject => blk: {
            if (d.len < 2 or d.len > 6) return error.InvalidLength;
            var extra: [4]u8 = .{ 0, 0, 0, 0 };
            const elen = d.len - 2;
            if (elen > 0) @memcpy(extra[0..elen], d[2..]);
            break :blk .{ .command_reject = .{
                .reason = types.readU16Le(d[0..2]),
                .data_len = @intCast(elen),
                .data = extra,
            } };
        },
        SigCode.disconnection_req => blk: {
            if (d.len != 4) return error.InvalidLength;
            break :blk .{ .disconnection_req = .{
                .dcid = types.readU16Le(d[0..2]),
                .scid = types.readU16Le(d[2..4]),
            } };
        },
        SigCode.disconnection_rsp => blk: {
            if (d.len != 4) return error.InvalidLength;
            break :blk .{ .disconnection_rsp = .{
                .dcid = types.readU16Le(d[0..2]),
                .scid = types.readU16Le(d[2..4]),
            } };
        },
        SigCode.conn_param_update_req => blk: {
            if (d.len != 8) return error.InvalidLength;
            break :blk .{ .conn_param_update_req = .{
                .interval_min = types.readU16Le(d[0..2]),
                .interval_max = types.readU16Le(d[2..4]),
                .latency = types.readU16Le(d[4..6]),
                .timeout = types.readU16Le(d[6..8]),
            } };
        },
        SigCode.conn_param_update_rsp => blk: {
            if (d.len != 2) return error.InvalidLength;
            break :blk .{ .conn_param_update_rsp = .{
                .result = types.readU16Le(d[0..2]),
            } };
        },
        SigCode.le_credit_conn_req => blk: {
            if (d.len != 10) return error.InvalidLength;
            break :blk .{ .le_credit_conn_req = .{
                .le_psm = types.readU16Le(d[0..2]),
                .scid = types.readU16Le(d[2..4]),
                .mtu = types.readU16Le(d[4..6]),
                .mps = types.readU16Le(d[6..8]),
                .initial_credits = types.readU16Le(d[8..10]),
            } };
        },
        SigCode.le_credit_conn_rsp => blk: {
            if (d.len != 10) return error.InvalidLength;
            break :blk .{ .le_credit_conn_rsp = .{
                .dcid = types.readU16Le(d[0..2]),
                .mtu = types.readU16Le(d[2..4]),
                .mps = types.readU16Le(d[4..6]),
                .initial_credits = types.readU16Le(d[6..8]),
                .result = types.readU16Le(d[8..10]),
            } };
        },
        SigCode.flow_control_credit_ind => blk: {
            if (d.len != 4) return error.InvalidLength;
            break :blk .{ .flow_control_credit_ind = .{
                .cid = types.readU16Le(d[0..2]),
                .credits = types.readU16Le(d[2..4]),
            } };
        },
        else => .{ .unknown = .{ .code = code, .data = d } },
    };
    return .{ .identifier = id, .body = body };
}

pub fn encodeSignal(out: []u8, pdu: SignalPdu) BleError![]const u8 {
    if (pdu.identifier == 0) return error.InvalidParameter;
    switch (pdu.body) {
        .command_reject => |r| {
            const dlen: usize = 2 + r.data_len;
            if (out.len < 4 + dlen) return error.BufferTooSmall;
            out[0] = SigCode.command_reject;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], @intCast(dlen));
            types.writeU16Le(out[4..6], r.reason);
            if (r.data_len > 0) @memcpy(out[6 .. 6 + r.data_len], r.data[0..r.data_len]);
            return out[0 .. 4 + dlen];
        },
        .disconnection_req => |r| {
            if (out.len < 8) return error.BufferTooSmall;
            out[0] = SigCode.disconnection_req;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], 4);
            types.writeU16Le(out[4..6], r.dcid);
            types.writeU16Le(out[6..8], r.scid);
            return out[0..8];
        },
        .disconnection_rsp => |r| {
            if (out.len < 8) return error.BufferTooSmall;
            out[0] = SigCode.disconnection_rsp;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], 4);
            types.writeU16Le(out[4..6], r.dcid);
            types.writeU16Le(out[6..8], r.scid);
            return out[0..8];
        },
        .conn_param_update_req => |r| {
            if (out.len < 12) return error.BufferTooSmall;
            out[0] = SigCode.conn_param_update_req;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], 8);
            types.writeU16Le(out[4..6], r.interval_min);
            types.writeU16Le(out[6..8], r.interval_max);
            types.writeU16Le(out[8..10], r.latency);
            types.writeU16Le(out[10..12], r.timeout);
            return out[0..12];
        },
        .conn_param_update_rsp => |r| {
            if (out.len < 6) return error.BufferTooSmall;
            out[0] = SigCode.conn_param_update_rsp;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], 2);
            types.writeU16Le(out[4..6], r.result);
            return out[0..6];
        },
        .le_credit_conn_req => |r| {
            if (out.len < 14) return error.BufferTooSmall;
            out[0] = SigCode.le_credit_conn_req;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], 10);
            types.writeU16Le(out[4..6], r.le_psm);
            types.writeU16Le(out[6..8], r.scid);
            types.writeU16Le(out[8..10], r.mtu);
            types.writeU16Le(out[10..12], r.mps);
            types.writeU16Le(out[12..14], r.initial_credits);
            return out[0..14];
        },
        .le_credit_conn_rsp => |r| {
            if (out.len < 14) return error.BufferTooSmall;
            out[0] = SigCode.le_credit_conn_rsp;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], 10);
            types.writeU16Le(out[4..6], r.dcid);
            types.writeU16Le(out[6..8], r.mtu);
            types.writeU16Le(out[8..10], r.mps);
            types.writeU16Le(out[10..12], r.initial_credits);
            types.writeU16Le(out[12..14], r.result);
            return out[0..14];
        },
        .flow_control_credit_ind => |r| {
            if (out.len < 8) return error.BufferTooSmall;
            out[0] = SigCode.flow_control_credit_ind;
            out[1] = pdu.identifier;
            types.writeU16Le(out[2..4], 4);
            types.writeU16Le(out[4..6], r.cid);
            types.writeU16Le(out[6..8], r.credits);
            return out[0..8];
        },
        .unknown => return error.InvalidOpcode,
    }
}

/// Validate LE Connection Parameter Update parameters per Core v5.4 Vol 3 Part A 4.20.
pub fn connParamsValid(interval_min: u16, interval_max: u16, latency: u16, timeout: u16) bool {
    if (interval_min < 0x0006 or interval_max > 0x0C80 or interval_min > interval_max) return false;
    if (latency > 0x01F3) return false;
    if (timeout < 0x000A or timeout > 0x0C80) return false;
    const lhs: u32 = @as(u32, timeout) * 4;
    const rhs: u32 = (@as(u32, 1) + latency) * @as(u32, interval_max);
    return lhs > rhs;
}

pub const max_coc_channels: usize = 4;
pub const max_psm_listeners: usize = 4;

pub const CocChannel = struct {
    in_use: bool = false,
    conn_handle: u12 = 0,
    psm: u16 = 0,
    local_cid: u16 = 0,
    remote_cid: u16 = 0,
    peer_mtu: u16 = 0,
    peer_mps: u16 = 0,
    tx_credits: u16 = 0,
    rx_credits: u16 = 0,
};

/// L2CAP LE Signaling and Credit-Based CoC Channel Manager.
pub const L2cap = struct {
    next_id: u8 = 1,
    registered_psms: [max_psm_listeners]u16 = @splat(0),
    channels: [max_coc_channels]CocChannel = @splat(.{}),

    pub fn reset(self: *L2cap) void {
        self.next_id = 1;
        self.channels = @splat(.{});
    }

    pub fn registerPsm(self: *L2cap, psm: u16) BleError!void {
        if (psm == 0) return error.InvalidParameter;
        for (self.registered_psms) |p| {
            if (p == psm) return;
        }
        for (&self.registered_psms) |*p| {
            if (p.* == 0) {
                p.* = psm;
                return;
            }
        }
        return error.OutOfResources;
    }

    pub fn hasPsm(self: *const L2cap, psm: u16) bool {
        if (psm == 0) return false;
        for (self.registered_psms) |p| {
            if (p == psm) return true;
        }
        return false;
    }

    pub fn allocId(self: *L2cap) u8 {
        const id = self.next_id;
        self.next_id = if (self.next_id == 255) 1 else self.next_id + 1;
        return id;
    }

    pub fn clearConnection(self: *L2cap, conn_handle: u12) void {
        for (&self.channels) |*ch| {
            if (ch.in_use and ch.conn_handle == conn_handle) {
                ch.* = .{};
            }
        }
    }

    pub fn findByLocalCid(self: *L2cap, conn_handle: u12, local_cid: u16) ?*CocChannel {
        for (&self.channels) |*ch| {
            if (ch.in_use and ch.conn_handle == conn_handle and ch.local_cid == local_cid) {
                return ch;
            }
        }
        return null;
    }

    pub fn findByRemoteCid(self: *L2cap, conn_handle: u12, remote_cid: u16) ?*CocChannel {
        for (&self.channels) |*ch| {
            if (ch.in_use and ch.conn_handle == conn_handle and ch.remote_cid == remote_cid) {
                return ch;
            }
        }
        return null;
    }

    pub const SignalingOutcome = struct {
        response: ?[]const u8 = null,
        accepted_conn_update: ?struct {
            interval_min: u16,
            interval_max: u16,
            latency: u16,
            timeout: u16,
        } = null,
        conn_update_rsp_result: ?u16 = null,
    };

    /// Build an L2CAP Connection Parameter Update Request frame (Peripheral -> Central).
    pub fn buildConnParamUpdateReq(
        self: *L2cap,
        out_frame: []u8,
        interval_min: u16,
        interval_max: u16,
        latency: u16,
        timeout: u16,
    ) BleError![]const u8 {
        if (!connParamsValid(interval_min, interval_max, latency, timeout)) {
            return error.InvalidParameter;
        }
        var sig_buf: [16]u8 = undefined;
        const s = try encodeSignal(&sig_buf, .{
            .identifier = self.allocId(),
            .body = .{ .conn_param_update_req = .{
                .interval_min = interval_min,
                .interval_max = interval_max,
                .latency = latency,
                .timeout = timeout,
            } },
        });
        return encodeFrame(out_frame, Cid.le_signaling, s);
    }

    pub fn handleSignaling(
        self: *L2cap,
        conn_handle: u12,
        payload: []const u8,
        rsp_buf: []u8,
    ) BleError!?[]const u8 {
        const res = try self.handleSignalingWithRole(conn_handle, .central, payload, rsp_buf);
        return res.response;
    }

    pub fn handleSignalingWithRole(
        self: *L2cap,
        conn_handle: u12,
        local_role: types.Role,
        payload: []const u8,
        rsp_buf: []u8,
    ) BleError!SignalingOutcome {
        const sig = decodeSignal(payload) catch |err| {
            if (payload.len >= 2 and payload[1] != 0) {
                var tmp: [16]u8 = undefined;
                const s = try encodeSignal(&tmp, .{
                    .identifier = payload[1],
                    .body = .{ .command_reject = .{
                        .reason = @backingInt(RejectReason.command_not_understood),
                    } },
                });
                return .{ .response = try encodeFrame(rsp_buf, Cid.le_signaling, s) };
            }
            return err;
        };

        var tmp: [32]u8 = undefined;
        switch (sig.body) {
            .conn_param_update_req => |req| {
                // Core v5.4 Vol 3 Part A 4.20: only Peripheral may send req to Central.
                if (local_role != .central) {
                    const s = try encodeSignal(&tmp, .{
                        .identifier = sig.identifier,
                        .body = .{ .command_reject = .{
                            .reason = @backingInt(RejectReason.command_not_understood),
                        } },
                    });
                    return .{ .response = try encodeFrame(rsp_buf, Cid.le_signaling, s) };
                }
                const ok = connParamsValid(req.interval_min, req.interval_max, req.latency, req.timeout);
                const s = try encodeSignal(&tmp, .{
                    .identifier = sig.identifier,
                    .body = .{ .conn_param_update_rsp = .{
                        .result = if (ok) 0x0000 else 0x0001,
                    } },
                });
                return .{
                    .response = try encodeFrame(rsp_buf, Cid.le_signaling, s),
                    .accepted_conn_update = if (ok) .{
                        .interval_min = req.interval_min,
                        .interval_max = req.interval_max,
                        .latency = req.latency,
                        .timeout = req.timeout,
                    } else null,
                };
            },
            .le_credit_conn_req => |req| {
                var result: LeCreditResult = .success;
                var dcid: u16 = 0;
                const local_mtu: u16 = types.max_att_mtu;
                const local_mps: u16 = types.max_att_mtu;
                const init_credits: u16 = 4;

                if (!self.hasPsm(req.le_psm)) {
                    result = .psm_not_supported;
                } else if (req.scid < Cid.dynamic_min or req.scid > Cid.dynamic_max) {
                    result = .invalid_source_cid;
                } else if (req.mtu < 23 or req.mps < 23) {
                    result = .unacceptable_parameters;
                } else if (self.findByRemoteCid(conn_handle, req.scid) != null) {
                    result = .source_cid_already_allocated;
                } else if (self.allocChannel(conn_handle, req.le_psm, req.scid, req.mtu, req.mps, req.initial_credits, init_credits)) |ch| {
                    dcid = ch.local_cid;
                } else {
                    result = .no_resources;
                }

                const s = try encodeSignal(&tmp, .{
                    .identifier = sig.identifier,
                    .body = .{ .le_credit_conn_rsp = .{
                        .dcid = dcid,
                        .mtu = if (result == .success) local_mtu else 0,
                        .mps = if (result == .success) local_mps else 0,
                        .initial_credits = if (result == .success) init_credits else 0,
                        .result = @backingInt(result),
                    } },
                });
                return .{ .response = try encodeFrame(rsp_buf, Cid.le_signaling, s) };
            },
            .disconnection_req => |req| {
                if (self.findByLocalCid(conn_handle, req.dcid)) |ch| {
                    if (ch.remote_cid == req.scid) {
                        ch.* = .{};
                        const s = try encodeSignal(&tmp, .{
                            .identifier = sig.identifier,
                            .body = .{ .disconnection_rsp = .{
                                .dcid = req.dcid,
                                .scid = req.scid,
                            } },
                        });
                        return .{ .response = try encodeFrame(rsp_buf, Cid.le_signaling, s) };
                    }
                }
                {
                    var data: [4]u8 = undefined;
                    types.writeU16Le(data[0..2], req.dcid);
                    types.writeU16Le(data[2..4], req.scid);
                    const s = try encodeSignal(&tmp, .{
                        .identifier = sig.identifier,
                        .body = .{ .command_reject = .{
                            .reason = @backingInt(RejectReason.invalid_cid),
                            .data_len = 4,
                            .data = data,
                        } },
                    });
                    return .{ .response = try encodeFrame(rsp_buf, Cid.le_signaling, s) };
                }
            },
            .flow_control_credit_ind => |ind| {
                if (self.findByRemoteCid(conn_handle, ind.cid)) |ch| {
                    const sum: u32 = @as(u32, ch.tx_credits) + @as(u32, ind.credits);
                    if (sum > 65535) {
                        const dcid = ch.remote_cid;
                        const scid = ch.local_cid;
                        ch.* = .{};
                        const s = try encodeSignal(&tmp, .{
                            .identifier = self.allocId(),
                            .body = .{ .disconnection_req = .{ .dcid = dcid, .scid = scid } },
                        });
                        return .{ .response = try encodeFrame(rsp_buf, Cid.le_signaling, s) };
                    }
                    ch.tx_credits = @intCast(sum);
                }
                return .{};
            },
            .conn_param_update_rsp => |rsp| return .{ .conn_update_rsp_result = rsp.result },
            .command_reject, .disconnection_rsp, .le_credit_conn_rsp => return .{},
            .unknown => {
                const s = try encodeSignal(&tmp, .{
                    .identifier = sig.identifier,
                    .body = .{ .command_reject = .{
                        .reason = @backingInt(RejectReason.command_not_understood),
                    } },
                });
                return .{ .response = try encodeFrame(rsp_buf, Cid.le_signaling, s) };
            },
        }
    }

    fn allocChannel(
        self: *L2cap,
        conn_handle: u12,
        psm: u16,
        remote_cid: u16,
        peer_mtu: u16,
        peer_mps: u16,
        tx_credits: u16,
        rx_credits: u16,
    ) ?*CocChannel {
        for (&self.channels, 0..) |*ch, idx| {
            if (!ch.in_use) {
                ch.* = .{
                    .in_use = true,
                    .conn_handle = conn_handle,
                    .psm = psm,
                    .local_cid = Cid.dynamic_min + @as(u16, @intCast(idx)),
                    .remote_cid = remote_cid,
                    .peer_mtu = peer_mtu,
                    .peer_mps = peer_mps,
                    .tx_credits = tx_credits,
                    .rx_credits = rx_credits,
                };
                return ch;
            }
        }
        return null;
    }
};

const testing = std.testing;

test "L2CAP basic frame encode/decode" {
    var buf: [32]u8 = undefined;
    const f = try encodeFrame(&buf, Cid.att, &.{ 0x02, 0xF7, 0x00 });
    try testing.expectEqualSlices(u8, &.{ 0x03, 0x00, 0x04, 0x00, 0x02, 0xF7, 0x00 }, f);

    const dec = try decodeFrame(f);
    try testing.expectEqual(Cid.att, dec.cid);
    try testing.expectEqualSlices(u8, &.{ 0x02, 0xF7, 0x00 }, dec.payload);
}

test "L2CAP Connection Parameter Update accept and reject" {
    var mgr = L2cap{};
    var req_buf: [32]u8 = undefined;
    var rsp_buf: [64]u8 = undefined;

    // Valid params: interval 24..40 (30..50ms), latency 0, timeout 200 (2000ms).
    const ok_req = try encodeSignal(&req_buf, .{
        .identifier = 7,
        .body = .{ .conn_param_update_req = .{
            .interval_min = 0x0018,
            .interval_max = 0x0028,
            .latency = 0,
            .timeout = 0x00C8,
        } },
    });
    const ok_l2 = (try mgr.handleSignaling(1, ok_req, &rsp_buf)).?;
    const ok_dec = try decodeSignal((try decodeFrame(ok_l2)).payload);
    try testing.expectEqual(@as(u8, 7), ok_dec.identifier);
    try testing.expectEqual(@as(u16, 0x0000), ok_dec.body.conn_param_update_rsp.result);

    // Invalid params: interval_min > interval_max.
    const bad_req = try encodeSignal(&req_buf, .{
        .identifier = 8,
        .body = .{ .conn_param_update_req = .{
            .interval_min = 0x0050,
            .interval_max = 0x0020,
            .latency = 0,
            .timeout = 0x00C8,
        } },
    });
    const bad_l2 = (try mgr.handleSignaling(1, bad_req, &rsp_buf)).?;
    const bad_dec = try decodeSignal((try decodeFrame(bad_l2)).payload);
    try testing.expectEqual(@as(u16, 0x0001), bad_dec.body.conn_param_update_rsp.result);
}

test "L2CAP LE Credit-Based CoC open, credit replenishment, overflow disconnect, unknown command reject" {
    var mgr = L2cap{};
    try mgr.registerPsm(0x0080);

    var req_buf: [32]u8 = undefined;
    var rsp_buf: [64]u8 = undefined;

    // Unsupported PSM rejected.
    const bad_psm = try encodeSignal(&req_buf, .{
        .identifier = 1,
        .body = .{ .le_credit_conn_req = .{
            .le_psm = 0x0099,
            .scid = 0x0040,
            .mtu = 128,
            .mps = 128,
            .initial_credits = 10,
        } },
    });
    const r1 = try decodeSignal((try decodeFrame((try mgr.handleSignaling(1, bad_psm, &rsp_buf)).?)).payload);
    try testing.expectEqual(@backingInt(LeCreditResult.psm_not_supported), r1.body.le_credit_conn_rsp.result);

    // Supported PSM succeeds.
    const open_req = try encodeSignal(&req_buf, .{
        .identifier = 2,
        .body = .{ .le_credit_conn_req = .{
            .le_psm = 0x0080,
            .scid = 0x0041,
            .mtu = 128,
            .mps = 128,
            .initial_credits = 10,
        } },
    });
    const r2 = try decodeSignal((try decodeFrame((try mgr.handleSignaling(1, open_req, &rsp_buf)).?)).payload);
    try testing.expectEqual(@backingInt(LeCreditResult.success), r2.body.le_credit_conn_rsp.result);
    const dcid = r2.body.le_credit_conn_rsp.dcid;
    try testing.expect(dcid >= Cid.dynamic_min);

    // Add valid credits.
    const add_cred = try encodeSignal(&req_buf, .{
        .identifier = 3,
        .body = .{ .flow_control_credit_ind = .{ .cid = 0x0041, .credits = 5 } },
    });
    try testing.expectEqual(@as(?[]const u8, null), try mgr.handleSignaling(1, add_cred, &rsp_buf));
    try testing.expectEqual(@as(u16, 15), mgr.findByRemoteCid(1, 0x0041).?.tx_credits);

    // Credit overflow (> 65535) forces Disconnection Request and closes channel.
    const ovf_cred = try encodeSignal(&req_buf, .{
        .identifier = 4,
        .body = .{ .flow_control_credit_ind = .{ .cid = 0x0041, .credits = 65530 } },
    });
    const disc_l2 = (try mgr.handleSignaling(1, ovf_cred, &rsp_buf)).?;
    const disc_sig = try decodeSignal((try decodeFrame(disc_l2)).payload);
    try testing.expectEqual(@as(u16, 0x0041), disc_sig.body.disconnection_req.dcid);
    try testing.expectEqual(dcid, disc_sig.body.disconnection_req.scid);
    try testing.expectEqual(@as(?*CocChannel, null), mgr.findByRemoteCid(1, 0x0041));

    // Unknown signaling code receives Command Reject (0x0000).
    const unknown_sig = [_]u8{ 0xFE, 0x09, 0x00, 0x00 };
    const rej_l2 = (try mgr.handleSignaling(1, &unknown_sig, &rsp_buf)).?;
    const rej = try decodeSignal((try decodeFrame(rej_l2)).payload);
    try testing.expectEqual(@as(u8, 0x09), rej.identifier);
    try testing.expectEqual(@backingInt(RejectReason.command_not_understood), rej.body.command_reject.reason);
}
