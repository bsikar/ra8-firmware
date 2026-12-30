//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 4443 ICMPv6, RFC 4861 Neighbor Discovery Protocol (NDP), RFC 4862
//! Stateless Address Autoconfiguration (SLAAC) with DAD, and RFC 8106 RDNSS.
//! Zero heap allocation; bounded static Neighbor Cache.

const std = @import("std");
const types = @import("types.zig");
const checksum = @import("checksum.zig");
const ipv6 = @import("ipv6.zig");

pub const type_dest_unreachable: u8 = 1;
pub const type_packet_too_big: u8 = 2;
pub const type_time_exceeded: u8 = 3;
pub const ndp_hop_limit: u8 = 255;
pub const type_echo_request: u8 = 128;
pub const type_echo_reply: u8 = 129;
pub const type_router_solicitation: u8 = 133;
pub const type_router_advertisement: u8 = 134;
pub const type_neighbor_solicitation: u8 = 135;
pub const type_neighbor_advertisement: u8 = 136;

pub const opt_src_lla: u8 = 1;
pub const opt_tgt_lla: u8 = 2;
pub const opt_prefix_info: u8 = 3;
pub const opt_mtu: u8 = 5;
pub const opt_rdnss: u8 = 25;

pub const na_flag_router: u8 = 0x80;
pub const na_flag_solicited: u8 = 0x40;
pub const na_flag_override: u8 = 0x20;

pub const prefix_flag_on_link: u8 = 0x80;
pub const prefix_flag_autonomous: u8 = 0x40;

pub const Icmpv6Header = struct {
    icmp_type: u8,
    code: u8,
    body: []const u8,
};

pub const EchoMessage = struct {
    icmp_type: u8,
    id: u16,
    seq: u16,
    payload: []const u8,
};

pub const PrefixInfo = struct {
    prefix_len: u8 = 0,
    on_link: bool = false,
    autonomous: bool = false,
    valid_lifetime_s: u32 = 0,
    preferred_lifetime_s: u32 = 0,
    prefix: ipv6.Ipv6Addr = ipv6.Ipv6Addr.unspecified,
};

pub const RouterAdvertisement = struct {
    cur_hop_limit: u8 = 64,
    managed_flag: bool = false,
    other_flag: bool = false,
    router_lifetime_s: u16 = 0,
    reachable_time_ms: u32 = 0,
    retrans_timer_ms: u32 = 0,
    src_mac: ?types.MacAddr = null,
    mtu: ?u32 = null,
    prefix: ?PrefixInfo = null,
    rdnss: ?ipv6.Ipv6Addr = null,
};

pub const NeighborSolicitation = struct {
    target: ipv6.Ipv6Addr,
    src_mac: ?types.MacAddr = null,
};

pub const NeighborAdvertisement = struct {
    flags: u8,
    target: ipv6.Ipv6Addr,
    tgt_mac: ?types.MacAddr = null,
};

/// Verify ICMPv6 checksum and return type, code, and body after 4-byte header.
pub fn parseIcmpv6(src: ipv6.Ipv6Addr, dst: ipv6.Ipv6Addr, buf: []const u8) types.Error!Icmpv6Header {
    if (buf.len < 4) return error.MalformedPacket;
    if (checksum.pseudoHeaderChecksumV6(src.bytes, dst.bytes, ipv6.next_icmpv6, buf) != 0) {
        return error.BadChecksum;
    }
    return .{
        .icmp_type = buf[0],
        .code = buf[1],
        .body = buf[4..],
    };
}

fn finalizeIcmpv6Checksum(src: ipv6.Ipv6Addr, dst: ipv6.Ipv6Addr, msg: []u8) void {
    msg[2] = 0;
    msg[3] = 0;
    const csum = checksum.pseudoHeaderChecksumV6(src.bytes, dst.bytes, ipv6.next_icmpv6, msg);
    std.mem.writeInt(u16, msg[2..4], csum, .big);
}

pub fn encodeEcho(
    out: []u8,
    src: ipv6.Ipv6Addr,
    dst: ipv6.Ipv6Addr,
    icmp_type: u8,
    id: u16,
    seq: u16,
    payload: []const u8,
) types.Error!usize {
    const total = 8 + payload.len;
    if (out.len < total) return error.BufferTooSmall;
    out[0] = icmp_type;
    out[1] = 0;
    std.mem.writeInt(u16, out[4..6], id, .big);
    std.mem.writeInt(u16, out[6..8], seq, .big);
    @memcpy(out[8..total], payload);
    finalizeIcmpv6Checksum(src, dst, out[0..total]);
    return total;
}

