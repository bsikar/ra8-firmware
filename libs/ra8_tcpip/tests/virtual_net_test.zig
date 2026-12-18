//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host virtual-network integration tests over `VirtualSwitch`:
//! - Two-node ARP discovery, ICMP ping/pong RTT, and UDP exchange
//! - Full TCP echo server/client (`threadx_netx_tcp_echo` equivalent) on clean
//!   and lossy/reordering virtual links
//! - End-to-end DHCP DORA -> DNS resolution -> TCP connect & echo flow
//! - `PalAdapter` C ABI bridge verification against a mock `ra8_net_pal`

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_tcpip");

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

        fn sendFrame(frame: [*]const u8, len: u16) callconv(.c) u16 {
            if (len == 0 or len > net.types.ethernet_frame_max) return net.pal_adapter.pal_err_invalid_arg;
            @memcpy(stored_frame[0..len], frame[0..len]);
            stored_len = len;
            return net.pal_adapter.pal_err_ok;
        }

        fn recvFrame(out_buf: [*]u8, inout_len: *u16) callconv(.c) u16 {
            if (inout_len.* < net.types.ethernet_frame_max) return net.pal_adapter.pal_err_invalid_arg;
            if (stored_len == 0) return net.pal_adapter.pal_err_no_data;
            @memcpy(out_buf[0..stored_len], stored_frame[0..stored_len]);
            inout_len.* = stored_len;
            stored_len = 0;
            return net.pal_adapter.pal_err_ok;
        }

        fn linkStatus(out_state: *net.pal_adapter.PalLinkState) callconv(.c) u16 {
            out_state.* = link;
            return net.pal_adapter.pal_err_ok;
        }

        fn getMac(out_mac: *net.types.MacAddr) callconv(.c) u16 {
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
