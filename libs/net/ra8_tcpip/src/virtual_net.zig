//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic in-memory virtual Ethernet switch for host loopback and
//! fault-injection testing (packet drop, duplication, reordering, latency).
//! Zero heap allocation; connects up to 4 virtual `Stack` ports.

const std = @import("std");
const types = @import("types.zig");
const eth_arp = @import("eth_arp.zig");

pub const FaultProfile = struct {
    /// Drop every Nth frame sent across the wire (0 = disabled).
    drop_every_n: u32 = 0,
    /// Deterministic PRNG drop rate in parts-per-million (e.g. 50_000 = 5%).
    loss_ppm: u32 = 0,
    /// Duplicate every Nth non-dropped frame (0 = disabled).
    dup_every_n: u32 = 0,
    /// Swap delivery order of adjacent pairs when true.
    reorder_pairs: bool = false,
    /// Simulated one-way wire latency in milliseconds.
    latency_ms: u64 = 0,
    /// Deterministic PRNG latency jitter in [0, jitter_ms] milliseconds.
    jitter_ms: u64 = 0,
    /// Silent L3 MTU blackhole threshold in bytes (0 = disabled).
    mtu_blackhole_bytes: u16 = 0,
    /// Deterministic PRNG seed for repeatable torture runs.
    prng_seed: u64 = 0x5241_3854_4350_4950,
};