pub fn parseEcho(hdr: Icmpv6Header) types.Error!EchoMessage {
    if (hdr.icmp_type != type_echo_request and hdr.icmp_type != type_echo_reply) {
        return error.UnsupportedProtocol;
    }
    if (hdr.body.len < 4) return error.MalformedPacket;
    return .{
        .icmp_type = hdr.icmp_type,
        .id = std.mem.readInt(u16, hdr.body[0..2], .big),
        .seq = std.mem.readInt(u16, hdr.body[2..4], .big),
        .payload = hdr.body[4..],
    };
}

pub fn encodePacketTooBig(
    out: []u8,
    src: ipv6.Ipv6Addr,
    dst: ipv6.Ipv6Addr,
    mtu: u32,
    invoking_prefix: []const u8,
) types.Error!usize {
    const copy_len = @min(invoking_prefix.len, 128);
    const total = 8 + copy_len;
    if (out.len < total) return error.BufferTooSmall;
    out[0] = type_packet_too_big;
    out[1] = 0;
    std.mem.writeInt(u32, out[4..8], mtu, .big);
    @memcpy(out[8..total], invoking_prefix[0..copy_len]);
    finalizeIcmpv6Checksum(src, dst, out[0..total]);
    return total;
}

pub fn encodeRouterSolicitation(
    out: []u8,
    src: ipv6.Ipv6Addr,
    src_mac: ?types.MacAddr,
) types.Error!usize {
    const has_lla = src_mac != null and !src.isUnspecified();
    const total: usize = if (has_lla) 16 else 8;
    if (out.len < total) return error.BufferTooSmall;
    @memset(out[0..total], 0);
    out[0] = type_router_solicitation;
    if (has_lla) {
        out[8] = opt_src_lla;
        out[9] = 1; // 8 bytes
        @memcpy(out[10..16], &src_mac.?.bytes);
    }
    finalizeIcmpv6Checksum(src, ipv6.Ipv6Addr.all_routers_link_local, out[0..total]);
    return total;
}

pub fn encodeNeighborSolicitation(
    out: []u8,
    src: ipv6.Ipv6Addr,
    dst: ipv6.Ipv6Addr,
    target: ipv6.Ipv6Addr,
    src_mac: ?types.MacAddr,
) types.Error!usize {
    const has_lla = src_mac != null and !src.isUnspecified();
    const total: usize = if (has_lla) 32 else 24;
    if (out.len < total) return error.BufferTooSmall;
    @memset(out[0..total], 0);
    out[0] = type_neighbor_solicitation;
    @memcpy(out[8..24], &target.bytes);
    if (has_lla) {
        out[24] = opt_src_lla;
        out[25] = 1;
        @memcpy(out[26..32], &src_mac.?.bytes);
    }
    finalizeIcmpv6Checksum(src, dst, out[0..total]);
    return total;
}

pub fn encodeNeighborAdvertisement(
    out: []u8,
    src: ipv6.Ipv6Addr,
    dst: ipv6.Ipv6Addr,
    target: ipv6.Ipv6Addr,
    flags: u8,
    tgt_mac: ?types.MacAddr,
) types.Error!usize {
    const total: usize = if (tgt_mac != null) 32 else 24;
    if (out.len < total) return error.BufferTooSmall;
    @memset(out[0..total], 0);
    out[0] = type_neighbor_advertisement;
    out[4] = flags;
    @memcpy(out[8..24], &target.bytes);
    if (tgt_mac) |m| {
        out[24] = opt_tgt_lla;
        out[25] = 1;
        @memcpy(out[26..32], &m.bytes);
    }
    finalizeIcmpv6Checksum(src, dst, out[0..total]);
    return total;
}

