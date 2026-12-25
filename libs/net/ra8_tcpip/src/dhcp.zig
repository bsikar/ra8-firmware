//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 2131 / RFC 2132 freestanding DHCPv4 client state machine and wire codec.
//! Zero heap allocation; supports DISCOVER -> OFFER -> REQUEST -> ACK (DORA),
//! NAK recovery, T1 renewal, T2 rebinding, lease expiry, and RELEASE.

const std = @import("std");
const types = @import("types.zig");

pub const client_port: u16 = 68;
pub const server_port: u16 = 67;
pub const fixed_header_len: usize = 236;
pub const magic_cookie: [4]u8 = .{ 99, 130, 83, 99 };
pub const min_packet_len: usize = fixed_header_len + magic_cookie.len;

pub const Op = enum(u8) {
    bootrequest = 1,
    bootreply = 2,
    _,
};

pub const MessageType = enum(u8) {
    discover = 1,
    offer = 2,
    request = 3,
    decline = 4,
    ack = 5,
    nak = 6,
    release = 7,
    inform = 8,
    _,
};

pub const OptionCode = enum(u8) {
    pad = 0,
    subnet_mask = 1,
    router = 3,
    dns_server = 6,
    requested_ip = 50,
    lease_time = 51,
    message_type = 53,
    server_id = 54,
    param_request_list = 55,
    renewal_t1 = 58,
    rebinding_t2 = 59,
    end = 255,
    _,
};

pub const ParsedMessage = struct {
    op: Op,
    xid: u32,
    yiaddr: types.Ipv4Addr,
    siaddr: types.Ipv4Addr,
    chaddr: types.MacAddr,
    msg_type: ?MessageType = null,
    server_id: ?types.Ipv4Addr = null,
    subnet_mask: ?types.Ipv4Addr = null,
    router: ?types.Ipv4Addr = null,
    dns_server: ?types.Ipv4Addr = null,
    requested_ip: ?types.Ipv4Addr = null,
    lease_time_s: ?u32 = null,
    t1_s: ?u32 = null,
    t2_s: ?u32 = null,
};

pub const Lease = struct {
    ip: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    subnet_mask: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    gateway: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    dns_server: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    server_id: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    lease_time_s: u32 = 0,
    t1_s: u32 = 0,
    t2_s: u32 = 0,
    acquired_at_ms: u64 = 0,
};

pub const State = enum {
    idle,
    selecting,
    requesting,
    bound,
    renewing,
    rebinding,
};

/// Action emitted by `DhcpClient` to be transmitted over UDP by the stack.
pub const TxAction = struct {
    dst_ip: types.Ipv4Addr,
    use_zero_src_ip: bool,
    len: usize,
};

/// Parse a DHCPv4 UDP payload (BOOTP fixed header + magic cookie + TLV options).
pub fn parseMessage(buf: []const u8) types.Error!ParsedMessage {
    if (buf.len < min_packet_len) return error.MalformedPacket;
    if (!std.mem.eql(u8, buf[fixed_header_len..min_packet_len], &magic_cookie)) {
        return error.MalformedPacket;
    }

    const htype = buf[1];
    const hlen = buf[2];
    if (htype != 1 or hlen != 6) return error.UnsupportedProtocol;

    var parsed: ParsedMessage = .{
        .op = @fromBackingInt(@intCast(buf[0])),
        .xid = std.mem.readInt(u32, buf[4..8], .big),
        .yiaddr = types.Ipv4Addr.fromBytes(buf[16..20].*),
        .siaddr = types.Ipv4Addr.fromBytes(buf[20..24].*),
        .chaddr = types.MacAddr.init(buf[28..34].*),
    };

    var pos: usize = min_packet_len;
    while (pos < buf.len) {
        const code: OptionCode = @fromBackingInt(@intCast(buf[pos]));
        pos += 1;
        if (code == .pad) continue;
        if (code == .end) break;

        if (pos >= buf.len) return error.MalformedPacket;
        const opt_len: usize = buf[pos];
        pos += 1;
        if (pos + opt_len > buf.len) return error.MalformedPacket;

        const val = buf[pos .. pos + opt_len];
        pos += opt_len;

        switch (code) {
            .message_type => {
                if (opt_len != 1) return error.MalformedPacket;
                parsed.msg_type = @fromBackingInt(@intCast(val[0]));
            },
            .subnet_mask => {
                if (opt_len == 4) parsed.subnet_mask = types.Ipv4Addr.fromBytes(val[0..4].*);
            },
            .router => {
                if (opt_len >= 4) parsed.router = types.Ipv4Addr.fromBytes(val[0..4].*);
            },
            .dns_server => {
                if (opt_len >= 4) parsed.dns_server = types.Ipv4Addr.fromBytes(val[0..4].*);
            },
            .requested_ip => {
                if (opt_len == 4) parsed.requested_ip = types.Ipv4Addr.fromBytes(val[0..4].*);
            },
            .server_id => {
                if (opt_len == 4) parsed.server_id = types.Ipv4Addr.fromBytes(val[0..4].*);
            },
            .lease_time => {
                if (opt_len == 4) parsed.lease_time_s = std.mem.readInt(u32, val[0..4], .big);
            },
            .renewal_t1 => {
                if (opt_len == 4) parsed.t1_s = std.mem.readInt(u32, val[0..4], .big);
            },
            .rebinding_t2 => {
                if (opt_len == 4) parsed.t2_s = std.mem.readInt(u32, val[0..4], .big);
            },
            else => {},
        }
    }

    return parsed;
}

