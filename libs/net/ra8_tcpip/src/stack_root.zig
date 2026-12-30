//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `ra8_tcpip`: first-party freestanding embedded
//! IPv4/IPv6/ARP/NDP/SLAAC/ICMP/UDP/DHCP/DNS/TCP(NewReno+CUBIC+SACK+PAWS)/
//! HTTP1.1/WebSocket/MQTT/mDNS/DNS-SD/SNTP stack. Zero heap allocation.

pub const types = @import("types.zig");
pub const packet_pool = @import("packet_pool.zig");
pub const checksum = @import("checksum.zig");
pub const eth_arp = @import("eth_arp.zig");
pub const ipv4 = @import("ipv4.zig");
pub const ipv6 = @import("ipv6.zig");
pub const icmp = @import("icmp.zig");
pub const icmpv6_ndp = @import("icmpv6_ndp.zig");
pub const udp = @import("udp.zig");
pub const dhcp = @import("dhcp.zig");
pub const dns = @import("dns.zig");
pub const tcp_options = @import("tcp_options.zig");
pub const tcp_cc = @import("tcp_cc.zig");
pub const tcp_wire = @import("tcp_wire.zig");
pub const tcp_tcb = @import("tcp_tcb.zig");
pub const tcp = @import("tcp.zig");
pub const stack = @import("stack.zig");
pub const transport = @import("transport.zig");
pub const http1 = @import("http1.zig");
pub const http1_server = @import("http1_server.zig");
pub const websocket = @import("websocket.zig");
pub const mqtt = @import("mqtt.zig");
pub const mdns_dnssd = @import("mdns_dnssd.zig");
pub const sntp = @import("sntp.zig");
pub const pal_adapter = @import("pal_adapter.zig");
pub const virtual_net = @import("virtual_net.zig");

comptime {
    _ = types;
    _ = packet_pool;
    _ = checksum;
    _ = eth_arp;
    _ = ipv4;
    _ = ipv6;
    _ = icmp;
    _ = icmpv6_ndp;
    _ = udp;
    _ = dhcp;
    _ = dns;
    _ = tcp_options;
    _ = tcp_cc;
    _ = tcp_wire;
    _ = tcp_tcb;
    _ = tcp;
    _ = stack;
    _ = transport;
    _ = http1;
    _ = http1_server;
    _ = websocket;
    _ = mqtt;
    _ = mdns_dnssd;
    _ = sntp;
    _ = pal_adapter;
    _ = virtual_net;
}

test {
    _ = packet_pool;
    _ = @import("udp_store.zig");
    _ = checksum;
    _ = eth_arp;
    _ = icmp;
    _ = dhcp;
    _ = virtual_net;
    _ = stack;
    _ = tcp_options;
    _ = tcp_cc;
    _ = tcp;
    _ = ipv6;
    _ = icmpv6_ndp;
    _ = dns;
    _ = transport;
    _ = http1;
    _ = http1_server;
    _ = websocket;
    _ = mqtt;
    _ = mdns_dnssd;
    _ = sntp;
    @import("std").testing.refAllDecls(fuzz_tests);
}

const stack_root_self = @This();