/// Parse an NDP Router Advertisement (type 134) including Prefix Info, MTU,
/// Source LLA, and RFC 8106 RDNSS options. Rejects zero-length options.
pub fn parseRouterAdvertisement(hdr: Icmpv6Header) types.Error!RouterAdvertisement {
    if (hdr.icmp_type != type_router_advertisement or hdr.body.len < 12) {
        return error.MalformedPacket;
    }
    var ra: RouterAdvertisement = .{
        .cur_hop_limit = hdr.body[0],
        .managed_flag = (hdr.body[1] & 0x80) != 0,
        .other_flag = (hdr.body[1] & 0x40) != 0,
        .router_lifetime_s = std.mem.readInt(u16, hdr.body[2..4], .big),
        .reachable_time_ms = std.mem.readInt(u32, hdr.body[4..8], .big),
        .retrans_timer_ms = std.mem.readInt(u32, hdr.body[8..12], .big),
    };

    var pos: usize = 12;
    while (pos < hdr.body.len) {
        if (pos + 2 > hdr.body.len) return error.MalformedPacket;
        const opt_type = hdr.body[pos];
        const opt_units: usize = hdr.body[pos + 1];
        if (opt_units == 0) return error.MalformedPacket; // Prevent infinite loop!
        const opt_len = opt_units * 8;
        if (pos + opt_len > hdr.body.len) return error.MalformedPacket;

        switch (opt_type) {
            opt_src_lla => {
                if (opt_len >= 8) ra.src_mac = types.MacAddr.init(hdr.body[pos + 2 ..][0..6].*);
            },
            opt_mtu => {
                if (opt_len >= 8) ra.mtu = std.mem.readInt(u32, hdr.body[pos + 4 ..][0..4], .big);
            },
            opt_prefix_info => {
                if (opt_len >= 32) {
                    const flags = hdr.body[pos + 3];
                    ra.prefix = .{
                        .prefix_len = hdr.body[pos + 2],
                        .on_link = (flags & prefix_flag_on_link) != 0,
                        .autonomous = (flags & prefix_flag_autonomous) != 0,
                        .valid_lifetime_s = std.mem.readInt(u32, hdr.body[pos + 4 ..][0..4], .big),
                        .preferred_lifetime_s = std.mem.readInt(u32, hdr.body[pos + 8 ..][0..4], .big),
                        .prefix = ipv6.Ipv6Addr.fromBytes(hdr.body[pos + 16 ..][0..16].*),
                    };
                }
            },
            opt_rdnss => {
                if (opt_len >= 24) {
                    const lifetime = std.mem.readInt(u32, hdr.body[pos + 4 ..][0..4], .big);
                    if (lifetime > 0) {
                        ra.rdnss = ipv6.Ipv6Addr.fromBytes(hdr.body[pos + 8 ..][0..16].*);
                    }
                }
            },
            else => {},
        }
        pos += opt_len;
    }
    return ra;
}

pub fn parseNeighborSolicitation(hdr: Icmpv6Header) types.Error!NeighborSolicitation {
    if (hdr.icmp_type != type_neighbor_solicitation or hdr.body.len < 20) {
        return error.MalformedPacket;
    }
    var ns: NeighborSolicitation = .{
        .target = ipv6.Ipv6Addr.fromBytes(hdr.body[4..20].*),
    };
    var pos: usize = 20;
    while (pos < hdr.body.len) {
        if (pos + 2 > hdr.body.len) return error.MalformedPacket;
        const opt_type = hdr.body[pos];
        const opt_units: usize = hdr.body[pos + 1];
        if (opt_units == 0) return error.MalformedPacket;
        const opt_len = opt_units * 8;
        if (pos + opt_len > hdr.body.len) return error.MalformedPacket;
        if (opt_type == opt_src_lla and opt_len >= 8) {
            ns.src_mac = types.MacAddr.init(hdr.body[pos + 2 ..][0..6].*);
        }
        pos += opt_len;
    }
    return ns;
}

pub fn parseNeighborAdvertisement(hdr: Icmpv6Header) types.Error!NeighborAdvertisement {
    if (hdr.icmp_type != type_neighbor_advertisement or hdr.body.len < 20) {
        return error.MalformedPacket;
    }
    var na: NeighborAdvertisement = .{
        .flags = hdr.body[0],
        .target = ipv6.Ipv6Addr.fromBytes(hdr.body[4..20].*),
    };
    var pos: usize = 20;
    while (pos < hdr.body.len) {
        if (pos + 2 > hdr.body.len) return error.MalformedPacket;
        const opt_type = hdr.body[pos];
        const opt_units: usize = hdr.body[pos + 1];
        if (opt_units == 0) return error.MalformedPacket;
        const opt_len = opt_units * 8;
        if (pos + opt_len > hdr.body.len) return error.MalformedPacket;
        if (opt_type == opt_tgt_lla and opt_len >= 8) {
            na.tgt_mac = types.MacAddr.init(hdr.body[pos + 2 ..][0..6].*);
        }
        pos += opt_len;
    }
    return na;
}

