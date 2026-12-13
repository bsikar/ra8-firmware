//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `ra8_zig_tcpip`: first-party freestanding embedded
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

pub const Error = types.Error;
pub const MacAddr = types.MacAddr;
pub const Ipv4Addr = types.Ipv4Addr;
pub const Endpoint = types.Endpoint;
pub const NetConfig = types.NetConfig;
pub const LinkDevice = types.LinkDevice;
pub const PacketPool = packet_pool.PacketPool;
pub const DefaultPacketPool = packet_pool.DefaultPacketPool;
pub const Stack = stack.Stack;
pub const PalAdapter = pal_adapter.PalAdapter;
pub const VirtualSwitch = virtual_net.VirtualSwitch;
pub const VirtualPort = virtual_net.VirtualPort;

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