/// Encode a DHCPv4 client message (DISCOVER, REQUEST, or RELEASE).
pub fn encodeClientMessage(
    out: []u8,
    msg_type: MessageType,
    xid: u32,
    mac: types.MacAddr,
    ciaddr: types.Ipv4Addr,
    requested_ip: ?types.Ipv4Addr,
    server_id: ?types.Ipv4Addr,
    broadcast_flag: bool,
) types.Error!usize {
    const min_out: usize = 300;
    if (out.len < min_out) return error.BufferTooSmall;
    @memset(out[0..min_out], 0);

    out[0] = @backingInt(Op.bootrequest);
    out[1] = 1;
    out[2] = 6;
    out[3] = 0;
    std.mem.writeInt(u32, out[4..8], xid, .big);
    std.mem.writeInt(u16, out[10..12], if (broadcast_flag) 0x8000 else 0x0000, .big);
    @memcpy(out[12..16], &ciaddr.octets);
    @memcpy(out[28..34], &mac.bytes);
    @memcpy(out[fixed_header_len..min_packet_len], &magic_cookie);

    var pos: usize = min_packet_len;
    out[pos] = @backingInt(OptionCode.message_type);
    out[pos + 1] = 1;
    out[pos + 2] = @backingInt(msg_type);
    pos += 3;

    if (requested_ip) |rip| {
        if (pos + 6 >= out.len) return error.BufferTooSmall;
        out[pos] = @backingInt(OptionCode.requested_ip);
        out[pos + 1] = 4;
        @memcpy(out[pos + 2 .. pos + 6], &rip.octets);
        pos += 6;
    }

    if (server_id) |sid| {
        if (pos + 6 >= out.len) return error.BufferTooSmall;
        out[pos] = @backingInt(OptionCode.server_id);
        out[pos + 1] = 4;
        @memcpy(out[pos + 2 .. pos + 6], &sid.octets);
        pos += 6;
    }

    if (msg_type == .discover or msg_type == .request) {
        if (pos + 6 >= out.len) return error.BufferTooSmall;
        out[pos] = @backingInt(OptionCode.param_request_list);
        out[pos + 1] = 3;
        out[pos + 2] = @backingInt(OptionCode.subnet_mask);
        out[pos + 3] = @backingInt(OptionCode.router);
        out[pos + 4] = @backingInt(OptionCode.dns_server);
        pos += 5;
    }

    if (pos >= out.len) return error.BufferTooSmall;
    out[pos] = @backingInt(OptionCode.end);
    pos += 1;

    return @max(pos, min_out);
}

