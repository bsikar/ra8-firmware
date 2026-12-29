//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `ra8_tcpip`: first-party freestanding embedded
//! IPv4/IPv6/ARP/NDP/SLAAC/ICMP/UDP/DHCP/DNS/TCP(NewReno+CUBIC+SACK+PAWS)/
//! HTTP1.1/WebSocket/MQTT/mDNS/DNS-SD/SNTP stack plus unified pure-Zig
//! NetX-compatible runtime, `ra8_ipif`, and Ethernet/C6/netif drivers.

const stack_root = @import("ra8_tcpip_stack");

pub const types = stack_root.types;
pub const packet_pool = stack_root.packet_pool;
pub const checksum = stack_root.checksum;
pub const eth_arp = stack_root.eth_arp;
pub const ipv4 = stack_root.ipv4;
pub const ipv6 = stack_root.ipv6;
pub const icmp = stack_root.icmp;
pub const icmpv6_ndp = stack_root.icmpv6_ndp;
pub const udp = stack_root.udp;
pub const dhcp = stack_root.dhcp;
pub const dns = stack_root.dns;
pub const tcp_options = stack_root.tcp_options;
pub const tcp_cc = stack_root.tcp_cc;
pub const tcp_wire = stack_root.tcp_wire;
pub const tcp_tcb = stack_root.tcp_tcb;
pub const tcp = stack_root.tcp;
pub const stack = stack_root.stack;
pub const transport = stack_root.transport;
pub const http1 = stack_root.http1;
pub const http1_server = stack_root.http1_server;
pub const websocket = stack_root.websocket;
pub const mqtt = stack_root.mqtt;
pub const mdns_dnssd = stack_root.mdns_dnssd;
pub const sntp = stack_root.sntp;
pub const pal_adapter = stack_root.pal_adapter;
pub const virtual_net = stack_root.virtual_net;

pub const net = @import("net_types");

test {
    _ = stack_root;
}
