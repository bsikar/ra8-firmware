// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `ra8_tcpip` (RA8FW-1712):
//! exercises Ethernet, ARP, IPv4, ICMP, UDP, TCP wire/state machine,
//! DHCP, DNS name & response parsing, and live `Stack.onRxFrame` ingress
//! (including HTTP/1.1-shaped TCP stream segments).

const std = @import("std");
const net = @import("ra8_tcpip");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 2048;
const local_mac = net.types.MacAddr.init(.{ 0x02, 0x01, 0x02, 0x03, 0x04, 0x05 });
const local_ip = net.types.Ipv4Addr.init(10, 0, 0, 10);
const peer_ip = net.types.Ipv4Addr.init(10, 0, 0, 1);
const net_mask = net.types.Ipv4Addr.init(255, 255, 255, 0);

var s_in_buf: [max_input]u8 = undefined;
var s_stack: net.stack.Stack = undefined;
var s_stack_ready: bool = false;
var s_now_ms: u64 = 1000;

fn ensureStack() void {
    if (s_stack_ready) return;
    s_stack = net.stack.Stack.init(.{
        .mac = local_mac,
        .ip = local_ip,
        .subnet_mask = net_mask,
        .gateway = peer_ip,
        .dns_server = peer_ip,
    });
    _ = s_stack.udpBind(53053) catch {};
    _ = s_stack.udpBind(68) catch {};
    if (s_stack.tcpListen(80)) |_| {} else |_| {}
    s_stack_ready = true;
}

fn fuzzLayerParsers(data: []const u8) void {
    if (net.eth_arp.parseEth(data)) |eth| {
        switch (eth.header.ethertype) {
            .arp => _ = net.eth_arp.parseArp(eth.payload) catch {},
            .ipv4 => {
                if (net.ipv4.parse(eth.payload)) |ip| {
                    _ = net.icmp.parse(ip.payload) catch {};
                    _ = net.udp.parse(ip.header.src, ip.header.dst, ip.payload) catch {};
                    _ = net.tcp_wire.parse(ip.header.src, ip.header.dst, ip.payload) catch {};
                } else |_| {}
            },
            else => {},
        }
    } else |_| {}

    _ = net.eth_arp.parseArp(data) catch {};
    _ = net.ipv4.parse(data) catch {};
    _ = net.icmp.parse(data) catch {};
    _ = net.udp.parse(peer_ip, local_ip, data) catch {};
    _ = net.tcp_wire.parse(peer_ip, local_ip, data) catch {};
}

fn fuzzAppProtocols(data: []const u8) void {
    _ = net.dhcp.parseMessage(data) catch {};

    var name_buf: [net.dns.max_name_len]u8 = undefined;
    _ = net.dns.decodeName(data, 0, &name_buf) catch {};
    if (data.len > net.dns.header_len) {
        _ = net.dns.decodeName(data, net.dns.header_len, &name_buf) catch {};
    }
    const query_id: u16 = if (data.len >= 2)
        std.mem.readInt(u16, data[0..2], .big)
    else
        0x1234;
    var addrs: [4]net.types.Ipv4Addr = undefined;
    _ = net.dns.parseResponse(data, query_id, &addrs) catch {};
}

fn fuzzStackIngress(data: []const u8) void {
    ensureStack();
    s_now_ms +%= 10;
    s_stack.injectFrame(data, s_now_ms);
    var drain_tx: [1518]u8 = undefined;
    var drained: usize = 0;
    while (drained < 4) : (drained += 1) {
        const n = s_stack.popTxFrame(&drain_tx) orelse break;
        std.mem.doNotOptimizeAway(n);
    }
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    fuzzLayerParsers(data);
    fuzzAppProtocols(data);
    fuzzStackIngress(data);
}

// --- tests ---

test "ra8_tcpip corpus seeds replay safely across all protocol layers" {
    for (fuzz_corpus.ra8_tcpip) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x5443_5049_5000_1712);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.ra8_tcpip) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..24) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: ra8_tcpip ethernet/arp/ip/icmp/udp/tcp/dhcp/dns stack" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.ra8_tcpip);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
