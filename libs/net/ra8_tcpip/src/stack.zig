//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified freestanding embedded TCP/IP stack orchestrating:
//! PacketPool, Ethernet/ARP, IPv4, ICMP, UDP, DHCP client, DNS stub resolver,
//! and RFC 9293 TCP state machine over `LinkDevice` (`ra8_net_pal` or virtual wire).

const std = @import("std");
const types = @import("types.zig");
const packet_pool = @import("packet_pool.zig");
const eth_arp = @import("eth_arp.zig");
const ipv4 = @import("ipv4.zig");
const ipv6 = @import("ipv6.zig");
const icmp = @import("icmp.zig");
const icmpv6_ndp = @import("icmpv6_ndp.zig");
const udp = @import("udp.zig");
const udp_store_mod = @import("udp_store.zig");
const dhcp = @import("dhcp.zig");
const dns = @import("dns.zig");
const tcp_wire = @import("tcp_wire.zig");
const tcp = @import("tcp.zig");

pub const Stats = struct {
    rx_frames: u64 = 0,
    tx_frames: u64 = 0,
    rx_dropped_malformed: u64 = 0,
    rx_dropped_checksum: u64 = 0,
    rx_dropped_fragmented: u64 = 0,
    rx_dropped_unhandled: u64 = 0,
    arp_rx: u64 = 0,
    arp_hits: u64 = 0,
    arp_misses: u64 = 0,
    icmp_echo_rx: u64 = 0,
    icmp_reply_rx: u64 = 0,
    udp_rx: u64 = 0,
    tcp_rx: u64 = 0,
    ipv6_rx: u64 = 0,
    icmpv6_rx: u64 = 0,
    tx_pool_drops: u64 = 0,
};