/// RFC 4861 Neighbor Cache Entry state.
pub const NeighborState = enum(u8) {
    empty = 0,
    incomplete = 1,
    reachable = 2,
    stale = 3,
    delay = 4,
    probe = 5,
};

/// Bounded static RFC 4861 Neighbor Cache (zero heap alloc).
pub const NeighborCache = struct {
    pub const capacity: usize = 16;
    pub const default_reachable_ms: u64 = 30_000;

    pub const Entry = struct {
        state: NeighborState = .empty,
        ip: ipv6.Ipv6Addr = ipv6.Ipv6Addr.unspecified,
        mac: types.MacAddr = types.MacAddr.zero,
        is_router: bool = false,
        updated_ms: u64 = 0,
        expires_ms: u64 = 0,
    };

    entries: [capacity]Entry = @splat(.{}),
    reachable_ms: u64 = default_reachable_ms,

    pub fn lookup(self: *const NeighborCache, ip: ipv6.Ipv6Addr, now_ms: u64) ?types.MacAddr {
        for (&self.entries) |*e| {
            if (e.state == .empty or e.state == .incomplete) continue;
            if (!e.ip.eql(ip)) continue;
            if (e.state == .reachable and now_ms > e.expires_ms) {
                // Still usable in STALE state while NUD refreshes.
                return e.mac;
            }
            return e.mac;
        }
        return null;
    }

    pub fn insertOrUpdate(
        self: *NeighborCache,
        ip: ipv6.Ipv6Addr,
        mac: types.MacAddr,
        is_router: bool,
        now_ms: u64,
    ) void {
        if (ip.isUnspecified() or ip.isMulticast() or mac.isZero() or (mac.bytes[0] & 1) != 0) return;
        for (&self.entries) |*e| {
            if (e.state != .empty and e.ip.eql(ip)) {
                e.mac = mac;
                e.state = .reachable;
                e.is_router = is_router or e.is_router;
                e.updated_ms = now_ms;
                e.expires_ms = now_ms +| self.reachable_ms;
                return;
            }
        }
        var target_idx: usize = 0;
        var oldest_ms: u64 = std.math.maxInt(u64);
        for (&self.entries, 0..) |*e, i| {
            if (e.state == .empty) {
                target_idx = i;
                break;
            }
            if (e.updated_ms < oldest_ms) {
                oldest_ms = e.updated_ms;
                target_idx = i;
            }
        }
        self.entries[target_idx] = .{
            .state = .reachable,
            .ip = ip,
            .mac = mac,
            .is_router = is_router,
            .updated_ms = now_ms,
            .expires_ms = now_ms +| self.reachable_ms,
        };
    }

    pub fn tick(self: *NeighborCache, now_ms: u64) void {
        for (&self.entries) |*e| {
            if (e.state == .reachable and now_ms > e.expires_ms) {
                e.state = .stale;
            }
        }
    }
};

