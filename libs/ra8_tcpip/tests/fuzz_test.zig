//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Packet-fuzzing suite covering Ethernet, ARP, IPv4, ICMP, UDP, DHCP, DNS,
//! and TCP parsers plus full live `Stack` state-machine injection.
//!
//! Two drivers share the same invariant checker:
//! 1. Deterministic seeded PRNG mutation rounds that run on every `zig build test`.
//! 2. Zig 0.17 `std.testing.fuzz` harnesses for coverage-guided fuzzing (`--fuzz`).

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_tcpip");
const fuzz_corpus = @import("fuzz_corpus.zig");

comptime {
    _ = fuzz_corpus;
}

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
    var stack = net.stack.Stack.init(.{
        .mac = local_mac,
        .ip = local_ip,
        .subnet_mask = mask,
        .gateway = peer_ip,
        .dns_server = peer_ip,
    });
    _ = stack.udpBind(8000) catch {};
    _ = stack.tcpListen(80) catch {};
    _ = stack.dnsResolve("fuzz.example.com", 100) catch {};

    stack.injectFrame(input, 100);
    stack.tick(150);

    var tx_buf: [net.types.ethernet_frame_max]u8 = undefined;
    var tx_count: usize = 0;
    while (stack.popTxFrame(&tx_buf)) |n| {
        try testing.expect(n >= net.types.ethernet_header_len);
        try testing.expect(n <= net.types.ethernet_frame_max);
        // Every emitted frame must parse cleanly as Ethernet II.
        _ = try net.eth_arp.parseEth(tx_buf[0..n]);
        tx_count += 1;
        if (tx_count > 32) break;
    }

    stack.drainAllQueues();
    try testing.expectEqual(@as(usize, 0), stack.pool.usedCount());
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
    const seeds = comptime fuzz_corpus.all(&frame_seeds);
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}
