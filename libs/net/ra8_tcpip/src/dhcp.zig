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

    /// Optional CSPRNG / TRNG fill hook used to randomize RFC 2131 DHCP XIDs.
    pub const EntropyFn = *const fn (ctx: ?*anyopaque, out: []u8) bool;

    mac: types.MacAddr,
    state: State = .idle,
    xid: u32 = 0,
    xid_secret: [16]u8 = @splat(0),
    xid_secret_ready: bool = false,
    xid_counter: u32 = 0,
    entropy_fn: ?EntropyFn = null,
    entropy_ctx: ?*anyopaque = null,
    offered_ip: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    offered_server: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    lease: ?Lease = null,
    last_tx_ms: u64 = 0,
    retry_interval_ms: u64 = initial_retry_ms,
    tx_pending: bool = false,
    lease_updated: bool = false,

    fn sipHash64(key: *const [16]u8, data: []const u8) u64 {
        var h = std.crypto.auth.siphash.SipHash64(2, 4).init(key);
        h.update(data);
        return h.finalInt();
    }

    fn deriveXidKey(mac: types.MacAddr, seed: u32) [16]u8 {
        var base: [16]u8 = @splat(0);
        @memcpy(base[0..6], &mac.bytes);
        std.mem.writeInt(u32, base[6..10], seed, .little);
        std.mem.writeInt(u32, base[10..14], seed *% 2654435761 ^ 0x4448_4350, .little);
        const k0 = sipHash64(&base, "ra8_dhcp_xid_k0");
        const k1 = sipHash64(&base, "ra8_dhcp_xid_k1");
        var out: [16]u8 = undefined;
        std.mem.writeInt(u64, out[0..8], k0, .little);
        std.mem.writeInt(u64, out[8..16], k1, .little);
        return out;
    }

    pub fn init(mac: types.MacAddr, initial_xid: u32) DhcpClient {
        var c = DhcpClient{
            .mac = mac,
            .xid_secret = deriveXidKey(mac, initial_xid),
            .xid_secret_ready = true,
        };
        c.xid = c.generateXid(initial_xid);
        return c;
    }

    /// Install a CSPRNG / TRNG hook for RFC 2131 DHCP transaction IDs.
    pub fn setEntropyHook(self: *DhcpClient, cb: ?EntropyFn, ctx: ?*anyopaque) void {
        self.entropy_fn = cb;
        self.entropy_ctx = ctx;
        if (cb) |f| {
            var key: [16]u8 = @splat(0);
            if (f(ctx, &key)) {
                self.xid_secret = key;
                self.xid_secret_ready = true;
            }
        }
    }

    /// Install an explicit 128-bit SipHash-2-4 secret key for DHCP XID generation.
    pub fn setXidSecret(self: *DhcpClient, secret: [16]u8) void {
        self.xid_secret = secret;
        self.xid_secret_ready = true;
    }

    fn generateXid(self: *DhcpClient, now_ms: u64) u32 {
        if (!self.xid_secret_ready) {
            self.xid_secret = deriveXidKey(self.mac, self.xid);
            self.xid_secret_ready = true;
        }
        const prev = self.xid;
        var attempt: usize = 0;
        while (attempt < 8) : (attempt += 1) {
            self.xid_counter +%= 1;
            var candidate: u32 = 0;
            if (self.entropy_fn) |f| {
                var raw: [4]u8 = @splat(0);
                if (f(self.entropy_ctx, &raw)) {
                    candidate = std.mem.readInt(u32, &raw, .little);
                }
            }
            if (candidate == 0 or candidate == prev) {
                var msg: [22]u8 = undefined;
                @memcpy(msg[0..6], &self.mac.bytes);
                std.mem.writeInt(u32, msg[6..10], prev, .little);
                std.mem.writeInt(u32, msg[10..14], self.xid_counter, .little);
                std.mem.writeInt(u64, msg[14..22], now_ms, .little);
                const digest = sipHash64(&self.xid_secret, &msg);
                candidate = @truncate(digest ^ (digest >> 32));
            }
            if (candidate != 0 and candidate != prev) return candidate;
        }
        const fallback = prev ^ 0x9E37_79B9;
        return if (fallback == 0) 1 else fallback;
    }

    pub fn start(self: *DhcpClient, now_ms: u64) void {
        self.xid = self.generateXid(now_ms);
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

test {
    std.testing.refAllDecls(dhcp_dns_tests);
}

const dhcp_dns_tests = struct {
    const net = @import("stack_root.zig");

    const testing = std.testing;

    test "DHCP client completes DORA, renews at T1, rebinds at T2, handles NAK and RELEASE" {
        const mac = net.types.MacAddr.init(.{ 0x02, 0xde, 0xad, 0xbe, 0xef, 0x01 });
        const server_ip = net.types.Ipv4Addr.init(192, 168, 50, 1);
        const offered_ip = net.types.Ipv4Addr.init(192, 168, 50, 100);
        const mask = net.types.Ipv4Addr.init(255, 255, 255, 0);
        const dns_ip = net.types.Ipv4Addr.init(192, 168, 50, 53);

        var client = net.dhcp.DhcpClient.init(mac, 0x1122_3344);
        client.start(1_000);
        try testing.expectEqual(net.dhcp.State.selecting, client.state);

        var tx_buf: [512]u8 = undefined;
        const disc = (try client.poll(&tx_buf, 1_000)).?;
        try testing.expect(disc.use_zero_src_ip);
        try testing.expect(disc.dst_ip.isBroadcast());
        const parsed_disc = try net.dhcp.parseMessage(tx_buf[0..disc.len]);
        try testing.expectEqual(net.dhcp.MessageType.discover, parsed_disc.msg_type.?);

        // Server replies OFFER.
        var srv_buf: [512]u8 = undefined;
        const offer_len = try net.dhcp.encodeServerMessage(
            &srv_buf,
            .offer,
            parsed_disc.xid,
            mac,
            offered_ip,
            server_ip,
            mask,
            server_ip,
            dns_ip,
            60,
        );
        try client.handleMessage(srv_buf[0..offer_len], 1_100);
        try testing.expectEqual(net.dhcp.State.requesting, client.state);

        // Client emits REQUEST.
        const req = (try client.poll(&tx_buf, 1_100)).?;
        const parsed_req = try net.dhcp.parseMessage(tx_buf[0..req.len]);
        try testing.expectEqual(net.dhcp.MessageType.request, parsed_req.msg_type.?);
        try testing.expect(parsed_req.requested_ip.?.eql(offered_ip));
        try testing.expect(parsed_req.server_id.?.eql(server_ip));

        // Server replies ACK (60s lease => T1=30s, T2=52s).
        const ack_len = try net.dhcp.encodeServerMessage(
            &srv_buf,
            .ack,
            parsed_req.xid,
            mac,
            offered_ip,
            server_ip,
            mask,
            server_ip,
            dns_ip,
            60,
        );
        try client.handleMessage(srv_buf[0..ack_len], 1_200);
        try testing.expectEqual(net.dhcp.State.bound, client.state);
        const lease = client.takeLeaseUpdate().?;
        try testing.expect(lease.ip.eql(offered_ip));
        try testing.expect(lease.dns_server.eql(dns_ip));

        // Advance to T1 (30s -> 31_200ms) -> renewing unicast REQUEST.
        const renew = (try client.poll(&tx_buf, 31_200)).?;
        try testing.expectEqual(net.dhcp.State.renewing, client.state);
        try testing.expect(!renew.use_zero_src_ip);
        try testing.expect(renew.dst_ip.eql(server_ip));

        // Advance to T2 (52s -> 53_500ms) -> rebinding broadcast REQUEST.
        const rebind = (try client.poll(&tx_buf, 53_500)).?;
        try testing.expectEqual(net.dhcp.State.rebinding, client.state);
        try testing.expect(rebind.dst_ip.isBroadcast());

        // NAK restarts discovery with a fresh XID.
        const old_xid = client.xid;
        const nak_len = try net.dhcp.encodeServerMessage(
            &srv_buf,
            .nak,
            client.xid,
            mac,
            net.types.Ipv4Addr.unspecified,
            server_ip,
            mask,
            server_ip,
            dns_ip,
            0,
        );
        try client.handleMessage(srv_buf[0..nak_len], 54_000);
        try testing.expectEqual(net.dhcp.State.selecting, client.state);
        try testing.expect(client.xid != old_xid);

        // Re-bind and test RELEASE.
        const offer2_len = try net.dhcp.encodeServerMessage(
            &srv_buf,
            .offer,
            client.xid,
            mac,
            offered_ip,
            server_ip,
            mask,
            server_ip,
            dns_ip,
            60,
        );
        try client.handleMessage(srv_buf[0..offer2_len], 54_100);
        const ack2_len = try net.dhcp.encodeServerMessage(
            &srv_buf,
            .ack,
            client.xid,
            mac,
            offered_ip,
            server_ip,
            mask,
            server_ip,
            dns_ip,
            60,
        );
        try client.handleMessage(srv_buf[0..ack2_len], 54_200);
        const rel = (try client.release(&tx_buf)).?;
        const parsed_rel = try net.dhcp.parseMessage(tx_buf[0..rel.len]);
        try testing.expectEqual(net.dhcp.MessageType.release, parsed_rel.msg_type.?);
        try testing.expectEqual(net.dhcp.State.idle, client.state);
    }

    test "DNS encodeName, decodeName compression pointer and loop defense" {
        var wire: [256]u8 = undefined;
        const n = try net.dns.encodeName(&wire, "api.ra8.example.com");
        try testing.expectEqual(@as(u8, 3), wire[0]);
        try testing.expectEqual(@as(u8, 0), wire[n - 1]);

        var decoded: [256]u8 = undefined;
        const dec = try net.dns.decodeName(wire[0..n], 0, &decoded);
        try testing.expectEqualStrings("api.ra8.example.com", decoded[0..dec.name_len]);
        try testing.expectEqual(n, dec.next_offset);

        // Malformed empty label rejected.
        try testing.expectError(error.MalformedPacket, net.dns.encodeName(&wire, "bad..name"));

        // Crafted self-referential compression pointer loop must return CompressionLoop.
        const loop_pkt = [_]u8{ 0xc0, 0x00 };
        try testing.expectError(error.CompressionLoop, net.dns.decodeName(&loop_pkt, 0, &decoded));

        // Mutual 2-byte ping-pong compression loop.
        const mutual_loop = [_]u8{ 0xc0, 0x02, 0xc0, 0x00 };
        try testing.expectError(error.CompressionLoop, net.dns.decodeName(&mutual_loop, 0, &decoded));
    }

    test "DnsResolver resolves A records, caches with TTL, and times out cleanly" {
        var resolver = net.dns.DnsResolver.init(0x7001);
        const qh = try resolver.startQuery("ra8.example.org", 1_000);
        try testing.expectEqual(net.dns.QueryStatus.pending, try resolver.queryStatus(qh));

        var qbuf: [256]u8 = undefined;
        const qtx = (try resolver.poll(&qbuf, 1_000)).?;
        try testing.expect(qtx.len > net.dns.header_len);

        var rbuf: [256]u8 = undefined;
        const expected_ip = net.types.Ipv4Addr.init(93, 184, 216, 34);
        const rlen = try net.dns.buildResponseA(&rbuf, qh.id, "ra8.example.org", expected_ip, 30);
        try testing.expect(try resolver.handleResponse(rbuf[0..rlen], 1_050));

        switch (try resolver.queryStatus(qh)) {
            .resolved => |ip| try testing.expect(ip.eql(expected_ip)),
            else => return error.TestUnexpectedResult,
        }
        try resolver.releaseQuery(qh);

        // Second query hits cache immediately (case-insensitive).
        const qh_cached = try resolver.startQuery("RA8.EXAMPLE.ORG", 10_000);
        switch (try resolver.queryStatus(qh_cached)) {
            .resolved => |ip| try testing.expect(ip.eql(expected_ip)),
            else => return error.TestUnexpectedResult,
        }
        try resolver.releaseQuery(qh_cached);

        // After TTL expiry (31_050ms), cache misses and unresponded query times out after 3 retries.
        const qh_timeout = try resolver.startQuery("timeout.example.org", 40_000);
        var t: u64 = 40_000;
        var tx_count: usize = 0;
        while (t <= 50_000) : (t += 1_000) {
            if (try resolver.poll(&qbuf, t) != null) tx_count += 1;
        }
        try testing.expectEqual(@as(usize, net.dns.DnsResolver.max_retries), tx_count);
        switch (try resolver.queryStatus(qh_timeout)) {
            .failed => |err| try testing.expectEqual(error.Timeout, err),
            else => return error.TestUnexpectedResult,
        }
        try resolver.releaseQuery(qh_timeout);
    }

    test "DNS parses CNAME followed by A record and reports NXDOMAIN as NoAnswer" {
        // Build a response with QDCOUNT=1, ANCOUNT=2 (CNAME -> A).
        var pkt: [256]u8 = @splat(0);
        std.mem.writeInt(u16, pkt[0..2], 0x55aa, .big);
        std.mem.writeInt(u16, pkt[2..4], 0x8180, .big); // QR=1, RCODE=0
        std.mem.writeInt(u16, pkt[4..6], 1, .big);
        std.mem.writeInt(u16, pkt[6..8], 2, .big);
        var pos: usize = net.dns.header_len;
        pos += try net.dns.encodeName(pkt[pos..], "www.ra8.test");
        std.mem.writeInt(u16, pkt[pos..][0..2], 1, .big);
        std.mem.writeInt(u16, pkt[pos + 2 ..][0..2], 1, .big);
        pos += 4;

        // Answer 1: CNAME -> target.ra8.test
        std.mem.writeInt(u16, pkt[pos..][0..2], 0xc00c, .big);
        std.mem.writeInt(u16, pkt[pos + 2 ..][0..2], @backingInt(net.dns.QType.cname), .big);
        std.mem.writeInt(u16, pkt[pos + 4 ..][0..2], 1, .big);
        std.mem.writeInt(u32, pkt[pos + 6 ..][0..4], 60, .big);
        var cname_wire: [64]u8 = undefined;
        const cname_len = try net.dns.encodeName(&cname_wire, "target.ra8.test");
        std.mem.writeInt(u16, pkt[pos + 10 ..][0..2], @intCast(cname_len), .big);
        pos += 12;
        @memcpy(pkt[pos .. pos + cname_len], cname_wire[0..cname_len]);
        pos += cname_len;

        // Answer 2: A -> 203.0.113.7
        std.mem.writeInt(u16, pkt[pos..][0..2], 0xc00c, .big);
        std.mem.writeInt(u16, pkt[pos + 2 ..][0..2], @backingInt(net.dns.QType.a), .big);
        std.mem.writeInt(u16, pkt[pos + 4 ..][0..2], 1, .big);
        std.mem.writeInt(u32, pkt[pos + 6 ..][0..4], 45, .big);
        std.mem.writeInt(u16, pkt[pos + 10 ..][0..2], 4, .big);
        pos += 12;
        @memcpy(pkt[pos .. pos + 4], &[_]u8{ 203, 0, 113, 7 });
        pos += 4;

        var addrs: [2]net.types.Ipv4Addr = undefined;
        const parsed = try net.dns.parseResponse(pkt[0..pos], 0x55aa, &addrs);
        try testing.expectEqual(@as(usize, 1), parsed.addr_count);
        try testing.expectEqual(@as(u32, 45), parsed.min_ttl_s);
        try testing.expect(addrs[0].eql(net.types.Ipv4Addr.init(203, 0, 113, 7)));

        // NXDOMAIN (RCODE=3) resolves to failed(NoAnswer) in DnsResolver.
        var resolver = net.dns.DnsResolver.init(0x9001);
        const qh = try resolver.startQuery("missing.ra8.test", 0);
        var nx: [128]u8 = @splat(0);
        const nx_len = try net.dns.buildResponseA(&nx, qh.id, "missing.ra8.test", net.types.Ipv4Addr.init(1, 2, 3, 4), 10);
        nx[3] = (nx[3] & 0xf0) | 3; // RCODE=3 (NXDOMAIN)
        try testing.expect(try resolver.handleResponse(nx[0..nx_len], 10));
        switch (try resolver.queryStatus(qh)) {
            .failed => |err| try testing.expectEqual(error.NoAnswer, err),
            else => return error.TestUnexpectedResult,
        }
        try resolver.releaseQuery(qh);
    }

    test "adversarial DHCP infinite lease T2 calculation does not overflow u32" {
        const mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x5e, 0x10, 0x00, 0x01 });
        const server_ip = net.types.Ipv4Addr.init(192, 0, 2, 1);
        const offered_ip = net.types.Ipv4Addr.init(192, 0, 2, 50);
        const mask = net.types.Ipv4Addr.init(255, 255, 255, 0);
        const dns_ip = net.types.Ipv4Addr.init(198, 51, 100, 53);

        var client = net.dhcp.DhcpClient.init(mac, 0x5566_7788);
        client.start(0);
        var pkt: [512]u8 = undefined;
        const disc = (try client.poll(&pkt, 0)).?;
        const xid = (try net.dhcp.parseMessage(pkt[0..disc.len])).xid;

        const offer_len = try net.dhcp.encodeServerMessage(&pkt, .offer, xid, mac, offered_ip, server_ip, mask, server_ip, dns_ip, 0xFFFF_FFFF);
        try client.handleMessage(pkt[0..offer_len], 100);
        _ = try client.poll(&pkt, 100);

        const ack_len = try net.dhcp.encodeServerMessage(&pkt, .ack, xid, mac, offered_ip, server_ip, mask, server_ip, dns_ip, 0xFFFF_FFFF);
        try client.handleMessage(pkt[0..ack_len], 200);
        try testing.expectEqual(net.dhcp.State.bound, client.state);
        try testing.expectEqual(@as(u32, 0xFFFF_FFFF), client.lease.?.lease_time_s);
        try testing.expectEqual(@as(u32, @intCast((@as(u64, 0xFFFF_FFFF) * 7) / 8)), client.lease.?.t2_s);
    }

    test "adversarial DNS and mDNS reject RDATA name over-read and oversized qdcount" {
        // DNS response with CNAME whose rdlength=1 is shorter than the encoded name (3 bytes) -> MalformedPacket.
        const bad_cname = [_]u8{
            0x12, 0x34, 0x81, 0x80, // id, flags=response
            0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, // ancount=1
            0x01, 'a', 0x00, // name "a"
            0x00, 0x05, // type CNAME
            0x00, 0x01, // class IN
            0x00, 0x00, 0x00, 0x3c, // ttl=60
            0x00, 0x01, // rdlength=1 (truncated!)
            0x01, 'b', 0x00, // actual name extends past rdlength!
        };
        var addrs4: [2]net.types.Ipv4Addr = undefined;
        try testing.expectError(error.MalformedPacket, net.dns.parseResponse(&bad_cname, 0x1234, &addrs4));
        var addrs6: [2]net.ipv6.Ipv6Addr = undefined;
        try testing.expectError(error.MalformedPacket, net.dns.parseResponseV6(&bad_cname, 0x1234, &addrs6));

        // mDNS response with qdcount=17 (> 16) -> MalformedPacket (no parser desync).
        var browser = net.mdns_dnssd.MdnsBrowser{};
        const bad_qd = [_]u8{
            0x00, 0x00, 0x84, 0x00,
            0x00, 0x11, 0x00, 0x00,
            0x00, 0x00, 0x00, 0x00,
        };
        try testing.expectError(error.MalformedPacket, browser.ingestResponse(&bad_qd, 100));

        // mDNS PTR with rdlen=1 while name takes 3 bytes -> MalformedPacket.
        const bad_ptr = [_]u8{
            0x00, 0x00, 0x84, 0x00,
            0x00, 0x00, 0x00, 0x01,
            0x00, 0x00, 0x00, 0x00,
            0x01, 's', 0x00, // name
            0x00, 0x0c, // PTR
            0x00, 0x01, // IN
            0x00, 0x00,
            0x00, 0x3c,
            0x00, 0x01, // rdlen=1 (truncated!)
            0x01, 't',
            0x00,
        };
        try testing.expectError(error.MalformedPacket, browser.ingestResponse(&bad_ptr, 100));
    }

    test "DHCP XID uses CSPRNG / SipHash hook instead of static 0x5241_3801 + 1" {
        const MockEntropy = struct {
            state: u64 = 0x517C_C1B7_2722_0A95,
            calls: u32 = 0,
            fn fill(ctx_opt: ?*anyopaque, out: []u8) bool {
                const self: *@This() = @ptrCast(@alignCast(ctx_opt.?));
                self.calls += 1;
                for (out) |*b| {
                    self.state = self.state *% 6364136223846793005 +% 1;
                    b.* = @truncate(self.state >> 32);
                }
                return true;
            }
        };

        const mac = net.types.MacAddr.init(.{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 });
        var client = net.dhcp.DhcpClient.init(mac, 0);
        try testing.expect(client.xid != 0x5241_3801 and client.xid != 0);
        const x0 = client.xid;
        client.start(100);
        const x1 = client.xid;
        client.start(200);
        const x2 = client.xid;
        try testing.expect(x1 != x0 and x2 != x1);
        try testing.expect(x1 != x0 +% 1);
        try testing.expect(x2 != x1 +% 1);

        var ent = MockEntropy{};
        client.setEntropyHook(MockEntropy.fill, &ent);
        client.start(300);
        try testing.expect(ent.calls >= 2);
        try testing.expect(client.xid != x2 and client.xid != 0);
    }
};