/// Encode a DHCPv4 server reply (OFFER, ACK, or NAK) for host tests.
pub fn encodeServerMessage(
    out: []u8,
    msg_type: MessageType,
    xid: u32,
    client_mac: types.MacAddr,
    yiaddr: types.Ipv4Addr,
    server_id: types.Ipv4Addr,
    subnet_mask: types.Ipv4Addr,
    router: types.Ipv4Addr,
    dns_server: types.Ipv4Addr,
    lease_time_s: u32,
) types.Error!usize {
    const min_out: usize = 300;
    if (out.len < min_out) return error.BufferTooSmall;
    @memset(out[0..min_out], 0);

    out[0] = @backingInt(Op.bootreply);
    out[1] = 1;
    out[2] = 6;
    std.mem.writeInt(u32, out[4..8], xid, .big);
    @memcpy(out[16..20], &yiaddr.octets);
    @memcpy(out[20..24], &server_id.octets);
    @memcpy(out[28..34], &client_mac.bytes);
    @memcpy(out[fixed_header_len..min_packet_len], &magic_cookie);

    var pos: usize = min_packet_len;
    out[pos] = @backingInt(OptionCode.message_type);
    out[pos + 1] = 1;
    out[pos + 2] = @backingInt(msg_type);
    pos += 3;

    out[pos] = @backingInt(OptionCode.server_id);
    out[pos + 1] = 4;
    @memcpy(out[pos + 2 .. pos + 6], &server_id.octets);
    pos += 6;

    if (msg_type != .nak) {
        out[pos] = @backingInt(OptionCode.subnet_mask);
        out[pos + 1] = 4;
        @memcpy(out[pos + 2 .. pos + 6], &subnet_mask.octets);
        pos += 6;

        out[pos] = @backingInt(OptionCode.router);
        out[pos + 1] = 4;
        @memcpy(out[pos + 2 .. pos + 6], &router.octets);
        pos += 6;

        out[pos] = @backingInt(OptionCode.dns_server);
        out[pos + 1] = 4;
        @memcpy(out[pos + 2 .. pos + 6], &dns_server.octets);
        pos += 6;

        out[pos] = @backingInt(OptionCode.lease_time);
        out[pos + 1] = 4;
        std.mem.writeInt(u32, out[pos + 2 ..][0..4], lease_time_s, .big);
        pos += 6;
    }

    out[pos] = @backingInt(OptionCode.end);
    pos += 1;
    return @max(pos, min_out);
}