/// Fixed-capacity virtual Ethernet switch connecting up to `max_ports` nodes.
pub const VirtualSwitch = struct {
    pub const max_ports: usize = 4;
    pub const queue_depth: usize = 32;

    const WireFrame = struct {
        in_use: bool = false,
        deliver_at_ms: u64 = 0,
        len: u16 = 0,
        data: [types.ethernet_frame_max]u8 = @splat(0),
    };

    const PortQueue = struct {
        active: bool = false,
        link_up: bool = true,
        mac: types.MacAddr = types.MacAddr.zero,
        frames: [queue_depth]WireFrame = @splat(.{}),
        count: usize = 0,
    };

    ports: [max_ports]PortQueue = @splat(.{}),
    faults: FaultProfile = .{},
    now_ms: u64 = 0,
    tx_counter: u32 = 0,
    prng_state: u64 = 0x5241_3854_4350_4950,
    dropped_frames: u64 = 0,
    mtu_blackhole_drops: u64 = 0,
    delivered_frames: u64 = 0,
    duplicated_frames: u64 = 0,
    reordered_frames: u64 = 0,

    pub fn init(faults: FaultProfile) VirtualSwitch {
        return .{
            .faults = faults,
            .prng_state = if (faults.prng_seed == 0) 0x5241_3854_4350_4950 else faults.prng_seed,
        };
    }

    fn nextRand(self: *VirtualSwitch) u64 {
        var x = self.prng_state;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.prng_state = x;
        return x *% 0x2545_f491_4f6c_dd1d;
    }

    pub fn attachPort(self: *VirtualSwitch, port_idx: usize, mac: types.MacAddr) VirtualPort {
        std.debug.assert(port_idx < max_ports);
        self.ports[port_idx] = .{
            .active = true,
            .link_up = true,
            .mac = mac,
        };
        return .{
            .sw = self,
            .port_idx = port_idx,
        };
    }

    pub fn setLinkUp(self: *VirtualSwitch, port_idx: usize, up: bool) void {
        std.debug.assert(port_idx < max_ports);
        self.ports[port_idx].link_up = up;
    }

    pub fn setNow(self: *VirtualSwitch, now_ms: u64) void {
        self.now_ms = now_ms;
    }

    fn transmit(self: *VirtualSwitch, src_port: usize, frame: []const u8) types.Error!void {
        if (!self.ports[src_port].link_up) return error.LinkDown;
        if (frame.len < types.ethernet_header_len or frame.len > types.ethernet_frame_max) {
            return error.MessageTooLarge;
        }

        self.tx_counter +%= 1;
        if (self.faults.mtu_blackhole_bytes != 0 and
            frame.len > types.ethernet_header_len + @as(usize, self.faults.mtu_blackhole_bytes))
        {
            self.dropped_frames += 1;
            self.mtu_blackhole_drops += 1;
            return;
        }
        if (self.faults.drop_every_n != 0 and (self.tx_counter % self.faults.drop_every_n) == 0) {
            self.dropped_frames += 1;
            return;
        }
        if (self.faults.loss_ppm != 0 and (self.nextRand() % 1_000_000) < self.faults.loss_ppm) {
            self.dropped_frames += 1;
            return;
        }

        const parsed = eth_arp.parseEth(frame) catch return error.MalformedPacket;
        const extra_jitter: u64 = if (self.faults.jitter_ms != 0) self.nextRand() % (self.faults.jitter_ms + 1) else 0;
        const deliver_at = self.now_ms + self.faults.latency_ms + extra_jitter;
        const do_dup = self.faults.dup_every_n != 0 and (self.tx_counter % self.faults.dup_every_n) == 0;

        for (&self.ports, 0..) |*port, dst_idx| {
            if (!port.active or !port.link_up or dst_idx == src_port) continue;
            if (!parsed.header.dst.isBroadcast() and !parsed.header.dst.isMulticast() and !parsed.header.dst.eql(port.mac)) continue;

            self.enqueueToPort(port, frame, deliver_at);
            if (do_dup) {
                self.enqueueToPort(port, frame, deliver_at);
                self.duplicated_frames += 1;
            }
        }
    }

    fn enqueueToPort(self: *VirtualSwitch, port: *PortQueue, frame: []const u8, deliver_at: u64) void {
        if (port.count >= queue_depth) {
            self.dropped_frames += 1;
            return;
        }
        const idx = port.count;
        port.frames[idx].in_use = true;
        port.frames[idx].deliver_at_ms = deliver_at;
        port.frames[idx].len = @intCast(frame.len);
        @memcpy(port.frames[idx].data[0..frame.len], frame);
        port.count += 1;
        self.delivered_frames += 1;

        if (self.faults.reorder_pairs and port.count >= 2 and (port.count % 2) == 0) {
            const tmp = port.frames[port.count - 2];
            port.frames[port.count - 2] = port.frames[port.count - 1];
            port.frames[port.count - 1] = tmp;
            self.reordered_frames += 1;
        }
    }

    fn receive(self: *VirtualSwitch, dst_port: usize, out_buf: []u8) types.Error!?usize {
        const port = &self.ports[dst_port];
        if (!port.link_up) return error.LinkDown;

        for (0..port.count) |i| {
            if (!port.frames[i].in_use) continue;
            if (self.now_ms < port.frames[i].deliver_at_ms) continue;

            const n: usize = port.frames[i].len;
            if (out_buf.len < n) return error.BufferTooSmall;
            @memcpy(out_buf[0..n], port.frames[i].data[0..n]);

            // Compact queue preserving order of remaining frames.
            var j = i;
            while (j + 1 < port.count) : (j += 1) {
                port.frames[j] = port.frames[j + 1];
            }
            port.count -= 1;
            port.frames[port.count].in_use = false;
            return n;
        }
        return null;
    }
};

/// Handle implementing `LinkDevice` for one attached port on a `VirtualSwitch`.
pub const VirtualPort = struct {
    sw: *VirtualSwitch,
    port_idx: usize,

    pub fn linkDevice(self: *VirtualPort) types.LinkDevice {
        return .{
            .ctx = self,
            .vtable = &vtable,
        };
    }

    const vtable: types.LinkDevice.VTable = .{
        .sendFrame = sendFrameImpl,
        .recvFrame = recvFrameImpl,
        .linkUp = linkUpImpl,
        .macAddr = macAddrImpl,
    };

    fn sendFrameImpl(ctx: *anyopaque, frame: []const u8) types.Error!void {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.transmit(self.port_idx, frame);
    }

    fn recvFrameImpl(ctx: *anyopaque, out_buf: []u8) types.Error!?usize {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.receive(self.port_idx, out_buf);
    }

    fn linkUpImpl(ctx: *anyopaque) bool {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.ports[self.port_idx].link_up;
    }

    fn macAddrImpl(ctx: *anyopaque) types.MacAddr {
        const self: *VirtualPort = @ptrCast(@alignCast(ctx));
        return self.sw.ports[self.port_idx].mac;
    }
};

