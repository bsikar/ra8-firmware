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
    _ = websocket;
    _ = mqtt;
    _ = mdns_dnssd;
    _ = sntp;
    _ = pal_adapter;
    _ = virtual_net;
}

// --- tests ---

test {
    _ = packet_pool;
    _ = tcp_options;
    _ = tcp_cc;
    _ = tcp;
    _ = ipv6;
    _ = icmpv6_ndp;
    _ = dns;
    _ = transport;
    _ = http1;
    _ = websocket;
    _ = mqtt;
    _ = mdns_dnssd;
    _ = sntp;
}