/// Freestanding DHCPv4 client state machine.
pub const DhcpClient = struct {
    pub const initial_retry_ms: u64 = 1_000;
    pub const max_retry_ms: u64 = 16_000;
    pub const default_lease_s: u32 = 3_600;

    mac: types.MacAddr,
    state: State = .idle,
    xid: u32 = 0x5241_3801,
    offered_ip: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    offered_server: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    lease: ?Lease = null,
    last_tx_ms: u64 = 0,
    retry_interval_ms: u64 = initial_retry_ms,
    tx_pending: bool = false,
    lease_updated: bool = false,

    pub fn init(mac: types.MacAddr, initial_xid: u32) DhcpClient {
        return .{
            .mac = mac,
            .xid = if (initial_xid == 0) 0x5241_3801 else initial_xid,
        };
    }

    pub fn start(self: *DhcpClient, now_ms: u64) void {
        self.xid = self.xid +% 1;
        if (self.xid == 0) self.xid = 1;
        self.state = .selecting;
        self.offered_ip = types.Ipv4Addr.unspecified;
        self.offered_server = types.Ipv4Addr.unspecified;
        self.lease = null;
        self.retry_interval_ms = initial_retry_ms;
        self.last_tx_ms = now_ms;
        self.tx_pending = true;
    }

    pub fn release(self: *DhcpClient, out_payload: []u8) types.Error!?TxAction {
        const active_lease = self.lease orelse {
            self.state = .idle;
            return null;
        };
        const n = try encodeClientMessage(
            out_payload,
            .release,
            self.xid,
            self.mac,
            active_lease.ip,
            null,
            active_lease.server_id,
            false,
        );
        self.lease = null;
        self.state = .idle;
        self.tx_pending = false;
        return .{
            .dst_ip = active_lease.server_id,
            .use_zero_src_ip = false,
            .len = n,
        };
    }

    pub fn takeLeaseUpdate(self: *DhcpClient) ?Lease {
        if (!self.lease_updated) return null;
        self.lease_updated = false;
        return self.lease;
    }

    pub fn handleMessage(self: *DhcpClient, payload: []const u8, now_ms: u64) types.Error!void {
        if (self.state == .idle) return;
        const msg = try parseMessage(payload);
        if (msg.op != .bootreply) return;
        if (msg.xid != self.xid) return;
        if (!msg.chaddr.eql(self.mac)) return;
        const msg_type = msg.msg_type orelse return;

        switch (self.state) {
            .selecting => {
                if (msg_type == .offer and !msg.yiaddr.isUnspecified()) {
                    const sid = msg.server_id orelse msg.siaddr;
                    if (sid.isUnspecified()) return;
                    self.offered_ip = msg.yiaddr;
                    self.offered_server = sid;
                    self.state = .requesting;
                    self.retry_interval_ms = initial_retry_ms;
                    self.last_tx_ms = now_ms;
                    self.tx_pending = true;
                }
            },
            .requesting, .renewing, .rebinding => {
                if (msg_type == .ack and !msg.yiaddr.isUnspecified()) {
                    const lease_s = msg.lease_time_s orelse default_lease_s;
                    const t1_s = msg.t1_s orelse (lease_s / 2);
                    const t2_s: u32 = msg.t2_s orelse @intCast((@as(u64, lease_s) * 7) / 8);
                    const sid = msg.server_id orelse self.offered_server;
                    self.lease = .{
                        .ip = msg.yiaddr,
                        .subnet_mask = msg.subnet_mask orelse types.Ipv4Addr.init(255, 255, 255, 0),
                        .gateway = msg.router orelse types.Ipv4Addr.unspecified,
                        .dns_server = msg.dns_server orelse types.Ipv4Addr.unspecified,
                        .server_id = sid,
                        .lease_time_s = lease_s,
                        .t1_s = t1_s,
                        .t2_s = t2_s,
                        .acquired_at_ms = now_ms,
                    };
                    self.state = .bound;
                    self.tx_pending = false;
                    self.retry_interval_ms = initial_retry_ms;
                    self.lease_updated = true;
                } else if (msg_type == .nak) {
                    self.start(now_ms);
                }
            },
            .idle, .bound => {},
        }
    }

    pub fn poll(self: *DhcpClient, out_payload: []u8, now_ms: u64) types.Error!?TxAction {
        switch (self.state) {
            .idle => return null,
            .bound => {
                const l = self.lease orelse return null;
                const elapsed_s: u64 = if (now_ms >= l.acquired_at_ms) (now_ms - l.acquired_at_ms) / 1_000 else 0;
                if (elapsed_s >= l.lease_time_s) {
                    self.start(now_ms);
                } else if (elapsed_s >= l.t2_s) {
                    self.state = .rebinding;
                    self.retry_interval_ms = initial_retry_ms;
                    self.tx_pending = true;
                } else if (elapsed_s >= l.t1_s) {
                    self.state = .renewing;
                    self.retry_interval_ms = initial_retry_ms;
                    self.tx_pending = true;
                } else {
                    return null;
                }
            },
            .renewing => {
                if (self.lease) |l| {
                    const elapsed_s: u64 = if (now_ms >= l.acquired_at_ms) (now_ms - l.acquired_at_ms) / 1_000 else 0;
                    if (elapsed_s >= l.lease_time_s) {
                        self.start(now_ms);
                    } else if (elapsed_s >= l.t2_s) {
                        self.state = .rebinding;
                        self.tx_pending = true;
                    }
                }
            },
            .rebinding => {
                if (self.lease) |l| {
                    const elapsed_s: u64 = if (now_ms >= l.acquired_at_ms) (now_ms - l.acquired_at_ms) / 1_000 else 0;
                    if (elapsed_s >= l.lease_time_s) {
                        self.start(now_ms);
                    }
                }
            },
            .selecting, .requesting => {},
        }

        const timer_due = (now_ms >= self.last_tx_ms) and ((now_ms - self.last_tx_ms) >= self.retry_interval_ms);
        if (!self.tx_pending and !timer_due) return null;

        if (!self.tx_pending) {
            self.retry_interval_ms = @min(self.retry_interval_ms * 2, max_retry_ms);
        }
        self.tx_pending = false;
        self.last_tx_ms = now_ms;

        return switch (self.state) {
            .selecting => .{
                .dst_ip = types.Ipv4Addr.broadcast,
                .use_zero_src_ip = true,
                .len = try encodeClientMessage(
                    out_payload,
                    .discover,
                    self.xid,
                    self.mac,
                    types.Ipv4Addr.unspecified,
                    null,
                    null,
                    true,
                ),
            },
            .requesting => .{
                .dst_ip = types.Ipv4Addr.broadcast,
                .use_zero_src_ip = true,
                .len = try encodeClientMessage(
                    out_payload,
                    .request,
                    self.xid,
                    self.mac,
                    types.Ipv4Addr.unspecified,
                    self.offered_ip,
                    self.offered_server,
                    true,
                ),
            },
            .renewing => blk: {
                const l = self.lease orelse break :blk null;
                break :blk .{
                    .dst_ip = l.server_id,
                    .use_zero_src_ip = false,
                    .len = try encodeClientMessage(
                        out_payload,
                        .request,
                        self.xid,
                        self.mac,
                        l.ip,
                        null,
                        null,
                        false,
                    ),
                };
            },
            .rebinding => blk: {
                const l = self.lease orelse break :blk null;
                break :blk .{
                    .dst_ip = types.Ipv4Addr.broadcast,
                    .use_zero_src_ip = false,
                    .len = try encodeClientMessage(
                        out_payload,
                        .request,
                        self.xid,
                        self.mac,
                        l.ip,
                        null,
                        null,
                        true,
                    ),
                };
            },
            .idle, .bound => null,
        };
    }
};