/// Freestanding IPv4/ARP/ICMP/UDP/DHCP/DNS/TCP stack instance.
/// All storage is inline and statically bounded (zero heap allocation).
pub const Stack = struct {
    pub const max_arp_pending: usize = 4;
    pub const arp_pending_timeout_ms: u64 = 5_000;
    pub const dns_client_port: u16 = 53053;

    const PendingArpPacket = struct {
        active: bool = false,
        next_hop: types.Ipv4Addr = types.Ipv4Addr.unspecified,
        queued_ms: u64 = 0,
        handle: packet_pool.Handle = .{ .index = 0, .generation = 0 },
    };

    config: types.NetConfig,
    pool: packet_pool.DefaultPacketPool = .{},
    tx_queue: packet_pool.HandleQueue(16) = .{},
    arp_pending: [max_arp_pending]PendingArpPacket = @splat(.{}),
    arp: eth_arp.ArpTable = .{},
    ping: icmp.PingTracker = .{},
    udp_store: udp_store_mod.SharedUdpStore = .{},
    dhcp_client: dhcp.DhcpClient,
    dns_resolver: dns.DnsResolver,
    tcp_mgr: tcp.TcpManager,
    slaac: icmpv6_ndp.SlaacState,
    ipv6_enabled: bool = false,
    ip_id: u16 = 1,
    stats: Stats = .{},
    scratch_app: [types.ethernet_mtu - types.ipv4_header_min_len]u8 = @splat(0),
    scratch_l4: [types.ethernet_frame_max]u8 = @splat(0),

    pub fn init(config: types.NetConfig) Stack {
        const seed: u32 = (@as(u32, config.mac.bytes[2]) << 24) |
            (@as(u32, config.mac.bytes[3]) << 16) |
            (@as(u32, config.mac.bytes[4]) << 8) |
            @as(u32, config.mac.bytes[5]);
        return .{
            .config = config,
            .dhcp_client = dhcp.DhcpClient.init(config.mac, seed ^ 0x5241_3801),
            .dns_resolver = dns.DnsResolver.init(@truncate(seed ^ 0x1357)),
            .tcp_mgr = tcp.TcpManager.init(seed ^ 0x2468_ace1),
            .slaac = icmpv6_ndp.SlaacState.init(config.mac),
        };
    }

    /// Initialize an existing `Stack` in place without staging a ~160 KB
    /// temporary on the caller's stack (keeps Cortex-M85 PSPLIM happy).
    pub fn initInPlace(self: *Stack, config: types.NetConfig) void {
        const seed: u32 = (@as(u32, config.mac.bytes[2]) << 24) |
            (@as(u32, config.mac.bytes[3]) << 16) |
            (@as(u32, config.mac.bytes[4]) << 8) |
            @as(u32, config.mac.bytes[5]);
        @memset(std.mem.asBytes(self), 0);
        self.config = config;
        for (&self.pool.slots) |*s| s.generation = 1;
        self.arp.ttl_ms = eth_arp.ArpTable.default_ttl_ms;
        self.udp_store.initInPlace();
        self.dhcp_client = dhcp.DhcpClient.init(config.mac, seed ^ 0x5241_3801);
        const dns_seed: u16 = @truncate(seed ^ 0x1357);
        self.dns_resolver.next_id = if (dns_seed == 0) 0x1000 else dns_seed;
        self.tcp_mgr.initInPlace(seed ^ 0x2468_ace1);
        self.slaac = icmpv6_ndp.SlaacState.init(config.mac);
        self.ipv6_enabled = false;
        self.ip_id = 1;
    }

    /// Enable IPv6 SLAAC/NDP state machine timers on this stack.
    pub fn enableIpv6(self: *Stack) void {
        self.ipv6_enabled = true;
    }

    /// Bind a dual-stack (IPv4 + IPv6) UDP socket on `port`.
    pub fn dualUdpBind(self: *Stack, port: u16, v6_only: bool) types.Error!ipv6.DualUdpTable.Handle {
        return self.udp_store.bindDual(port, v6_only);
    }

    pub fn dualUdpClose(self: *Stack, handle: ipv6.DualUdpTable.Handle) types.Error!void {
        return self.udp_store.closeDual(handle);
    }

    pub fn dualUdpRecvFrom(
        self: *Stack,
        handle: ipv6.DualUdpTable.Handle,
        out: []u8,
    ) types.Error!?ipv6.DualUdpTable.RxDatagram {
        return self.udp_store.recvFromDual(handle, out);
    }

    pub fn dualUdpSendTo(
        self: *Stack,
        src_port: u16,
        dst: ipv6.DualEndpoint,
        payload: []const u8,
        now_ms: u64,
    ) types.Error!void {
        switch (dst.ip) {
            .v4 => |ip4| try self.sendUdpRaw(self.config.ip, ip4, src_port, dst.port, payload, now_ms),
            .v6 => |ip6| {
                const src6 = if (!ip6.isLinkLocal())
                    self.slaac.global_addr orelse self.slaac.link_local
                else
                    self.slaac.link_local;
                const ulen = try ipv6.encodeUdpV6(&self.scratch_l4, src6, ip6, src_port, dst.port, payload);
                try self.sendIpv6(src6, ip6, ipv6.next_udp, self.scratch_l4[0..ulen], now_ms);
            },
        }
    }

    pub fn dnsStartQueryAaaa(self: *Stack, hostname: []const u8, now_ms: u64) types.Error!dns.QueryHandle {
        return self.dns_resolver.startQueryAaaa(hostname, now_ms);
    }

    pub fn dnsQueryStatusV6(self: *const Stack, handle: dns.QueryHandle) types.Error!dns.QueryStatusV6 {
        return self.dns_resolver.queryStatusV6(handle);
    }

    /// Release all queued TX and ARP-pending packet pool handles.
    pub fn drainAllQueues(self: *Stack) void {
        while (self.tx_queue.pop()) |h| {
            self.pool.free(h) catch {};
        }
        for (&self.arp_pending) |*slot| {
            if (slot.active) {
                self.pool.free(slot.handle) catch {};
                slot.active = false;
            }
        }
    }

    /// Poll a `LinkDevice`: drain RX frames, advance timers, and transmit queued frames.
    pub fn poll(self: *Stack, link: types.LinkDevice, now_ms: u64) void {
        if (!link.linkUp()) {
            self.tick(now_ms);
            return;
        }

        // 1. Drain inbound frames from link (bounded per poll to prevent livelock).
        // `scratch_l4` is only used by TX UDP encoders (never inside `injectFrame`),
        // so reusing it here keeps 1,518 bytes off the caller's RTOS thread stack.
        var rx_count: usize = 0;
        while (rx_count < 16) : (rx_count += 1) {
            const maybe_len = link.recvFrame(&self.scratch_l4) catch break;
            const n = maybe_len orelse break;
            if (n == 0 or n > self.scratch_l4.len) continue;
            self.injectFrame(self.scratch_l4[0..n], now_ms);
        }

        // 2. Advance protocol timers and generate outbound protocol traffic.
        self.tick(now_ms);

        // 3. Flush outbound Ethernet frames to the link.
        var tx_count: usize = 0;
        while (tx_count < 32) : (tx_count += 1) {
            const handle = self.tx_queue.pop() orelse break;
            defer self.pool.free(handle) catch {};
            const frame = self.pool.slice(handle) catch continue;
            link.sendFrame(frame) catch continue;
            self.stats.tx_frames +|= 1;
        }
    }

    /// Pop one queued outbound Ethernet frame (for direct host/fuzz harnesses).
    pub fn popTxFrame(self: *Stack, out_buf: []u8) ?usize {
        const handle = self.tx_queue.pop() orelse return null;
        defer self.pool.free(handle) catch {};
        const frame = self.pool.slice(handle) catch return null;
        if (out_buf.len < frame.len) return null;
        @memcpy(out_buf[0..frame.len], frame);
        self.stats.tx_frames +|= 1;
        return frame.len;
    }

    /// Advance internal protocol timers (ARP, DHCP, DNS, TCP) without link I/O.
    pub fn tick(self: *Stack, now_ms: u64) void {
        _ = self.arp.expire(now_ms);
        self.expireArpPending(now_ms);

        // DHCP client state machine & lease application.
        const dhcp_buf = self.scratch_app[0..576];
        if (self.dhcp_client.poll(dhcp_buf, now_ms) catch null) |action| {
            self.sendUdpRaw(
                if (action.use_zero_src_ip) types.Ipv4Addr.unspecified else self.config.ip,
                action.dst_ip,
                dhcp.client_port,
                dhcp.server_port,
                dhcp_buf[0..action.len],
                now_ms,
            ) catch {};
        }
        if (self.dhcp_client.takeLeaseUpdate()) |lease| {
            self.config.ip = lease.ip;
            self.config.subnet_mask = lease.subnet_mask;
            self.config.gateway = lease.gateway;
            if (!lease.dns_server.isUnspecified()) {
                self.config.dns_server = lease.dns_server;
            }
        }

        // DNS stub resolver queries & retries.
        if (!self.config.dns_server.isUnspecified() and !self.config.ip.isUnspecified()) {
            const dns_buf = self.scratch_app[0..512];
            var dns_emits: usize = 0;
            while (dns_emits < 4) : (dns_emits += 1) {
                const tx = (self.dns_resolver.poll(dns_buf, now_ms) catch null) orelse break;
                self.sendUdpRaw(
                    self.config.ip,
                    self.config.dns_server,
                    dns_client_port,
                    dns.dns_port,
                    dns_buf[0..tx.len],
                    now_ms,
                ) catch break;
            }
        }

        // TCP timers & outbound segments.
        self.tcp_mgr.tick(now_ms);
        if (!self.config.ip.isUnspecified()) {
            var tcp_emits: usize = 0;
            while (tcp_emits < 16) : (tcp_emits += 1) {
                const meta = (self.tcp_mgr.pollTx(self.config.ip, &self.scratch_app, now_ms) catch null) orelse break;
                self.sendIpv4(self.config.ip, meta.dst_ip, .tcp, self.scratch_app[0..meta.len], now_ms) catch break;
            }
        }

        // IPv6 SLAAC/NDP timers.
        if (self.ipv6_enabled) {
            if (self.slaac.poll(&self.scratch_app, now_ms) catch null) |act| {
                self.sendIpv6(act.src_ip, act.dst_ip, ipv6.next_icmpv6, self.scratch_app[0..act.len], now_ms) catch {};
            }
        }
    }

    /// Inject a raw Ethernet frame into the stack (RX path; fuzz-safe).
    pub fn injectFrame(self: *Stack, frame: []const u8, now_ms: u64) void {
        self.stats.rx_frames +|= 1;
        const eth = eth_arp.parseEth(frame) catch {
            self.stats.rx_dropped_malformed +|= 1;
            return;
        };

        // Destination MAC filter: accept unicast to us, broadcast, or multicast (IPv6 NDP / mDNS).
        if (!eth.header.dst.eql(self.config.mac) and !eth.header.dst.isBroadcast() and !eth.header.dst.isMulticast()) {
            return;
        }

        switch (eth.header.ethertype) {
            .arp => self.handleArpFrame(eth.payload, now_ms),
            .ipv4 => self.handleIpv4Frame(eth.header.src, eth.payload, now_ms),
            .ipv6 => {
                if (self.ipv6_enabled) {
                    self.handleIpv6Frame(eth.header.src, eth.payload, now_ms);
                } else {
                    self.stats.rx_dropped_unhandled += 1;
                }
            },
            else => self.stats.rx_dropped_unhandled += 1,
        }
    }

    // ---- High-level convenience APIs ----

    /// Send an ICMP Echo Request (ping) to `dst`.
    pub fn sendPing(
        self: *Stack,
        dst: types.Ipv4Addr,
        identifier: u16,
        sequence: u16,
        payload: []const u8,
        now_ms: u64,
    ) types.Error!void {
        if (self.config.ip.isUnspecified()) return error.InvalidState;
        const n = try icmp.encodeEcho(&self.scratch_app, .echo_request, identifier, sequence, payload);
        self.ping.recordSent(dst, identifier, sequence, now_ms);
        try self.sendIpv4(self.config.ip, dst, .icmp, self.scratch_app[0..n], now_ms);
    }

    /// Bind a UDP socket (pass `0` for ephemeral port).
    pub fn udpBind(self: *Stack, port: u16) types.Error!udp.SocketHandle {
        return self.udp_store.bindV4(port);
    }

    pub fn udpUnbind(self: *Stack, handle: udp.SocketHandle) types.Error!void {
        return self.udp_store.unbindV4(handle);
    }

    /// Send a UDP datagram from a bound socket handle.
    pub fn udpSendTo(
        self: *Stack,
        handle: udp.SocketHandle,
        dst: types.Endpoint,
        payload: []const u8,
        now_ms: u64,
    ) types.Error!void {
        if (self.config.ip.isUnspecified()) return error.InvalidState;
        const src_port = try self.udp_store.localPortV4(handle);
        try self.sendUdpRaw(self.config.ip, dst.ip, src_port, dst.port, payload, now_ms);
    }

    pub fn udpRecvFrom(self: *Stack, handle: udp.SocketHandle, out_buf: []u8) types.Error!?udp.RecvResult {
        return self.udp_store.recvFromV4(handle, out_buf);
    }

    /// Start DHCPv4 lease acquisition.
    pub fn startDhcp(self: *Stack, now_ms: u64) void {
        self.dhcp_client.start(now_ms);
    }

    pub fn releaseDhcp(self: *Stack, now_ms: u64) types.Error!void {
        const dhcp_buf = self.scratch_app[0..576];
        if (try self.dhcp_client.release(dhcp_buf)) |action| {
            try self.sendUdpRaw(
                self.config.ip,
                action.dst_ip,
                dhcp.client_port,
                dhcp.server_port,
                dhcp_buf[0..action.len],
                now_ms,
            );
        }
        self.config.ip = types.Ipv4Addr.unspecified;
    }

    /// Start an asynchronous DNS A-record query.
    pub fn dnsResolve(self: *Stack, hostname: []const u8, now_ms: u64) types.Error!dns.QueryHandle {
        return self.dns_resolver.startQuery(hostname, now_ms);
    }

    pub fn dnsStatus(self: *const Stack, handle: dns.QueryHandle) types.Error!dns.QueryStatus {
        return self.dns_resolver.queryStatus(handle);
    }

    pub fn dnsRelease(self: *Stack, handle: dns.QueryHandle) types.Error!void {
        return self.dns_resolver.releaseQuery(handle);
    }

    // ---- TCP APIs ----

    pub fn tcpListen(self: *Stack, port: u16) types.Error!tcp.SocketHandle {
        return self.tcp_mgr.listen(port);
    }

    pub fn tcpAccept(self: *Stack, listen_handle: tcp.SocketHandle) types.Error!?tcp.SocketHandle {
        return self.tcp_mgr.accept(listen_handle);
    }

    pub fn tcpConnect(self: *Stack, dst: types.Endpoint, now_ms: u64) types.Error!tcp.SocketHandle {
        if (self.config.ip.isUnspecified()) return error.InvalidState;
        return self.tcp_mgr.connect(dst, now_ms);
    }

    pub fn tcpSend(self: *Stack, handle: tcp.SocketHandle, data: []const u8) types.Error!usize {
        return self.tcp_mgr.send(handle, data);
    }

    pub fn tcpRecv(self: *Stack, handle: tcp.SocketHandle, out: []u8) types.Error!usize {
        return self.tcp_mgr.recv(handle, out);
    }

    pub fn tcpClose(self: *Stack, handle: tcp.SocketHandle) types.Error!void {
        return self.tcp_mgr.close(handle);
    }

    pub fn tcpAbort(self: *Stack, handle: tcp.SocketHandle) types.Error!void {
        return self.tcp_mgr.abort(handle);
    }

    pub fn tcpState(self: *const Stack, handle: tcp.SocketHandle) types.Error!tcp.State {
        return self.tcp_mgr.socketState(handle);
    }

    // ---- Internal RX/TX helpers ----

    fn handleArpFrame(self: *Stack, payload: []const u8, now_ms: u64) void {
        self.stats.arp_rx += 1;
        const pkt = eth_arp.parseArp(payload) catch {
            self.stats.rx_dropped_malformed += 1;
            return;
        };

        // Learn sender MAC/IP opportunistically.
        self.arp.insert(pkt.sender_ip, pkt.sender_mac, now_ms);
        self.flushArpPendingFor(pkt.sender_ip, pkt.sender_mac);

        if (pkt.operation == .request and !self.config.ip.isUnspecified() and pkt.target_ip.eql(self.config.ip)) {
            const handle = self.pool.alloc() catch {
                self.stats.tx_pool_drops += 1;
                return;
            };
            const buf = self.pool.bufferMut(handle) catch {
                self.pool.free(handle) catch {};
                return;
            };
            const n = eth_arp.buildArpReplyFrame(
                buf,
                self.config.mac,
                self.config.ip,
                pkt.sender_mac,
                pkt.sender_ip,
            ) catch {
                self.pool.free(handle) catch {};
                return;
            };
            self.pool.setLen(handle, n) catch {
                self.pool.free(handle) catch {};
                return;
            };
            self.enqueueTxHandle(handle);
        }
    }

    fn handleIpv4Frame(self: *Stack, src_mac: types.MacAddr, payload: []const u8, now_ms: u64) void {
        const pkt = ipv4.parse(payload) catch |err| {
            switch (err) {
                error.BadChecksum => self.stats.rx_dropped_checksum += 1,
                error.FragmentedPacket => self.stats.rx_dropped_fragmented += 1,
                else => self.stats.rx_dropped_malformed += 1,
            }
            return;
        };

        // Allow DHCP replies before an IP is assigned (broadcast or directed while DHCP active).
        const is_dhcp_rx = self.dhcp_client.state != .idle and pkt.header.protocol == .udp;
        if (!ipv4.isDestinationForUs(pkt.header.dst, self.config) and !is_dhcp_rx) {
            return;
        }

        // Opportunistically cache direct same-subnet sender MAC.
        if (!pkt.header.src.isUnspecified() and !self.config.subnet_mask.isUnspecified() and
            pkt.header.src.inSameSubnet(self.config.ip, self.config.subnet_mask))
        {
            self.arp.insert(pkt.header.src, src_mac, now_ms);
            self.flushArpPendingFor(pkt.header.src, src_mac);
        }

        switch (pkt.header.protocol) {
            .icmp => self.handleIcmp(pkt.header.src, pkt.payload, now_ms),
            .udp => self.handleUdp(pkt.header.src, pkt.header.dst, pkt.payload, now_ms),
            .tcp => self.handleTcp(pkt.header.src, pkt.header.dst, pkt.payload, now_ms),
            else => self.stats.rx_dropped_unhandled += 1,
        }
    }

    fn handleIcmp(self: *Stack, src_ip: types.Ipv4Addr, payload: []const u8, now_ms: u64) void {
        const msg = icmp.parse(payload) catch |err| {
            if (err == error.BadChecksum) {
                self.stats.rx_dropped_checksum += 1;
            } else {
                self.stats.rx_dropped_malformed += 1;
            }
            return;
        };

        switch (msg.msg_type) {
            .echo_request => {
                self.stats.icmp_echo_rx += 1;
                if (self.config.ip.isUnspecified()) return;
                const n = icmp.encodeEcho(&self.scratch_app, .echo_reply, msg.identifier, msg.sequence, msg.payload) catch return;
                self.sendIpv4(self.config.ip, src_ip, .icmp, self.scratch_app[0..n], now_ms) catch {};
            },
            .echo_reply => {
                self.stats.icmp_reply_rx += 1;
                _ = self.ping.recordReply(src_ip, msg.identifier, msg.sequence, now_ms);
            },
            else => {},
        }
    }

    fn handleUdp(
        self: *Stack,
        src_ip: types.Ipv4Addr,
        dst_ip: types.Ipv4Addr,
        payload: []const u8,
        now_ms: u64,
    ) void {
        const dgram = udp.parse(src_ip, dst_ip, payload) catch |err| {
            if (err == error.BadChecksum) {
                self.stats.rx_dropped_checksum += 1;
            } else {
                self.stats.rx_dropped_malformed += 1;
            }
            return;
        };
        self.stats.udp_rx += 1;

        if (dgram.header.dst_port == dhcp.client_port and self.dhcp_client.state != .idle) {
            self.dhcp_client.handleMessage(dgram.payload, now_ms) catch {
                self.stats.rx_dropped_malformed += 1;
            };
            if (self.dhcp_client.takeLeaseUpdate()) |lease| {
                self.config.ip = lease.ip;
                self.config.subnet_mask = lease.subnet_mask;
                self.config.gateway = lease.gateway;
                if (!lease.dns_server.isUnspecified()) {
                    self.config.dns_server = lease.dns_server;
                }
            }
            return;
        }

        if (dgram.header.dst_port == dns_client_port and dgram.header.src_port == dns.dns_port and
            !self.config.dns_server.isUnspecified() and src_ip.eql(self.config.dns_server))
        {
            const handled = self.dns_resolver.handleResponse(dgram.payload, now_ms) catch {
                self.stats.rx_dropped_malformed += 1;
                return;
            };
            if (handled) return;
        }

        _ = self.udp_store.deliverV4(src_ip, dgram);
        _ = self.udp_store.deliverDual(dgram.header.dst_port, .{ .ip = .{ .v4 = src_ip }, .port = dgram.header.src_port }, dgram.payload);
    }

    fn handleIpv6Frame(self: *Stack, src_mac: types.MacAddr, payload: []const u8, now_ms: u64) void {
        _ = src_mac;
        if (!self.ipv6_enabled) return;
        const pkt = ipv6.parse(payload) catch |err| {
            if (err == error.FragmentedPacket) {
                self.stats.rx_dropped_fragmented += 1;
            } else {
                self.stats.rx_dropped_malformed += 1;
            }
            return;
        };
        self.stats.ipv6_rx += 1;
        if (!pkt.header.dst.isMulticast() and !self.slaac.hasAddress(pkt.header.dst)) return;

        switch (pkt.upper_proto) {
            ipv6.next_icmpv6 => {
                self.stats.icmpv6_rx += 1;
                const reply = self.slaac.handleIcmpv6(
                    pkt.header.src,
                    pkt.header.dst,
                    pkt.header.hop_limit,
                    pkt.payload,
                    &self.scratch_app,
                    now_ms,
                ) catch |err| {
                    if (err == error.BadChecksum) {
                        self.stats.rx_dropped_checksum += 1;
                    } else {
                        self.stats.rx_dropped_malformed += 1;
                    }
                    return;
                };
                if (reply) |act| {
                    self.sendIpv6(act.src_ip, act.dst_ip, ipv6.next_icmpv6, self.scratch_app[0..act.len], now_ms) catch {};
                }
            },
            ipv6.next_udp => {
                const dgram = ipv6.parseUdpV6(pkt.header.src, pkt.header.dst, pkt.payload) catch |err| {
                    if (err == error.BadChecksum) {
                        self.stats.rx_dropped_checksum += 1;
                    } else {
                        self.stats.rx_dropped_malformed += 1;
                    }
                    return;
                };
                self.stats.udp_rx += 1;
                _ = self.udp_store.deliverDual(dgram.dst_port, .{ .ip = .{ .v6 = pkt.header.src }, .port = dgram.src_port }, dgram.payload);
            },
            else => {
                self.stats.rx_dropped_unhandled += 1;
            },
        }
    }

    pub fn sendIpv6(
        self: *Stack,
        src_ip: ipv6.Ipv6Addr,
        dst_ip: ipv6.Ipv6Addr,
        next_header: u8,
        payload: []const u8,
        now_ms: u64,
    ) types.Error!void {
        const dst_mac: types.MacAddr = if (dst_ip.isMulticast())
            dst_ip.multicastMac()
        else if (self.slaac.neighbors.lookup(dst_ip, now_ms)) |m|
            m
        else if (self.slaac.default_router) |gw|
            self.slaac.neighbors.lookup(gw, now_ms) orelse return error.ArpPending
        else
            return error.ArpPending;

        const handle = self.pool.alloc() catch |err| {
            self.stats.tx_pool_drops += 1;
            return err;
        };
        errdefer self.pool.free(handle) catch {};

        const frame_buf = try self.pool.bufferMut(handle);
        if (frame_buf.len < types.ethernet_header_len) return error.BufferTooSmall;
        const ip6_len = try ipv6.encode(frame_buf[types.ethernet_header_len..], .{
            .next_header = next_header,
            .hop_limit = if (next_header == ipv6.next_icmpv6) 255 else ipv6.default_hop_limit,
            .src = src_ip,
            .dst = dst_ip,
        }, payload);
        _ = try eth_arp.encodeEthHeader(frame_buf, .{
            .dst = dst_mac,
            .src = self.config.mac,
            .ethertype = .ipv6,
        });
        try self.pool.setLen(handle, types.ethernet_header_len + ip6_len);
        self.enqueueTxHandle(handle);
    }

    fn handleTcp(
        self: *Stack,
        src_ip: types.Ipv4Addr,
        dst_ip: types.Ipv4Addr,
        payload: []const u8,
        now_ms: u64,
    ) void {
        if (dst_ip.isBroadcast() or dst_ip.isMulticast()) return;
        const seg = tcp_wire.parse(src_ip, dst_ip, payload) catch |err| {
            if (err == error.BadChecksum) {
                self.stats.rx_dropped_checksum += 1;
            } else {
                self.stats.rx_dropped_malformed += 1;
            }
            return;
        };
        self.stats.tcp_rx += 1;
        self.tcp_mgr.handleSegment(src_ip, seg, now_ms);
    }

    fn sendUdpRaw(
        self: *Stack,
        src_ip: types.Ipv4Addr,
        dst_ip: types.Ipv4Addr,
        src_port: u16,
        dst_port: u16,
        payload: []const u8,
        now_ms: u64,
    ) types.Error!void {
        const n = try udp.encode(&self.scratch_l4, src_ip, dst_ip, src_port, dst_port, payload);
        try self.sendIpv4(src_ip, dst_ip, .udp, self.scratch_l4[0..n], now_ms);
    }

    fn sendIpv4(
        self: *Stack,
        src_ip: types.Ipv4Addr,
        dst_ip: types.Ipv4Addr,
        protocol: ipv4.Protocol,
        payload: []const u8,
        now_ms: u64,
    ) types.Error!void {
        const next_hop = self.config.nextHop(dst_ip) orelse return error.InvalidAddress;
        const ip_id = self.ip_id;
        self.ip_id = self.ip_id +% 1;

        if (self.arp.lookup(next_hop, now_ms)) |dst_mac| {
            self.stats.arp_hits += 1;
            const handle = self.pool.alloc() catch |err| {
                self.stats.tx_pool_drops += 1;
                return err;
            };
            errdefer self.pool.free(handle) catch {};

            const frame_buf = try self.pool.bufferMut(handle);
            if (frame_buf.len < types.ethernet_header_len) return error.BufferTooSmall;
            const ip_len = try ipv4.encode(
                frame_buf[types.ethernet_header_len..],
                src_ip,
                dst_ip,
                protocol,
                ip_id,
                ipv4.default_ttl,
                payload,
            );
            _ = try eth_arp.encodeEthHeader(frame_buf, .{
                .dst = dst_mac,
                .src = self.config.mac,
                .ethertype = .ipv4,
            });
            try self.pool.setLen(handle, types.ethernet_header_len + ip_len);
            self.enqueueTxHandle(handle);
            return;
        }

        // Cache miss: stash IPv4 packet in ARP-pending queue and emit ARP request.
        self.stats.arp_misses += 1;
        const ip_handle = self.pool.alloc() catch |err| {
            self.stats.tx_pool_drops += 1;
            return err;
        };
        const ip_buf = self.pool.bufferMut(ip_handle) catch |err| {
            self.pool.free(ip_handle) catch {};
            return err;
        };
        const ip_len = ipv4.encode(
            ip_buf,
            src_ip,
            dst_ip,
            protocol,
            ip_id,
            ipv4.default_ttl,
            payload,
        ) catch |err| {
            self.pool.free(ip_handle) catch {};
            return err;
        };
        self.pool.setLen(ip_handle, ip_len) catch |err| {
            self.pool.free(ip_handle) catch {};
            return err;
        };
        self.stashArpPending(next_hop, ip_handle, now_ms);

        if (self.arp.shouldSendRequest(next_hop, now_ms)) {
            self.sendArpRequest(next_hop);
        }
    }

    fn sendArpRequest(self: *Stack, target_ip: types.Ipv4Addr) void {
        const handle = self.pool.alloc() catch {
            self.stats.tx_pool_drops += 1;
            return;
        };
        const buf = self.pool.bufferMut(handle) catch {
            self.pool.free(handle) catch {};
            return;
        };
        const n = eth_arp.buildArpRequestFrame(buf, self.config.mac, self.config.ip, target_ip) catch {
            self.pool.free(handle) catch {};
            return;
        };
        self.pool.setLen(handle, n) catch {
            self.pool.free(handle) catch {};
            return;
        };
        self.enqueueTxHandle(handle);
    }

    fn stashArpPending(self: *Stack, next_hop: types.Ipv4Addr, ip_handle: packet_pool.Handle, now_ms: u64) void {
        for (&self.arp_pending) |*slot| {
            if (!slot.active) {
                slot.* = .{
                    .active = true,
                    .next_hop = next_hop,
                    .queued_ms = now_ms,
                    .handle = ip_handle,
                };
                return;
            }
        }
        // Evict oldest pending slot safely without leaking its pool handle.
        var oldest: *PendingArpPacket = &self.arp_pending[0];
        for (self.arp_pending[1..]) |*slot| {
            if (slot.queued_ms < oldest.queued_ms) oldest = slot;
        }
        self.pool.free(oldest.handle) catch {};
        oldest.* = .{
            .active = true,
            .next_hop = next_hop,
            .queued_ms = now_ms,
            .handle = ip_handle,
        };
    }

    fn flushArpPendingFor(self: *Stack, resolved_ip: types.Ipv4Addr, resolved_mac: types.MacAddr) void {
        for (&self.arp_pending) |*slot| {
            if (!slot.active or !slot.next_hop.eql(resolved_ip)) continue;
            const ip_handle = slot.handle;
            slot.active = false;
            defer self.pool.free(ip_handle) catch {};

            const ip_bytes = self.pool.slice(ip_handle) catch continue;
            const frame_handle = self.pool.alloc() catch {
                self.stats.tx_pool_drops += 1;
                continue;
            };
            const frame_buf = self.pool.bufferMut(frame_handle) catch {
                self.pool.free(frame_handle) catch {};
                continue;
            };
            const total = eth_arp.encodeEthFrame(frame_buf, .{
                .dst = resolved_mac,
                .src = self.config.mac,
                .ethertype = .ipv4,
            }, ip_bytes) catch {
                self.pool.free(frame_handle) catch {};
                continue;
            };
            self.pool.setLen(frame_handle, total) catch {
                self.pool.free(frame_handle) catch {};
                continue;
            };
            self.enqueueTxHandle(frame_handle);
        }
    }

    fn expireArpPending(self: *Stack, now_ms: u64) void {
        for (&self.arp_pending) |*slot| {
            if (!slot.active) continue;
            if (now_ms >= slot.queued_ms and (now_ms - slot.queued_ms) >= arp_pending_timeout_ms) {
                self.pool.free(slot.handle) catch {};
                slot.active = false;
            }
        }
    }

    fn enqueueTxHandle(self: *Stack, handle: packet_pool.Handle) void {
        self.tx_queue.push(handle) catch {
            self.pool.free(handle) catch {};
            self.stats.tx_pool_drops += 1;
        };
    }
};

