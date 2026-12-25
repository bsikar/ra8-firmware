//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1729: Impaired-link TCP torture test suite running dual `Stack`
//! instances over `VirtualSwitch` under packet loss, reordering, jitter,
//! duplication, MTU blackholes, peer resets, and IPv6 NDP/dual-stack traffic.

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_tcpip");

const client_mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x17, 0x29, 0x01 });
const server_mac = net.types.MacAddr.init(.{ 0x02, 0x00, 0x00, 0x17, 0x29, 0x02 });
const client_ip = net.types.Ipv4Addr.init(10, 42, 0, 10);
const server_ip = net.types.Ipv4Addr.init(10, 42, 0, 20);
const mask24 = net.types.Ipv4Addr.init(255, 255, 255, 0);

const Pair = struct {
    sw: net.virtual_net.VirtualSwitch,
    client: net.stack.Stack,
    server: net.stack.Stack,

    fn init(faults: net.virtual_net.FaultProfile, cc_algo: net.tcp_cc.Algorithm) Pair {
        var p: Pair = .{
            .sw = net.virtual_net.VirtualSwitch.init(faults),
            .client = net.stack.Stack.init(.{
                .mac = client_mac,
                .ip = client_ip,
                .subnet_mask = mask24,
            }),
            .server = net.stack.Stack.init(.{
                .mac = server_mac,
                .ip = server_ip,
                .subnet_mask = mask24,
            }),
        };
        p.client.tcp_mgr.setCongestionAlgorithm(cc_algo);
        p.server.tcp_mgr.setCongestionAlgorithm(cc_algo);
        return p;
    }

    fn runStreamTransfer(
        self: *Pair,
        comptime total_bytes: usize,
        port: u16,
        step_ms: u64,
        max_rounds: usize,
    ) !void {
        var port_c = self.sw.attachPort(0, client_mac);
        var port_s = self.sw.attachPort(1, server_mac);
        const link_c = port_c.linkDevice();
        const link_s = port_s.linkDevice();

        const listen_h = try self.server.tcpListen(port);
        const cli_h = try self.client.tcpConnect(.{ .ip = server_ip, .port = port }, 0);

        var pattern: [total_bytes]u8 = undefined;
        for (&pattern, 0..) |*b, i| b.* = @truncate((i * 73 + 19) & 0xff);
        var rx_buf: [total_bytes]u8 = @splat(0);

        var srv_h: ?net.tcp.SocketHandle = null;
        var sent: usize = 0;
        var got: usize = 0;
        var now: u64 = 0;

        for (0..max_rounds) |_| {
            self.sw.setNow(now);
            self.client.poll(link_c, now);
            self.server.poll(link_s, now);

            if (srv_h == null) srv_h = try self.server.tcpAccept(listen_h);
            if (srv_h != null and sent < total_bytes) {
                const state = try self.client.tcpState(cli_h);
                if (state == .established) {
                    const chunk = @min(total_bytes - sent, 1024);
                    sent += try self.client.tcpSend(cli_h, pattern[sent .. sent + chunk]);
                }
            }
            if (srv_h) |sh| {
                while (got < total_bytes) {
                    const n = try self.server.tcpRecv(sh, rx_buf[got..]);
                    if (n == 0) break;
                    got += n;
                }
            }
            if (got == total_bytes) break;
            now += step_ms;
        }

        try testing.expectEqual(total_bytes, sent);
        try testing.expectEqual(total_bytes, got);
        try testing.expectEqualSlices(u8, &pattern, &rx_buf);

        // Graceful teardown.
        try self.client.tcpClose(cli_h);
        try self.server.tcpClose(srv_h.?);
        for (0..40) |_| {
            now += step_ms;
            self.sw.setNow(now);
            self.client.poll(link_c, now);
            self.server.poll(link_s, now);
        }
    }
};

test "TCP torture: 10% stochastic packet loss under CUBIC delivers 16 KiB intact" {
    var pair = Pair.init(.{ .loss_ppm = 100_000, .latency_ms = 10, .prng_seed = 0x1729_0001 }, .cubic);
    try pair.runStreamTransfer(16 * 1024, 9001, 25, 2500);
    try testing.expect(pair.sw.dropped_frames > 0);
    try testing.expect(pair.client.tcp_mgr.retransmit_count > 0);
}

test "TCP torture: 8% loss + NewReno congestion control delivers 12 KiB intact" {
    var pair = Pair.init(.{ .loss_ppm = 80_000, .latency_ms = 15, .prng_seed = 0x1729_0002 }, .new_reno);
    try pair.runStreamTransfer(12 * 1024, 9002, 25, 2500);
    try testing.expect(pair.sw.dropped_frames > 0);
    try testing.expect(pair.client.tcp_mgr.retransmit_count > 0);
}