/// RFC 4862 Stateless Address Autoconfiguration (SLAAC) + DAD state machine.
pub const SlaacState = struct {
    pub const Phase = enum(u8) {
        init = 0,
        dad_link_local = 1,
        router_solicit = 2,
        configured = 3,
        dad_failed = 4,
    };

    pub const dad_wait_ms: u64 = 1_000;
    pub const rs_interval_ms: u64 = 4_000;
    pub const max_rs_attempts: u8 = 3;

    pub const TxAction = struct {
        dst_ip: ipv6.Ipv6Addr,
        src_ip: ipv6.Ipv6Addr,
        len: usize,
    };

    mac: types.MacAddr = types.MacAddr.zero,
    phase: Phase = .init,
    link_local: ipv6.Ipv6Addr = ipv6.Ipv6Addr.unspecified,
    global_addr: ?ipv6.Ipv6Addr = null,
    global_prefix_len: u8 = 64,
    default_router: ?ipv6.Ipv6Addr = null,
    rdnss_server: ?ipv6.Ipv6Addr = null,
    path_mtu: u16 = types.ethernet_mtu,
    phase_start_ms: u64 = 0,
    rs_sent: u8 = 0,
    last_rs_ms: u64 = 0,
    dad_ns_sent: bool = false,
    neighbors: NeighborCache = .{},

    pub fn init(mac: types.MacAddr) SlaacState {
        return .{
            .mac = mac,
            .phase = .dad_link_local,
            .link_local = ipv6.Ipv6Addr.linkLocalFromMac(mac),
        };
    }

    pub fn hasAddress(self: *const SlaacState, addr: ipv6.Ipv6Addr) bool {
        if (self.phase != .dad_failed and addr.eql(self.link_local)) return true;
        if (self.global_addr) |g| {
            if (addr.eql(g)) return true;
        }
        return false;
    }

    /// Drive DAD and Router Solicitation timers; returns outbound ICMPv6 payload if due.
    pub fn poll(self: *SlaacState, out_icmp: []u8, now_ms: u64) types.Error!?TxAction {
        self.neighbors.tick(now_ms);
        switch (self.phase) {
            .init => {
                self.link_local = ipv6.Ipv6Addr.linkLocalFromMac(self.mac);
                self.phase = .dad_link_local;
                self.phase_start_ms = now_ms;
                self.dad_ns_sent = false;
                return null;
            },
            .dad_link_local => {
                if (!self.dad_ns_sent) {
                    self.dad_ns_sent = true;
                    self.phase_start_ms = now_ms;
                    const dst = self.link_local.solicitedNodeMulticast();
                    const len = try encodeNeighborSolicitation(
                        out_icmp,
                        ipv6.Ipv6Addr.unspecified,
                        dst,
                        self.link_local,
                        null,
                    );
                    return .{ .src_ip = ipv6.Ipv6Addr.unspecified, .dst_ip = dst, .len = len };
                }
                if (now_ms >= self.phase_start_ms +| dad_wait_ms) {
                    self.phase = .router_solicit;
                    self.rs_sent = 0;
                    self.last_rs_ms = 0;
                }
                return null;
            },
            .router_solicit => {
                if (self.rs_sent >= max_rs_attempts) return null;
                if (self.rs_sent == 0 or now_ms >= self.last_rs_ms +| rs_interval_ms) {
                    self.rs_sent += 1;
                    self.last_rs_ms = now_ms;
                    const len = try encodeRouterSolicitation(out_icmp, self.link_local, self.mac);
                    return .{
                        .src_ip = self.link_local,
                        .dst_ip = ipv6.Ipv6Addr.all_routers_link_local,
                        .len = len,
                    };
                }
                return null;
            },
            .configured, .dad_failed => return null,
        }
    }

    /// Process an inbound ICMPv6 packet; optionally emits a reply (Echo Reply or NA)
    /// into `out_reply_icmp`.
    pub fn handleIcmpv6(
        self: *SlaacState,
        src_ip: ipv6.Ipv6Addr,
        dst_ip: ipv6.Ipv6Addr,
        hop_limit: u8,
        icmp_buf: []const u8,
        out_reply_icmp: []u8,
        now_ms: u64,
    ) types.Error!?TxAction {
        const hdr = try parseIcmpv6(src_ip, dst_ip, icmp_buf);
        switch (hdr.icmp_type) {
            type_echo_request => {
                if (hdr.code != 0) return error.MalformedPacket;
                const echo = try parseEcho(hdr);
                const reply_src = if (self.global_addr != null and dst_ip.eql(self.global_addr.?))
                    self.global_addr.?
                else
                    self.link_local;
                const len = try encodeEcho(
                    out_reply_icmp,
                    reply_src,
                    src_ip,
                    type_echo_reply,
                    echo.id,
                    echo.seq,
                    echo.payload,
                );
                return .{ .src_ip = reply_src, .dst_ip = src_ip, .len = len };
            },
            type_router_advertisement => {
                // RFC 4861 Section 6.1.2 mandatory RA validation.
                if (hop_limit != ndp_hop_limit or hdr.code != 0 or !src_ip.isLinkLocal()) {
                    return error.MalformedPacket;
                }
                const ra = try parseRouterAdvertisement(hdr);
                if (ra.src_mac) |rmac| {
                    self.neighbors.insertOrUpdate(src_ip, rmac, true, now_ms);
                }
                if (ra.router_lifetime_s > 0) {
                    self.default_router = src_ip;
                }
                if (ra.mtu) |m| {
                    if (m >= ipv6.min_mtu and m <= types.ethernet_mtu) {
                        self.path_mtu = @intCast(m);
                    }
                }
                if (ra.rdnss) |dns6| {
                    self.rdnss_server = dns6;
                }
                if (ra.prefix) |pfx| {
                    if (pfx.autonomous and pfx.prefix_len == 64 and pfx.valid_lifetime_s > 0 and
                        pfx.preferred_lifetime_s <= pfx.valid_lifetime_s and
                        !pfx.prefix.isLinkLocal() and !pfx.prefix.isMulticast() and !pfx.prefix.isUnspecified())
                    {
                        self.global_addr = ipv6.Ipv6Addr.fromEui64(pfx.prefix.bytes[0..8].*, self.mac);
                        self.global_prefix_len = 64;
                        self.phase = .configured;
                    }
                }
                return null;
            },
            type_neighbor_solicitation => {
                // RFC 4861 Section 7.1.1 mandatory NS validation.
                if (hop_limit != ndp_hop_limit or hdr.code != 0) {
                    return error.MalformedPacket;
                }
                const ns = try parseNeighborSolicitation(hdr);
                if (ns.target.isMulticast()) return error.MalformedPacket;
                if (src_ip.isUnspecified() and ns.src_mac != null) return error.MalformedPacket;
                // DAD conflict check: another node is probing our tentative link-local.
                if (self.phase == .dad_link_local and ns.target.eql(self.link_local)) {
                    self.phase = .dad_failed;
                    return null;
                }
                if (!self.hasAddress(ns.target)) return null;
                if (ns.src_mac) |smac| {
                    if (!src_ip.isUnspecified()) {
                        self.neighbors.insertOrUpdate(src_ip, smac, false, now_ms);
                    }
                }
                const reply_dst = if (src_ip.isUnspecified()) ipv6.Ipv6Addr.all_nodes_link_local else src_ip;
                const flags: u8 = if (src_ip.isUnspecified())
                    na_flag_override
                else
                    (na_flag_solicited | na_flag_override);
                const len = try encodeNeighborAdvertisement(
                    out_reply_icmp,
                    ns.target,
                    reply_dst,
                    ns.target,
                    flags,
                    self.mac,
                );
                return .{ .src_ip = ns.target, .dst_ip = reply_dst, .len = len };
            },
            type_neighbor_advertisement => {
                // RFC 4861 Section 7.1.2 mandatory NA validation.
                if (hop_limit != ndp_hop_limit or hdr.code != 0) {
                    return error.MalformedPacket;
                }
                const na = try parseNeighborAdvertisement(hdr);
                if (na.target.isMulticast()) return error.MalformedPacket;
                if (dst_ip.isMulticast() and (na.flags & na_flag_solicited) != 0) {
                    return error.MalformedPacket;
                }
                if (self.phase == .dad_link_local and na.target.eql(self.link_local)) {
                    self.phase = .dad_failed;
                    return null;
                }
                if (na.tgt_mac) |tmac| {
                    self.neighbors.insertOrUpdate(
                        na.target,
                        tmac,
                        (na.flags & na_flag_router) != 0,
                        now_ms,
                    );
                }
                return null;
            },
            type_packet_too_big => {
                if (hdr.code != 0) return error.MalformedPacket;
                if (hdr.body.len >= 4) {
                    const mtu = std.mem.readInt(u32, hdr.body[0..4], .big);
                    if (mtu >= ipv6.min_mtu and mtu < self.path_mtu) {
                        self.path_mtu = @intCast(mtu);
                    }
                }
                return null;
            },
            else => return null,
        }
    }
};