const fuzz_tests = struct {
    const std = @import("std");
    const net = stack_root_self;

    fn fuzzCorpusFramed(comptime n: usize, bytes: [n]u8) [4 + n]u8 {
        var out: [4 + n]u8 = undefined;
        std.mem.writeInt(u32, out[0..4], n, .little);
        @memcpy(out[4..], &bytes);
        return out;
    }

    fn fuzzCorpusAll(comptime seeds: []const []const u8) [seeds.len][]const u8 {
        var out: [seeds.len][]const u8 = undefined;
        for (seeds, &out) |seed, *slot| {
            const one = fuzzCorpusFramed(seed.len, seed[0..seed.len].*);
            slot.* = &one;
        }
        return out;
    }

    const testing = std.testing;

    const local_mac = net.types.MacAddr.init(.{ 0x02, 0x01, 0x02, 0x03, 0x04, 0x05 });
    const peer_mac = net.types.MacAddr.init(.{ 0x02, 0xaa, 0xbb, 0xcc, 0xdd, 0xee });
    const local_ip = net.types.Ipv4Addr.init(10, 0, 0, 10);
    const peer_ip = net.types.Ipv4Addr.init(10, 0, 0, 1);
    const mask = net.types.Ipv4Addr.init(255, 255, 255, 0);

    fn buildSeedArpRequest() [42]u8 {
        var buf: [42]u8 = undefined;
        const n = net.eth_arp.buildArpRequestFrame(&buf, peer_mac, peer_ip, local_ip) catch unreachable;
        std.debug.assert(n == 42);
        return buf;
    }

    fn buildSeedIcmpEcho() [46]u8 {
        var icmp_buf: [12]u8 = undefined;
        _ = net.icmp.encodeEcho(&icmp_buf, .echo_request, 1, 1, "ping") catch unreachable;
        var ip_buf: [32]u8 = undefined;
        _ = net.ipv4.encode(&ip_buf, peer_ip, local_ip, .icmp, 1, 64, &icmp_buf) catch unreachable;
        var frame: [46]u8 = undefined;
        _ = net.eth_arp.encodeEthFrame(&frame, .{
            .dst = local_mac,
            .src = peer_mac,
            .ethertype = .ipv4,
        }, &ip_buf) catch unreachable;
        return frame;
    }

    fn buildSeedTcpSyn() [58]u8 {
        var tcp_buf: [24]u8 = undefined;
        _ = net.tcp_wire.encode(&tcp_buf, peer_ip, local_ip, .{
            .src_port = 51000,
            .dst_port = 80,
            .seq_num = 1000,
            .ack_num = 0,
            .flags = net.tcp_wire.flag_syn,
            .window = 4096,
            .mss = 1460,
        }, &.{}) catch unreachable;
        var ip_buf: [44]u8 = undefined;
        _ = net.ipv4.encode(&ip_buf, peer_ip, local_ip, .tcp, 2, 64, &tcp_buf) catch unreachable;
        var frame: [58]u8 = undefined;
        _ = net.eth_arp.encodeEthFrame(&frame, .{
            .dst = local_mac,
            .src = peer_mac,
            .ethertype = .ipv4,
        }, &ip_buf) catch unreachable;
        return frame;
    }

    const seed_arp = buildSeedArpRequest();
    const seed_icmp = buildSeedIcmpEcho();
    const seed_tcp = buildSeedTcpSyn();
    const seed_dns_loop = [_]u8{ 0x12, 0x34, 0x81, 0x80, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0xc0, 0x0c, 0x00, 0x01, 0x00, 0x01 };

    const frame_seeds = [_][]const u8{
        &seed_arp,
        &seed_icmp,
        &seed_tcp,
        &seed_dns_loop,
    };

    /// Feed arbitrary bytes into every individual wire parser and into a live
    /// `Stack` with active UDP, DHCP, DNS, and TCP listeners; verify zero panics,
    /// valid outbound Ethernet frames, and zero `PacketPool` leaks.
    fn fuzzAllParsersAndStack(input: []const u8) !void {
        // 1. Direct stateless wire parsers.
        if (net.eth_arp.parseEth(input)) |eth| {
            _ = net.eth_arp.parseArp(eth.payload) catch {};
            if (net.ipv4.parse(eth.payload)) |ip| {
                _ = net.icmp.parse(ip.payload) catch {};
                _ = net.udp.parse(ip.header.src, ip.header.dst, ip.payload) catch {};
                _ = net.tcp_wire.parse(ip.header.src, ip.header.dst, ip.payload) catch {};
            } else |_| {}
        } else |_| {}

        _ = net.dhcp.parseMessage(input) catch {};

        var addrs: [4]net.types.Ipv4Addr = undefined;
        _ = net.dns.parseResponse(input, null, &addrs) catch {};
        var name_buf: [256]u8 = undefined;
        _ = net.dns.decodeName(input, 0, &name_buf) catch {};

        // 2. Live Stack injection with active sockets & services.
        var stk = net.stack.Stack.init(.{
            .mac = local_mac,
            .ip = local_ip,
            .subnet_mask = mask,
            .gateway = peer_ip,
            .dns_server = peer_ip,
        });
        _ = stk.udpBind(8000) catch {};
        _ = stk.tcpListen(80) catch {};
        _ = stk.dnsResolve("fuzz.example.com", 100) catch {};

        stk.injectFrame(input, 100);
        stk.tick(150);

        var tx_buf: [net.types.ethernet_frame_max]u8 = undefined;
        var tx_count: usize = 0;
        while (stk.popTxFrame(&tx_buf)) |n| {
            try testing.expect(n >= net.types.ethernet_header_len);
            try testing.expect(n <= net.types.ethernet_frame_max);
            // Every emitted frame must parse cleanly as Ethernet II.
            _ = try net.eth_arp.parseEth(tx_buf[0..n]);
            tx_count += 1;
            if (tx_count > 32) break;
        }

        stk.drainAllQueues();
        try testing.expectEqual(@as(usize, 0), stk.pool.usedCount());
    }

    fn mutate(rng: std.Random, seed: []const u8, buf: []u8) []const u8 {
        const base_len = @min(seed.len, buf.len);
        @memcpy(buf[0..base_len], seed[0..base_len]);
        var len = base_len;
        const ops = rng.intRangeAtMost(usize, 1, 6);
        for (0..ops) |_| {
            switch (rng.intRangeAtMost(u8, 0, 3)) {
                0 => {
                    if (len > 0) {
                        const pos = rng.uintLessThan(usize, len);
                        buf[pos] ^= @as(u8, 1) << rng.int(u3);
                    }
                },
                1 => {
                    if (len > 0) {
                        const pos = rng.uintLessThan(usize, len);
                        buf[pos] = rng.int(u8);
                    }
                },
                2 => {
                    len = rng.uintAtMost(usize, buf.len);
                    if (len > base_len) {
                        rng.bytes(buf[base_len..len]);
                    }
                },
                3 => {
                    if (len > 1) {
                        len = rng.uintLessThan(usize, len);
                    }
                },
                else => unreachable,
            }
        }
        return buf[0..len];
    }

    test "seeded PRNG mutation fuzzing over Ethernet/ARP/IPv4/ICMP/UDP/DHCP/DNS/TCP" {
        var prng = std.Random.DefaultPrng.init(0x5241_3846_5731_3632);
        const rng = prng.random();
        var buf: [600]u8 = undefined;

        for (frame_seeds) |seed| {
            for (0..2_500) |_| {
                const mutated = mutate(rng, seed, &buf);
                try fuzzAllParsersAndStack(mutated);
            }
        }

        // Pure random byte streams of varying lengths.
        for (0..4_000) |_| {
            const len = rng.uintAtMost(usize, buf.len);
            rng.bytes(buf[0..len]);
            try fuzzAllParsersAndStack(buf[0..len]);
        }
    }

    test "fuzz: arbitrary frames and payloads preserve parser and stack invariants" {
        const one = struct {
            fn one(_: void, smith: *testing.Smith) anyerror!void {
                var buf: [net.types.ethernet_frame_max + 8]u8 = undefined;
                const input = buf[0..smith.slice(&buf)];
                try fuzzAllParsersAndStack(input);
            }
        }.one;
        const seeds = comptime fuzzCorpusAll(&frame_seeds);
        try testing.fuzz({}, one, .{ .corpus = &seeds });
    }

    test "adversarial HTTP/1.1, WebSocket, SNTP, and ICMPv6 NDP hardening" {
        // 1. HTTP/1.1 chunked trailer state machine consumes full trailers and rejects bare LF.
        var dec = net.http1.ChunkedDecoder{};
        const wire_trailers = "5\r\nhello\r\n0\r\nX-One: 1\r\nX-Two: 2\r\n\r\n";
        var out_body: [32]u8 = undefined;
        const step = try dec.decode(wire_trailers, &out_body);
        try testing.expect(step.done);
        try testing.expectEqual(wire_trailers.len, step.consumed);
        try testing.expectEqualSlices(u8, "hello", out_body[0..step.written]);

        var dec_bad = net.http1.ChunkedDecoder{};
        try testing.expectError(error.MalformedPacket, dec_bad.decode("0\r\nX-Bad: 1\n\r\n", &out_body));

        // 2. HTTP/1.1 URL / formatRequest CRLF & whitespace injection blocked.
        try testing.expectError(error.InvalidAddress, net.http1.parseUrl("http://example.test/a\r\nX-Evil: 1"));
        try testing.expectError(error.InvalidAddress, net.http1.parseUrl("http://example.test/bad path"));
        var req_buf: [256]u8 = undefined;
        try testing.expectError(error.MalformedPacket, net.http1.formatRequest(&req_buf, .{
            .scheme = .http,
            .host = "example.test\r\nX-Evil: 1",
            .port = 80,
            .path = "/",
        }, .{ .url = "http://example.test/" }));

        // 3. HTTP/1.1 Connection: close takes precedence & TE+CL disables keep-alive.
        const hdr_close = "HTTP/1.1 200 OK\r\nConnection: close, keep-alive\r\nContent-Length: 0\r\n\r\n";
        const parsed_close = (try net.http1.parseResponseHead(hdr_close)).?;
        try testing.expect(!parsed_close.keep_alive);
        const hdr_smuggle = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Length: 5\r\n\r\n";
        const parsed_smuggle = (try net.http1.parseResponseHead(hdr_smuggle)).?;
        try testing.expect(parsed_smuggle.chunked);
        try testing.expect(parsed_smuggle.content_length == null);
        try testing.expect(!parsed_smuggle.keep_alive);

        // 4. WebSocket non-minimal lengths, strict status/version, and CRLF rejection.
        var ws_out: [64]u8 = undefined;
        const nonmin_126 = [_]u8{ 0x82, 126, 0x00, 0x10 }; // 16 encoded in 16-bit extended length
        try testing.expectError(error.MalformedPacket, net.websocket.decodeFrame(&nonmin_126, false, &ws_out));
        const nonmin_127 = [_]u8{ 0x82, 127, 0, 0, 0, 0, 0, 0, 0x01, 0x00 }; // 256 encoded in 64-bit length
        try testing.expectError(error.MalformedPacket, net.websocket.decodeFrame(&nonmin_127, false, &ws_out));
        const bad_1010 = "HTTP/1.1 1010 Bogus\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n\r\n";
        try testing.expectError(error.InvalidState, net.websocket.validateServerHandshake(bad_1010, "dGhlIHNhbXBsZSBub25jZQ=="));
        var hs_buf: [256]u8 = undefined;
        try testing.expectError(error.MalformedPacket, net.websocket.buildClientHandshake(&hs_buf, "example.test", "/ws\r\nX-Inject: 1", "dGhlIHNhbXBsZSBub25jZQ==", null));
        try testing.expectError(error.MalformedPacket, net.websocket.buildServerHandshake(&hs_buf, "dGhlIHNhbXBsZSBub25jZQ==", "chat\r\nX-Inject: 1"));

        // 5. SNTP extreme timestamp clamping + broadcast mode ignores stale pending_t1_ms.
        const clamped = net.sntp.computeOffsetAndDelay(std.math.minInt(i64), std.math.maxInt(i64), std.math.maxInt(i64), std.math.minInt(i64));
        try testing.expectEqual(std.math.maxInt(i64), clamped.offset_ms);
        var sntp_cli = net.sntp.SntpClient{};
        var bcast_buf: [48]u8 = undefined;
        const srv_unix_ms: i64 = 1_780_000_005_000;
        const bcast_pkt = net.sntp.Packet{
            .leap = 0,
            .version = 4,
            .mode = net.sntp.mode_broadcast,
            .stratum = 2,
            .tx_ts = net.sntp.NtpTimestamp.fromUnixMs(srv_unix_ms),
        };
        _ = try bcast_pkt.encode(&bcast_buf);
        const sample = try sntp_cli.handleResponse(&bcast_buf, srv_unix_ms - 5_000);
        try testing.expectEqual(@as(i64, 0), sample.delay_ms);
        try testing.expect(@abs(sample.offset_ms - 5_000) <= 2);

        // 6. ICMPv6 NDP rejects multicast MAC poisoning, link-local/invalid SLAAC prefixes, and zero-lifetime RDNSS.
        var ncache = net.icmpv6_ndp.NeighborCache{};
        const peer6 = try net.ipv6.Ipv6Addr.parse("2001:db8::1");
        ncache.insertOrUpdate(peer6, net.types.MacAddr.init(.{ 0x01, 0x00, 0x5e, 0x00, 0x00, 0x01 }), false, std.math.maxInt(u64) - 5);
        try testing.expect(ncache.lookup(peer6, std.math.maxInt(u64) - 5) == null);
        ncache.insertOrUpdate(peer6, net.types.MacAddr.init(.{ 0x02, 0x00, 0x5e, 0x00, 0x00, 0x02 }), false, std.math.maxInt(u64) - 5);
        try testing.expect(ncache.lookup(peer6, std.math.maxInt(u64) - 5) != null);

        var slaac = net.icmpv6_ndp.SlaacState.init(net.types.MacAddr.init(.{ 0x02, 0x00, 0x5e, 0x00, 0x00, 0x10 }));
        var reply_buf: [128]u8 = undefined;
        const router_ll = try net.ipv6.Ipv6Addr.parse("fe80::1");
        const dst_all = net.ipv6.Ipv6Addr.all_nodes_link_local;
        // Build Router Advertisement with link-local fe80::/64 prefix option (32B) + zero-lifetime RDNSS option (24B).
        var ra_pkt: [16 + 32 + 24]u8 = @splat(0);
        ra_pkt[0] = net.icmpv6_ndp.type_router_advertisement;
        ra_pkt[4] = 64; // cur hop limit
        std.mem.writeInt(u16, ra_pkt[6..8], 600, .big); // router lifetime
        // Prefix Info option (type=3, len=4*8=32) with fe80::/64
        ra_pkt[16] = 3;
        ra_pkt[17] = 4;
        ra_pkt[18] = 64;
        ra_pkt[19] = 0xc0; // on-link + autonomous
        std.mem.writeInt(u32, ra_pkt[20..24], 3600, .big);
        std.mem.writeInt(u32, ra_pkt[24..28], 1800, .big);
        ra_pkt[32] = 0xfe;
        ra_pkt[33] = 0x80;
        // RDNSS option (type=25, len=3*8=24) with lifetime=0
        ra_pkt[48] = 25;
        ra_pkt[49] = 3;
        std.mem.writeInt(u32, ra_pkt[52..56], 0, .big); // lifetime == 0 -> must be ignored
        const dns6 = try net.ipv6.Ipv6Addr.parse("2001:db8::53");
        @memcpy(ra_pkt[56..72], &dns6.bytes);
        const csum = net.checksum.pseudoHeaderChecksumV6(router_ll.bytes, dst_all.bytes, net.ipv6.next_icmpv6, &ra_pkt);
        std.mem.writeInt(u16, ra_pkt[2..4], csum, .big);
        _ = try slaac.handleIcmpv6(router_ll, dst_all, icmpv6_ndp.ndp_hop_limit, &ra_pkt, &reply_buf, 100);
        try testing.expect(slaac.global_addr == null);
        try testing.expect(slaac.rdnss_server == null);
    }
};