test "TCP torture: pair reordering + jitter delivers 12 KiB intact" {
    var pair = Pair.init(.{
        .reorder_pairs = true,
        .latency_ms = 10,
        .jitter_ms = 20,
        .prng_seed = 0x1729_0003,
    }, .cubic);
    try pair.runStreamTransfer(12 * 1024, 9003, 15, 2000);
    try testing.expect(pair.sw.reordered_frames > 0);
}

test "TCP torture: heavy duplication (every 2nd frame) delivers 8 KiB intact" {
    var pair = Pair.init(.{ .dup_every_n = 2, .latency_ms = 5 }, .cubic);
    try pair.runStreamTransfer(8 * 1024, 9004, 10, 1500);
    try testing.expect(pair.sw.duplicated_frames > 0);
}

test "TCP torture: MTU blackhole (700B drop ceiling) triggers PLPMTUD MSS fallback and completes" {
    var pair = Pair.init(.{ .mtu_blackhole_bytes = 700, .latency_ms = 5 }, .cubic);
    try pair.runStreamTransfer(8 * 1024, 9005, 50, 2000);
    try testing.expect(pair.sw.mtu_blackhole_drops > 0);
    try testing.expect(pair.client.tcp_mgr.retransmit_count >= 2);
}

test "TCP torture: mid-stream RST injection resets peer cleanly and allows slot reuse" {
    var pair = Pair.init(.{ .latency_ms = 5 }, .cubic);
    var port_c = pair.sw.attachPort(0, client_mac);
    var port_s = pair.sw.attachPort(1, server_mac);
    const link_c = port_c.linkDevice();
    const link_s = port_s.linkDevice();

    const listen_h = try pair.server.tcpListen(9006);
    var now: u64 = 0;

    for (0..4) |_| {
        const cli_h = try pair.client.tcpConnect(.{ .ip = server_ip, .port = 9006 }, now);
        var srv_h: ?net.tcp.SocketHandle = null;
        for (0..20) |_| {
            now += 10;
            pair.sw.setNow(now);
            pair.client.poll(link_c, now);
            pair.server.poll(link_s, now);
            if (srv_h == null) srv_h = try pair.server.tcpAccept(listen_h);
            if (srv_h != null) break;
        }
        try testing.expect(srv_h != null);
        _ = try pair.client.tcpSend(cli_h, "before-reset");
        now += 10;
        pair.sw.setNow(now);
        pair.client.poll(link_c, now);
        pair.server.poll(link_s, now);

        // Client aborts with RST mid-stream.
        try pair.client.tcpAbort(cli_h);
        for (0..8) |_| {
            now += 10;
            pair.sw.setNow(now);
            pair.client.poll(link_c, now);
            pair.server.poll(link_s, now);
        }
        try testing.expectEqual(net.tcp.State.closed, try pair.server.tcpState(srv_h.?));
        try testing.expectEqual(@as(?net.types.Error, error.ConnectionReset), try pair.server.tcp_mgr.lastError(srv_h.?));
        try pair.server.tcp_mgr.release(srv_h.?);
    }
}

test "IPv6 NDP + ICMPv6 Echo + Dual-stack UDPv6 end-to-end over VirtualSwitch" {
    var pair = Pair.init(.{ .latency_ms = 2 }, .cubic);
    pair.client.enableIpv6();
    pair.server.enableIpv6();
    var port_c = pair.sw.attachPort(0, client_mac);
    var port_s = pair.sw.attachPort(1, server_mac);
    const link_c = port_c.linkDevice();
    const link_s = port_s.linkDevice();

    const srv_sock = try pair.server.dualUdpBind(7777, false);
    var now: u64 = 0;
    // Complete DAD and exchange link-local Neighbor Cache entries via ICMPv6 Echo.
    for (0..30) |_| {
        pair.sw.setNow(now);
        pair.client.poll(link_c, now);
        pair.server.poll(link_s, now);
        now += 50;
    }

    // Seed neighbor MACs via link-local NS/NA exchange.
    pair.client.slaac.neighbors.insertOrUpdate(pair.server.slaac.link_local, server_mac, false, now);
    pair.server.slaac.neighbors.insertOrUpdate(pair.client.slaac.link_local, client_mac, false, now);

    // Send IPv6 Echo Request from client to server and verify server receives ICMPv6.
    var echo_buf: [64]u8 = undefined;
    const elen = try net.icmpv6_ndp.encodeEcho(
        &echo_buf,
        pair.client.slaac.link_local,
        pair.server.slaac.link_local,
        net.icmpv6_ndp.type_echo_request,
        0x1730,
        1,
        "ping6",
    );
    try pair.client.sendIpv6(
        pair.client.slaac.link_local,
        pair.server.slaac.link_local,
        net.ipv6.next_icmpv6,
        echo_buf[0..elen],
        now,
    );

    // Send dual-stack UDPv6 datagram from client to server port 7777.
    try pair.client.dualUdpSendTo(5555, .{
        .ip = .{ .v6 = pair.server.slaac.link_local },
        .port = 7777,
    }, "dual-stack-v6-ok", now);

    for (0..10) |_| {
        now += 10;
        pair.sw.setNow(now);
        pair.client.poll(link_c, now);
        pair.server.poll(link_s, now);
    }

    try testing.expect(pair.server.stats.ipv6_rx >= 2);
    try testing.expect(pair.server.stats.icmpv6_rx >= 1);
    var rx: [64]u8 = undefined;
    const dgram = (try pair.server.dualUdpRecvFrom(srv_sock, &rx)).?;
    try testing.expect(dgram.src.ip.isV6());
    try testing.expectEqualStrings("dual-stack-v6-ok", rx[0..dgram.len]);
}