test {
    std.testing.refAllDecls(resilience_stress_tests);
}

const resilience_stress_tests = struct {
    const net = @import("stack_root.zig");

    const testing = std.testing;

    const dev_mac = net.types.MacAddr.init(.{ 0x02, 0x17, 0x35, 0x00, 0x00, 0x01 });
    const peer_mac = net.types.MacAddr.init(.{ 0x02, 0x17, 0x35, 0x00, 0x00, 0x02 });
    const dev_ip = net.types.Ipv4Addr.init(10, 99, 0, 1);
    const peer_ip = net.types.Ipv4Addr.init(10, 99, 0, 2);
    const mask24 = net.types.Ipv4Addr.init(255, 255, 255, 0);

    fn initTestStack() net.stack.Stack {
        var st = net.stack.Stack.init(.{
            .mac = dev_mac,
            .ip = dev_ip,
            .subnet_mask = mask24,
        });
        st.enableIpv6();
        st.arp.insert(peer_ip, peer_mac, 0);
        return st;
    }

    test "Resilience: PacketPool exhaustion degrades gracefully with zero handle leaks" {
        var st = initTestStack();
        const initial_free = st.pool.freeCount();
        try testing.expectEqual(st.pool.capacity(), initial_free);

        // Exhaust all pool slots by queueing outbound UDP frames without draining TX.
        var sent_ok: usize = 0;
        var pool_exhausted: usize = 0;
        for (0..80) |i| {
            const res = st.dualUdpSendTo(5000, .{ .ip = .{ .v4 = peer_ip }, .port = 6000 }, "burst-payload", i * 5);
            if (res) |_| {
                sent_ok += 1;
            } else |err| {
                try testing.expectEqual(error.PoolExhausted, err);
                pool_exhausted += 1;
            }
        }
        try testing.expect(sent_ok > 0);
        // Saturate directly if TX queue bounded capacity capped queued handles first.
        var held: [16]net.packet_pool.Handle = undefined;
        var held_n: usize = 0;
        while (st.pool.alloc()) |h| {
            held[held_n] = h;
            held_n += 1;
        } else |err| {
            try testing.expectEqual(error.PoolExhausted, err);
        }
        try testing.expectEqual(@as(usize, 0), st.pool.freeCount());

        // Under 0 free buffers, dualUdpSendTo MUST fail cleanly with PoolExhausted and track tx_pool_drops.
        try testing.expectError(error.PoolExhausted, st.dualUdpSendTo(5000, .{ .ip = .{ .v4 = peer_ip }, .port = 6000 }, "drop-me", 500));
        try testing.expect(st.stats.tx_pool_drops > 0);

        // Release all held handles + drain TX queue -> 100% pool capacity recovered!
        for (held[0..held_n]) |h| try st.pool.free(h);
        st.drainAllQueues();
        try testing.expectEqual(initial_free, st.pool.freeCount());

        // Normal traffic succeeds immediately after recovery.
        try st.dualUdpSendTo(5000, .{ .ip = .{ .v4 = peer_ip }, .port = 6000 }, "recovered-ok", 600);
        var out: [net.types.ethernet_frame_max]u8 = undefined;
        try testing.expect(st.popTxFrame(&out) != null);
        try testing.expectEqual(initial_free, st.pool.freeCount());
    }

    test "Resilience: SYN-flood (200 spoofed SYNs) cannot wedge listener or starve legitimate client" {
        var server = initTestStack();
        const listen_h = try server.tcpListen(443);

        // Flood 200 distinct spoofed (src_ip, src_port) SYN segments into the listener.
        var now: u64 = 100;
        for (0..200) |i| {
            const spoof_ip = net.types.Ipv4Addr.init(198, 51, @truncate(i >> 8), @truncate((i & 0xff) + 1));
            const syn_seg: net.tcp_wire.Segment = .{
                .header = .{
                    .src_port = @intCast(20_000 + i),
                    .dst_port = 443,
                    .seq_num = @intCast(0x1000_0000 + i * 17),
                    .ack_num = 0,
                    .flags = net.tcp_wire.flag_syn,
                    .window = 4096,
                    .mss = 1460,
                },
                .payload = &.{},
            };
            server.tcp_mgr.handleSegment(spoof_ip, syn_seg, now);
            now += 5;
        }

        // Half-open eviction must have engaged without panicking or dropping listener.
        try testing.expect(server.tcp_mgr.syn_evictions > 0);
        try testing.expectEqual(net.tcp.State.listen, try server.tcpState(listen_h));

        // Advance timers so all unacked spoofed SYN_RECEIVED slots expire and auto-release.
        for (0..40) |_| {
            now += 2_000;
            server.tcp_mgr.tick(now);
        }

        // Now a legitimate client connects over VirtualSwitch and transfers data cleanly!
        var sw = net.virtual_net.VirtualSwitch.init(.{});
        var client = net.stack.Stack.init(.{
            .mac = peer_mac,
            .ip = peer_ip,
            .subnet_mask = mask24,
        });
        var ps = sw.attachPort(0, dev_mac);
        var pc = sw.attachPort(1, peer_mac);
        const ls = ps.linkDevice();
        const lc = pc.linkDevice();

        const cli_h = try client.tcpConnect(.{ .ip = dev_ip, .port = 443 }, now);
        var srv_h: ?net.tcp.SocketHandle = null;
        for (0..20) |_| {
            now += 10;
            sw.setNow(now);
            client.poll(lc, now);
            server.poll(ls, now);
            if (srv_h == null) srv_h = try server.tcpAccept(listen_h);
            if (srv_h != null) break;
        }
        try testing.expect(srv_h != null);
        _ = try client.tcpSend(cli_h, "legit-after-flood");
        for (0..10) |_| {
            now += 10;
            sw.setNow(now);
            client.poll(lc, now);
            server.poll(ls, now);
        }
        var rx: [32]u8 = undefined;
        const n = try server.tcpRecv(srv_h.?, &rx);
        try testing.expectEqualStrings("legit-after-flood", rx[0..n]);
    }

    test "Resilience: Malformed-packet storm across L2..L7 causes zero panics and zero loops" {
        var st = initTestStack();
        var prng_state: u64 = 0xdead_beef_1735_cafe;

        // 1. 600 deterministic pseudo-random Ethernet frames targeting IPv4, ARP, and IPv6.
        const ethertypes = [_]u16{ 0x0800, 0x0806, 0x86dd, 0x8100, 0xffff };
        var frame: [256]u8 = undefined;
        for (0..600) |iter| {
            prng_state ^= prng_state >> 12;
            prng_state ^= prng_state << 25;
            prng_state ^= prng_state >> 27;
            const r = prng_state *% 0x2545_f491_4f6c_dd1d;
            const flen: usize = @intCast((r % 240) + 1);
            for (0..flen) |j| {
                prng_state = prng_state *% 6364136223846793005 +% 1;
                frame[j] = @truncate(prng_state >> 32);
            }
            if (flen >= 14) {
                @memcpy(frame[0..6], &dev_mac.bytes);
                std.mem.writeInt(u16, frame[12..14], ethertypes[iter % ethertypes.len], .big);
            }
            st.injectFrame(frame[0..flen], iter);
            st.drainAllQueues();
        }

        // 2. Targeted adversarial protocol payloads across L4-L7 parsers.
        // DNS compression self-loop at offset 12.
        const dns_loop = [_]u8{
            0x12, 0x34, 0x81, 0x80, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0xc0, 0x0c, 0x00, 0x01, 0x00, 0x01,
        };
        var addrs4: [2]net.types.Ipv4Addr = undefined;
        try testing.expectError(error.CompressionLoop, net.dns.parseResponse(&dns_loop, 0x1234, &addrs4));

        // HTTP/1.1 conflicting Content-Length smuggling + overflow chunk hex.
        const smuggle = "HTTP/1.1 200 OK\r\nContent-Length: 5\r\nContent-Length: 10\r\n\r\n";
        try testing.expectError(error.MalformedPacket, net.http1.parseResponseHead(smuggle));
        var cdec: net.http1.ChunkedDecoder = .{};
        var out_b: [16]u8 = undefined;
        try testing.expectError(error.MalformedPacket, cdec.decode("fffffffffffffffff\r\n", &out_b));

        // WebSocket fragmented control frame & invalid UTF-8 text.
        var ws_srv = net.websocket.MessageAssembler(64).init(.server);
        const bad_ctrl = [_]u8{ 0x09, 0x80, 1, 2, 3, 4 }; // FIN=0 on Ping!
        try testing.expectError(error.MalformedPacket, ws_srv.feed(&bad_ctrl));
        var bad_utf8: [32]u8 = undefined;
        const ulen = try net.websocket.encodeFrame(&bad_utf8, .{
            .fin = true,
            .opcode = .text,
            .masked = true,
            .mask_key = .{ 1, 2, 3, 4 },
        }, &.{ 0xff, 0xfe, 0xfd });
        try testing.expectError(error.MalformedPacket, ws_srv.feed(bad_utf8[0..ulen]));

        // MQTT QoS=3 reserved flags + 5-byte malformed varint.
        const mqtt_qos3 = [_]u8{ 0x36, 0x04, 0x00, 0x01, 'a', 'b' };
        try testing.expectError(error.MalformedPacket, net.mqtt.decodePacket(&mqtt_qos3, .v5_0));
        const mqtt_var5 = [_]u8{ 0x30, 0x80, 0x80, 0x80, 0x80, 0x01 };
        try testing.expectError(error.MalformedPacket, net.mqtt.decodePacket(&mqtt_var5, .v5_0));

        // SNTP truncated packet.
        try testing.expectError(error.MalformedPacket, net.sntp.Packet.parse("too-short"));

        // 3. ARP & IPv6 Neighbor Cache flood (200 peers) stays bounded and keeps working.
        for (0..200) |i| {
            const ip4 = net.types.Ipv4Addr.init(10, 1, @truncate(i >> 8), @truncate((i & 0xff) + 1));
            const mac = net.types.MacAddr.init(.{ 0x02, 0xaa, 0, 0, @truncate(i >> 8), @truncate(i & 0xff) });
            st.arp.insert(ip4, mac, 1000 + i);
            const ip6 = net.ipv6.Ipv6Addr.linkLocalFromMac(mac);
            st.slaac.neighbors.insertOrUpdate(ip6, mac, false, 1000 + i);
        }
        // Verify stack still cleanly resolves and queues packets after the storm!
        st.arp.insert(peer_ip, peer_mac, 5000);
        try testing.expect(st.arp.lookup(peer_ip, 5000).?.eql(peer_mac));
        try testing.expectEqual(st.pool.capacity(), st.pool.freeCount());
    }
};