test "Stack drops IPv6 frames when ipv6_enabled is false and does not populate neighbor cache before validation" {
    const std_mod = @import("std");
    const t = std_mod.testing;
    var s = stack.Stack.init(.{
        .mac = types.MacAddr.init(.{ 0x02, 0xaa, 0xbb, 0xcc, 0xdd, 0x01 }),
        .ip = types.Ipv4Addr.init(192, 168, 1, 10),
    });
    // ipv6_enabled defaults to false.
    const attacker_mac = types.MacAddr.init(.{ 0x02, 0x11, 0x22, 0x33, 0x44, 0x55 });
    const src_ip = try ipv6.Ipv6Addr.parse("fe80::99");
    const dst_ip = ipv6.Ipv6Addr.all_nodes_link_local;
    var ra_icmp: [16]u8 = @splat(0);
    ra_icmp[0] = icmpv6_ndp.type_router_advertisement;
    std_mod.mem.writeInt(u16, ra_icmp[6..8], 1800, .big);
    const csum = checksum.pseudoHeaderChecksumV6(src_ip.bytes, dst_ip.bytes, ipv6.next_icmpv6, &ra_icmp);
    std_mod.mem.writeInt(u16, ra_icmp[2..4], csum, .big);

    var v6_pkt: [128]u8 = undefined;
    const v6_len = try ipv6.encode(&v6_pkt, .{
        .next_header = ipv6.next_icmpv6,
        .hop_limit = 255,
        .src = src_ip,
        .dst = dst_ip,
    }, &ra_icmp);
    var frame: [256]u8 = undefined;
    const frame_len = try eth_arp.encodeEthFrame(&frame, .{ .dst = dst_ip.multicastMac(), .src = attacker_mac, .ethertype = .ipv6 }, v6_pkt[0..v6_len]);

    s.injectFrame(frame[0..frame_len], 100);
    try t.expectEqual(@as(u64, 0), s.stats.ipv6_rx);
    try t.expect(s.slaac.default_router == null);
    try t.expect(s.slaac.neighbors.lookup(src_ip, 100) == null);

    // Now enable IPv6 and inject an off-link (hop_limit=64) RA: must be rejected and NOT poison neighbor cache.
    s.enableIpv6();
    const bad_v6_len = try ipv6.encode(&v6_pkt, .{
        .next_header = ipv6.next_icmpv6,
        .hop_limit = 64,
        .src = src_ip,
        .dst = dst_ip,
    }, &ra_icmp);
    const bad_frame_len = try eth_arp.encodeEthFrame(&frame, .{ .dst = dst_ip.multicastMac(), .src = attacker_mac, .ethertype = .ipv6 }, v6_pkt[0..bad_v6_len]);
    s.injectFrame(frame[0..bad_frame_len], 200);
    try t.expectEqual(@as(u64, 1), s.stats.ipv6_rx);
    try t.expect(s.slaac.default_router == null);
    try t.expect(s.slaac.neighbors.lookup(src_ip, 200) == null);
}