const testing = std.testing;

test "SLAAC DAD -> RS -> RA autoconfigures global IPv6, router, MTU, and RDNSS" {
    const mac = types.MacAddr.init(.{ 0x02, 0xaa, 0xbb, 0xcc, 0xdd, 0xee });
    var slaac = SlaacState.init(mac);
    var tx_buf: [128]u8 = undefined;

    // 1. Initial poll emits DAD Neighbor Solicitation from `::`.
    const dad_tx = (try slaac.poll(&tx_buf, 100)).?;
    try testing.expect(dad_tx.src_ip.isUnspecified());
    try testing.expectEqual(type_neighbor_solicitation, tx_buf[0]);

    // 2. Advance past DAD timeout (1000ms) -> transitions to router_solicit and emits RS.
    try testing.expect((try slaac.poll(&tx_buf, 1200)) == null);
    const rs_tx = (try slaac.poll(&tx_buf, 1201)).?;
    try testing.expect(rs_tx.dst_ip.eql(ipv6.Ipv6Addr.all_routers_link_local));
    try testing.expectEqual(type_router_solicitation, tx_buf[0]);

    // 3. Build Router Advertisement with Prefix 2001:db8:42::/64, MTU 1420, Src LLA, and RDNSS.
    const router_ip = try ipv6.Ipv6Addr.parse("fe80::1");
    const router_mac = types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x01 });
    const dns6 = try ipv6.Ipv6Addr.parse("2001:4860:4860::8888");
    const pfx = try ipv6.Ipv6Addr.parse("2001:db8:42::");
    var ra_buf: [128]u8 = @splat(0);
    ra_buf[0] = type_router_advertisement;
    ra_buf[4] = 64; // cur hop limit
    std.mem.writeInt(u16, ra_buf[6..8], 1800, .big); // router lifetime
    // Option 1: Src LLA (offset 16, len 8)
    ra_buf[16] = opt_src_lla;
    ra_buf[17] = 1;
    @memcpy(ra_buf[18..24], &router_mac.bytes);
    // Option 2: MTU (offset 24, len 8)
    ra_buf[24] = opt_mtu;
    ra_buf[25] = 1;
    std.mem.writeInt(u32, ra_buf[28..32], 1420, .big);
    // Option 3: Prefix Info (offset 32, len 32)
    ra_buf[32] = opt_prefix_info;
    ra_buf[33] = 4;
    ra_buf[34] = 64;
    ra_buf[35] = prefix_flag_on_link | prefix_flag_autonomous;
    std.mem.writeInt(u32, ra_buf[36..40], 86400, .big);
    std.mem.writeInt(u32, ra_buf[40..44], 14400, .big);
    @memcpy(ra_buf[48..64], &pfx.bytes);
    // Option 4: RDNSS (offset 64, len 24)
    ra_buf[64] = opt_rdnss;
    ra_buf[65] = 3;
    std.mem.writeInt(u32, ra_buf[68..72], 3600, .big);
    @memcpy(ra_buf[72..88], &dns6.bytes);
    finalizeIcmpv6Checksum(router_ip, ipv6.Ipv6Addr.all_nodes_link_local, ra_buf[0..88]);

    var reply_buf: [128]u8 = undefined;
    _ = try slaac.handleIcmpv6(router_ip, ipv6.Ipv6Addr.all_nodes_link_local, ndp_hop_limit, ra_buf[0..88], &reply_buf, 1300);

    try testing.expectEqual(SlaacState.Phase.configured, slaac.phase);
    try testing.expect(slaac.global_addr != null);
    try testing.expect(slaac.global_addr.?.inSamePrefix(pfx, 64));
    try testing.expectEqual(@as(u16, 1420), slaac.path_mtu);
    try testing.expect(slaac.rdnss_server.?.eql(dns6));
    try testing.expect(slaac.neighbors.lookup(router_ip, 1300).?.eql(router_mac));
}