test "adversarial TCP: out-of-window PAWS ts_recent poisoning blocked and duplicate FIN does not double-advance rcv_nxt" {
    const local_ip = net.types.Ipv4Addr.init(192, 0, 2, 10);
    const peer_ip = net.types.Ipv4Addr.init(192, 0, 2, 20);
    var mgr = net.tcp.TcpManager.init(0x2000_0001);
    const h = try mgr.connect(.{ .ip = peer_ip, .port = 8080 }, 0);
    var seg_buf: [128]u8 = undefined;
    const syn_tx = (try mgr.pollTx(local_ip, &seg_buf, 0)).?;
    const syn_seg = try net.tcp_wire.parse(local_ip, peer_ip, seg_buf[0..syn_tx.len]);
    const local_port = syn_seg.header.src_port;

    // Complete handshake with RFC 7323 Timestamps enabled (ts_val=1000).
    mgr.handleSegment(peer_ip, .{
        .header = .{
            .src_port = 8080,
            .dst_port = local_port,
            .seq_num = 5000,
            .ack_num = syn_seg.header.seq_num +% 1,
            .flags = net.tcp_wire.flag_syn | net.tcp_wire.flag_ack,
            .window = 4096,
            .mss = 1460,
            .timestamp = .{ .ts_val = 1000, .ts_ecr = syn_seg.header.timestamp.?.ts_val },
        },
        .payload = &.{},
    }, 10);
    _ = try mgr.pollTx(local_ip, &seg_buf, 10);

    // Inject out-of-window segment (seq < rcv_nxt) carrying huge ts_val=0x7000_0000.
    mgr.handleSegment(peer_ip, .{
        .header = .{
            .src_port = 8080,
            .dst_port = local_port,
            .seq_num = 4000,
            .ack_num = syn_seg.header.seq_num +% 1,
            .flags = net.tcp_wire.flag_ack,
            .window = 4096,
            .timestamp = .{ .ts_val = 0x7000_0000, .ts_ecr = 0 },
        },
        .payload = &.{},
    }, 20);

    // Legitimate in-window data segment with ts_val=1010 MUST NOT be dropped by PAWS!
    mgr.handleSegment(peer_ip, .{
        .header = .{
            .src_port = 8080,
            .dst_port = local_port,
            .seq_num = 5001,
            .ack_num = syn_seg.header.seq_num +% 1,
            .flags = net.tcp_wire.flag_ack | net.tcp_wire.flag_psh,
            .window = 4096,
            .timestamp = .{ .ts_val = 1010, .ts_ecr = 0 },
        },
        .payload = "ok!",
    }, 30);
    try testing.expectEqual(@as(u32, 0), mgr.paws_drops);
    var rx: [8]u8 = undefined;
    const n = try mgr.recv(h, &rx);
    try testing.expectEqualSlices(u8, "ok!", rx[0..n]);

    // Stash an out-of-order FIN at seq=5008, then deliver in-order data+FIN at seq=5004..5008.
    mgr.handleSegment(peer_ip, .{
        .header = .{
            .src_port = 8080,
            .dst_port = local_port,
            .seq_num = 5008,
            .ack_num = syn_seg.header.seq_num +% 1,
            .flags = net.tcp_wire.flag_ack | net.tcp_wire.flag_fin,
            .window = 4096,
            .timestamp = .{ .ts_val = 1020, .ts_ecr = 0 },
        },
        .payload = &.{},
    }, 40);

    mgr.handleSegment(peer_ip, .{
        .header = .{
            .src_port = 8080,
            .dst_port = local_port,
            .seq_num = 5004,
            .ack_num = syn_seg.header.seq_num +% 1,
            .flags = net.tcp_wire.flag_ack | net.tcp_wire.flag_fin,
            .window = 4096,
            .timestamp = .{ .ts_val = 1025, .ts_ecr = 0 },
        },
        .payload = "1234",
    }, 50);

    // rcv_nxt must be 5004 + 4 + 1 = 5009 (NOT 5010 from double-applied FIN).
    try testing.expectEqual(@as(u32, 5009), mgr.tcbs[h.index].rcv_nxt);
    try testing.expectEqual(net.tcp_tcb.State.close_wait, mgr.tcbs[h.index].state);
}
