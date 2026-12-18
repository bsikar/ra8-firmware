//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `ra8_tcpip`: first-party freestanding embedded
//! IPv4/ARP/ICMP/UDP/DHCP/DNS/TCP stack replacing NetX Duo. Zero heap alloc.

pub const types = @import("types.zig");
pub const packet_pool = @import("packet_pool.zig");
pub const checksum = @import("checksum.zig");
pub const eth_arp = @import("eth_arp.zig");
pub const ipv4 = @import("ipv4.zig");
pub const icmp = @import("icmp.zig");
pub const udp = @import("udp.zig");
pub const dhcp = @import("dhcp.zig");
pub const dns = @import("dns.zig");
pub const tcp_wire = @import("tcp_wire.zig");
pub const tcp = @import("tcp.zig");
pub const stack = @import("stack.zig");
pub const pal_adapter = @import("pal_adapter.zig");
pub const virtual_net = @import("virtual_net.zig");

comptime {
    _ = types;
    _ = packet_pool;
    _ = checksum;
    _ = eth_arp;
    _ = ipv4;
    _ = icmp;
    _ = udp;
    _ = dhcp;
    _ = dns;
    _ = tcp_wire;
    _ = tcp;
    _ = stack;
    _ = pal_adapter;
    _ = virtual_net;
}

// --- tests ---

test {
    _ = packet_pool;
    _ = tcp;
}