test "NDP DAD conflict detection, NS->NA resolution, and zero-length option rejection" {
    const mac = types.MacAddr.init(.{ 0x02, 0x10, 0x20, 0x30, 0x40, 0x50 });
    var slaac = SlaacState.init(mac);
    var buf: [128]u8 = undefined;
    var reply: [128]u8 = undefined;

    // Peer sends NA defending our tentative link-local -> DAD fails!
    const peer_mac = types.MacAddr.init(.{ 0x02, 0x99, 0x88, 0x77, 0x66, 0x55 });
    const na_len = try encodeNeighborAdvertisement(
        &buf,
        slaac.link_local,
        ipv6.Ipv6Addr.all_nodes_link_local,
        slaac.link_local,
        na_flag_override,
        peer_mac,
    );
    _ = try slaac.handleIcmpv6(slaac.link_local, ipv6.Ipv6Addr.all_nodes_link_local, ndp_hop_limit, buf[0..na_len], &reply, 50);
    try testing.expectEqual(SlaacState.Phase.dad_failed, slaac.phase);

    // Malformed RA with opt_len == 0 must return error.MalformedPacket without looping.
    var bad_ra: [24]u8 = @splat(0);
    bad_ra[0] = type_router_advertisement;
    bad_ra[16] = opt_src_lla;
    bad_ra[17] = 0; // Forbidden zero length!
    const r_ip = try ipv6.Ipv6Addr.parse("fe80::1");
    finalizeIcmpv6Checksum(r_ip, ipv6.Ipv6Addr.all_nodes_link_local, &bad_ra);
    const hdr = try parseIcmpv6(r_ip, ipv6.Ipv6Addr.all_nodes_link_local, &bad_ra);
    try testing.expectError(error.MalformedPacket, parseRouterAdvertisement(hdr));
}