test {
    std.testing.refAllDecls(virtual_net_tests);
}

const virtual_net_tests = struct {
    const net = @import("stack_root.zig");

    const testing = std.testing;

    const mac_a = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x0a });
    const mac_b = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x00, 0x00, 0x0b });
    const ip_a = net.types.Ipv4Addr.init(192, 168, 77, 10);
    const ip_b = net.types.Ipv4Addr.init(192, 168, 77, 20);
    const mask = net.types.Ipv4Addr.init(255, 255, 255, 0);

    fn pollBoth(
        sw: *net.virtual_net.VirtualSwitch,
        a: *net.stack.Stack,
        pa: *net.virtual_net.VirtualPort,
        b: *net.stack.Stack,
        pb: *net.virtual_net.VirtualPort,
        now_ms: u64,
    ) void {
        sw.setNow(now_ms);
        a.poll(pa.linkDevice(), now_ms);
        b.poll(pb.linkDevice(), now_ms);
    }

    test "VirtualSwitch: ARP resolution, ICMP ping/pong RTT, and UDP round-trip" {
        var sw = net.virtual_net.VirtualSwitch.init(.{ .latency_ms = 5 });
        var port_a = sw.attachPort(0, mac_a);
        var port_b = sw.attachPort(1, mac_b);

        var node_a = net.stack.Stack.init(.{ .mac = mac_a, .ip = ip_a, .subnet_mask = mask });
        var node_b = net.stack.Stack.init(.{ .mac = mac_b, .ip = ip_b, .subnet_mask = mask });

        // Trigger ICMP ping from A -> B with empty ARP table; stack queues packet,
        // sends ARP request, resolves B's MAC, flushes queued ICMP Echo Request,
        // B replies with Echo Reply, and A records RTT.
        try node_a.sendPing(ip_b, 0x1234, 1, "ra8-ping", 100);
        var now: u64 = 100;
        for (0..12) |_| {
            pollBoth(&sw, &node_a, &port_a, &node_b, &port_b, now);
            now += 5;
        }

        try testing.expect(node_a.arp.lookup(ip_b, now).?.eql(mac_b));
        try testing.expectEqual(@as(u64, 1), node_b.stats.icmp_echo_rx);
        try testing.expectEqual(@as(u64, 1), node_a.stats.icmp_reply_rx);
        try testing.expect(node_a.ping.getReplyRtt(0x1234, 1) != null);

        // Bidirectional UDP exchange.
        const sock_a = try node_a.udpBind(4000);
        const sock_b = try node_b.udpBind(5000);
        try node_a.udpSendTo(sock_a, .{ .ip = ip_b, .port = 5000 }, "hello-udp", now);
        for (0..4) |_| {
            pollBoth(&sw, &node_a, &port_a, &node_b, &port_b, now);
            now += 5;
        }

        var rx: [64]u8 = undefined;
        const got_b = (try node_b.udpRecvFrom(sock_b, &rx)).?;
        try testing.expect(got_b.src.ip.eql(ip_a));
        try testing.expectEqual(@as(u16, 4000), got_b.src.port);
        try testing.expectEqualStrings("hello-udp", rx[0..got_b.len]);

        // Zero packet pool leaks on both nodes.
        try testing.expectEqual(@as(usize, 0), node_a.pool.usedCount());
        try testing.expectEqual(@as(usize, 0), node_b.pool.usedCount());
    }

    fn runTcpEchoScenario(faults: net.virtual_net.FaultProfile, payload_len: usize) !void {
        var sw = net.virtual_net.VirtualSwitch.init(faults);
        var port_srv = sw.attachPort(0, mac_a);
        var port_cli = sw.attachPort(1, mac_b);

        var server = net.stack.Stack.init(.{ .mac = mac_a, .ip = ip_a, .subnet_mask = mask });
        var client = net.stack.Stack.init(.{ .mac = mac_b, .ip = ip_b, .subnet_mask = mask });

        const listen_h = try server.tcpListen(7777);
        const cli_h = try client.tcpConnect(.{ .ip = ip_a, .port = 7777 }, 0);

        var tx_data: [8192]u8 = undefined;
        for (tx_data[0..payload_len], 0..) |*b, i| {
            b.* = @truncate((i * 17 + 3) & 0xff);
        }
        var rx_echo: [8192]u8 = undefined;
        var srv_buf: [1500]u8 = undefined;

        var srv_h: ?net.tcp.SocketHandle = null;
        var cli_sent: usize = 0;
        var cli_recv: usize = 0;
        var now: u64 = 0;

        var step: usize = 0;
        while (cli_recv < payload_len and step < 1500) : (step += 1) {
            pollBoth(&sw, &server, &port_srv, &client, &port_cli, now);
            now += 20;

            if (srv_h == null) {
                srv_h = try server.tcpAccept(listen_h);
            }

            if (srv_h) |sh| {
                // Echo server loop: forward all received bytes straight back.
                while (true) {
                    const n = server.tcpRecv(sh, &srv_buf) catch break;
                    if (n == 0) break;
                    var off: usize = 0;
                    while (off < n) {
                        const pushed = try server.tcpSend(sh, srv_buf[off..n]);
                        if (pushed == 0) break;
                        off += pushed;
                    }
                }
            }

            if ((try client.tcpState(cli_h)) == .established) {
                if (cli_sent < payload_len) {
                    const chunk = @min(payload_len - cli_sent, 512);
                    cli_sent += try client.tcpSend(cli_h, tx_data[cli_sent .. cli_sent + chunk]);
                }
                while (cli_recv < payload_len) {
                    const n = try client.tcpRecv(cli_h, rx_echo[cli_recv..payload_len]);
                    if (n == 0) break;
                    cli_recv += n;
                }
            }
        }

        try testing.expectEqual(payload_len, cli_sent);
        try testing.expectEqual(payload_len, cli_recv);
        try testing.expectEqualSlices(u8, tx_data[0..payload_len], rx_echo[0..payload_len]);

        // Clean teardown.
        try client.tcpClose(cli_h);
        if (srv_h) |sh| try server.tcpClose(sh);
        for (0..40) |_| {
            pollBoth(&sw, &server, &port_srv, &client, &port_cli, now);
            now += 100;
        }

        try testing.expectEqual(@as(usize, 0), server.pool.usedCount());
        try testing.expectEqual(@as(usize, 0), client.pool.usedCount());
    }

    test "VirtualSwitch: TCP echo server/client (8 KiB) on clean link" {
        try runTcpEchoScenario(.{ .latency_ms = 2 }, 8192);
    }

    test "VirtualSwitch: TCP echo server/client (4 KiB) survives packet drops, duplicates, and reordering" {
        try runTcpEchoScenario(.{
            .drop_every_n = 7,
            .dup_every_n = 11,
            .reorder_pairs = true,
            .latency_ms = 5,
        }, 4096);
    }

    test "VirtualSwitch: End-to-end DHCP DORA -> DNS resolution -> TCP connect" {
        var sw = net.virtual_net.VirtualSwitch.init(.{ .latency_ms = 2 });
        var port_gw = sw.attachPort(0, mac_a);
        var port_dev = sw.attachPort(1, mac_b);

        const gw_ip = net.types.Ipv4Addr.init(10, 42, 0, 1);
        const assigned_ip = net.types.Ipv4Addr.init(10, 42, 0, 55);

        // Gateway node hosts mock DHCP (UDP 67), mock DNS (UDP 53), and TCP service (port 80).
        var gw = net.stack.Stack.init(.{ .mac = mac_a, .ip = gw_ip, .subnet_mask = mask });
        const dhcp_srv_sock = try gw.udpBind(net.dhcp.server_port);
        const dns_srv_sock = try gw.udpBind(net.dns.dns_port);
        const http_listen = try gw.tcpListen(80);

        // Embedded device boots with 0.0.0.0 and starts DHCP.
        var dev = net.stack.Stack.init(.{ .mac = mac_b });
        dev.startDhcp(0);

        var now: u64 = 0;
        var rx_buf: [600]u8 = undefined;
        var tx_buf: [600]u8 = undefined;

        // Phase 1: DHCP DORA over VirtualSwitch.
        for (0..30) |_| {
            pollBoth(&sw, &gw, &port_gw, &dev, &port_dev, now);
            now += 20;

            if (try gw.udpRecvFrom(dhcp_srv_sock, &rx_buf)) |pkt| {
                const req = try net.dhcp.parseMessage(rx_buf[0..pkt.len]);
                if (req.msg_type == .discover) {
                    const n = try net.dhcp.encodeServerMessage(
                        &tx_buf,
                        .offer,
                        req.xid,
                        req.chaddr,
                        assigned_ip,
                        gw_ip,
                        mask,
                        gw_ip,
                        gw_ip,
                        300,
                    );
                    try gw.udpSendTo(dhcp_srv_sock, .{ .ip = net.types.Ipv4Addr.broadcast, .port = net.dhcp.client_port }, tx_buf[0..n], now);
                } else if (req.msg_type == .request) {
                    const n = try net.dhcp.encodeServerMessage(
                        &tx_buf,
                        .ack,
                        req.xid,
                        req.chaddr,
                        assigned_ip,
                        gw_ip,
                        mask,
                        gw_ip,
                        gw_ip,
                        300,
                    );
                    try gw.udpSendTo(dhcp_srv_sock, .{ .ip = net.types.Ipv4Addr.broadcast, .port = net.dhcp.client_port }, tx_buf[0..n], now);
                }
            }
            if (dev.dhcp_client.state == .bound) break;
        }

        try testing.expectEqual(net.dhcp.State.bound, dev.dhcp_client.state);
        try testing.expect(dev.config.ip.eql(assigned_ip));
        try testing.expect(dev.config.dns_server.eql(gw_ip));

        // Phase 2: DNS resolution over VirtualSwitch.
        const qh = try dev.dnsResolve("api.ra8.local", now);
        var resolved_ip: ?net.types.Ipv4Addr = null;
        for (0..30) |_| {
            pollBoth(&sw, &gw, &port_gw, &dev, &port_dev, now);
            now += 20;

            if (try gw.udpRecvFrom(dns_srv_sock, &rx_buf)) |pkt| {
                const qid = std.mem.readInt(u16, rx_buf[0..2], .big);
                const rlen = try net.dns.buildResponseA(&tx_buf, qid, "api.ra8.local", gw_ip, 120);
                try gw.udpSendTo(dns_srv_sock, pkt.src, tx_buf[0..rlen], now);
            }
            switch (try dev.dnsStatus(qh)) {
                .resolved => |ip| {
                    resolved_ip = ip;
                    break;
                },
                .failed => return error.TestUnexpectedResult,
                .pending => {},
            }
        }
        try dev.dnsRelease(qh);
        try testing.expect(resolved_ip.?.eql(gw_ip));

        // Phase 3: TCP connect to resolved IP & exchange HTTP-like request/response.
        const cli_tcp = try dev.tcpConnect(.{ .ip = resolved_ip.?, .port = 80 }, now);
        var srv_tcp: ?net.tcp.SocketHandle = null;
        var sent_req = false;
        var srv_replied = false;
        var cli_got: [64]u8 = undefined;
        var cli_got_len: usize = 0;

        for (0..40) |_| {
            pollBoth(&sw, &gw, &port_gw, &dev, &port_dev, now);
            now += 20;

            if (srv_tcp == null) srv_tcp = try gw.tcpAccept(http_listen);
            if (!sent_req and (try dev.tcpState(cli_tcp)) == .established) {
                _ = try dev.tcpSend(cli_tcp, "GET /health HTTP/1.1\r\n\r\n");
                sent_req = true;
            }
            if (srv_tcp) |sh| {
                if (!srv_replied) {
                    var req_buf: [64]u8 = undefined;
                    const n = try gw.tcpRecv(sh, &req_buf);
                    if (n > 0) {
                        _ = try gw.tcpSend(sh, "HTTP/1.1 200 OK\r\n\r\nOK");
                        srv_replied = true;
                    }
                }
            }
            const n = try dev.tcpRecv(cli_tcp, cli_got[cli_got_len..]);
            cli_got_len += n;
            if (cli_got_len >= 21) break;
        }

        try testing.expectEqualStrings("HTTP/1.1 200 OK\r\n\r\nOK", cli_got[0..cli_got_len]);
        try testing.expectEqual(@as(usize, 0), gw.pool.usedCount());
        try testing.expectEqual(@as(usize, 0), dev.pool.usedCount());
    }

    test "PalAdapter bridges ra8_net_pal C ABI contract cleanly" {
        const MockPal = struct {
            var mac: net.types.MacAddr = mac_a;
            var link: net.pal_adapter.PalLinkState = .up;
            var stored_len: u16 = 0;
            var stored_frame: [net.types.ethernet_frame_max]u8 = @splat(0);

            fn sendFrame(frame: [*]const u8, len: u16) u16 {
                if (len == 0 or len > net.types.ethernet_frame_max) return net.pal_adapter.pal_err_invalid_arg;
                @memcpy(stored_frame[0..len], frame[0..len]);
                stored_len = len;
                return net.pal_adapter.pal_err_ok;
            }

            fn recvFrame(out_buf: [*]u8, inout_len: *u16) u16 {
                if (inout_len.* < net.types.ethernet_frame_max) return net.pal_adapter.pal_err_invalid_arg;
                if (stored_len == 0) return net.pal_adapter.pal_err_no_data;
                @memcpy(out_buf[0..stored_len], stored_frame[0..stored_len]);
                inout_len.* = stored_len;
                stored_len = 0;
                return net.pal_adapter.pal_err_ok;
            }

            fn linkStatus(out_state: *net.pal_adapter.PalLinkState) u16 {
                out_state.* = link;
                return net.pal_adapter.pal_err_ok;
            }

            fn getMac(out_mac: *net.types.MacAddr) u16 {
                out_mac.* = mac;
                return net.pal_adapter.pal_err_ok;
            }
        };

        var adapter = net.pal_adapter.PalAdapter.init(.{
            .send_frame = MockPal.sendFrame,
            .recv_frame = MockPal.recvFrame,
            .link_status = MockPal.linkStatus,
            .get_mac_addr = MockPal.getMac,
        });
        const dev = adapter.linkDevice();
        try testing.expect(dev.linkUp());
        try testing.expect(dev.macAddr().eql(mac_a));

        var rx: [net.types.ethernet_frame_max]u8 = undefined;
        try testing.expectEqual(@as(?usize, null), try dev.recvFrame(&rx));

        var frame: [64]u8 = undefined;
        const flen = try net.eth_arp.buildArpRequestFrame(&frame, mac_a, ip_a, ip_b);
        try dev.sendFrame(frame[0..flen]);
        const got = (try dev.recvFrame(&rx)).?;
        try testing.expectEqual(flen, got);
        try testing.expectEqualSlices(u8, frame[0..flen], rx[0..got]);
    }
};
