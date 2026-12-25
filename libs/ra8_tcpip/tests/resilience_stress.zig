//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1735: Network memory-pool exhaustion, SYN-flood, cache-flood, and
//! malformed-packet resilience stress suite across all `ra8_tcpip` layers.

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_tcpip");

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