test "NDP rejects off-link hop_limit, non-zero code, non-link-local RA, and multicast NS/NA targets" {
    const mac = types.MacAddr.init(.{ 0x02, 0x10, 0x20, 0x30, 0x40, 0x50 });
    var slaac = SlaacState.init(mac);
    var reply: [128]u8 = undefined;

    // 1. Build valid RA payload, test hop_limit != 255, code != 0, and non-link-local src.
    const router_ll = try ipv6.Ipv6Addr.parse("fe80::1");
    const global_src = try ipv6.Ipv6Addr.parse("2001:db8::1");
    const dst_all = ipv6.Ipv6Addr.all_nodes_link_local;
    var ra_pkt: [16]u8 = @splat(0);
    ra_pkt[0] = type_router_advertisement;
    ra_pkt[1] = 0; // code
    ra_pkt[4] = 64; // cur hop limit
    std.mem.writeInt(u16, ra_pkt[6..8], 1800, .big); // router lifetime
    finalizeIcmpv6Checksum(router_ll, dst_all, &ra_pkt);

    // hop_limit = 64 (off-link) must fail.
    try testing.expectError(error.MalformedPacket, slaac.handleIcmpv6(router_ll, dst_all, 64, &ra_pkt, &reply, 100));
    try testing.expect(slaac.default_router == null);

    // non-link-local source IP must fail.
    var ra_global = ra_pkt;
    finalizeIcmpv6Checksum(global_src, dst_all, &ra_global);
    try testing.expectError(error.MalformedPacket, slaac.handleIcmpv6(global_src, dst_all, 255, &ra_global, &reply, 100));
    try testing.expect(slaac.default_router == null);

    // non-zero ICMPv6 code must fail.
    var ra_bad_code = ra_pkt;
    ra_bad_code[1] = 1;
    finalizeIcmpv6Checksum(router_ll, dst_all, &ra_bad_code);
    try testing.expectError(error.MalformedPacket, slaac.handleIcmpv6(router_ll, dst_all, 255, &ra_bad_code, &reply, 100));
    try testing.expect(slaac.default_router == null);

    // 2. NS with hop_limit != 255 must NOT trigger dad_failed, and multicast target must fail.
    var ns_buf: [64]u8 = undefined;
    const ns_len = try encodeNeighborSolicitation(&ns_buf, ipv6.Ipv6Addr.unspecified, dst_all, slaac.link_local, null);
    try testing.expectError(error.MalformedPacket, slaac.handleIcmpv6(ipv6.Ipv6Addr.unspecified, dst_all, 64, ns_buf[0..ns_len], &reply, 100));
    try testing.expectEqual(SlaacState.Phase.dad_link_local, slaac.phase);

    const mcast_ns_len = try encodeNeighborSolicitation(&ns_buf, router_ll, dst_all, dst_all, null);
    try testing.expectError(error.MalformedPacket, slaac.handleIcmpv6(router_ll, dst_all, 255, ns_buf[0..mcast_ns_len], &reply, 100));

    // 3. NA with hop_limit != 255 or multicast target must fail.
    var na_buf: [64]u8 = undefined;
    const na_len = try encodeNeighborAdvertisement(&na_buf, slaac.link_local, dst_all, slaac.link_local, na_flag_override, mac);
    try testing.expectError(error.MalformedPacket, slaac.handleIcmpv6(slaac.link_local, dst_all, 1, na_buf[0..na_len], &reply, 100));
    try testing.expectEqual(SlaacState.Phase.dad_link_local, slaac.phase);

    const mcast_na_len = try encodeNeighborAdvertisement(&na_buf, router_ll, dst_all, dst_all, na_flag_override, mac);
    try testing.expectError(error.MalformedPacket, slaac.handleIcmpv6(router_ll, dst_all, 255, na_buf[0..mcast_na_len], &reply, 100));
}
