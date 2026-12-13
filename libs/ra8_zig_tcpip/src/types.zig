//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core freestanding network primitives: MAC/IPv4 addresses, endpoints,
//! network interface configuration, link-layer vtable, and stack error set.

const std = @import("std");

/// Standard Ethernet MTU and maximum frame size matching `ra8_net_pal`.
pub const ethernet_mtu: usize = 1500;
pub const ethernet_header_len: usize = 14;
pub const ethernet_frame_max: usize = 1518; // 14-byte hdr + 1500 payload + 4-byte FCS margin
pub const ipv4_header_min_len: usize = 20;
pub const tcp_header_min_len: usize = 20;
pub const udp_header_len: usize = 8;
pub const default_tcp_mss: u16 = @intCast(ethernet_mtu - ipv4_header_min_len - tcp_header_min_len);

/// Unified error set for all layers in `ra8_zig_tcpip`.
pub const Error = error{
    PoolExhausted,
    BufferTooSmall,
    MalformedPacket,
    BadChecksum,
    UnsupportedProtocol,
    FragmentedPacket,
    LinkDown,
    LinkError,
    WouldBlock,
    ArpPending,
    InvalidState,
    InvalidHandle,
    InvalidAddress,
    PortInUse,
    SocketLimitReached,
    ConnectionReset,
    ConnectionRefused,
    NotConnected,
    Timeout,
    MessageTooLarge,
    NameTooLong,
    CompressionLoop,
    NoAnswer,
    QueueFull,
};

/// 48-bit IEEE 802.3 MAC address.
pub const MacAddr = extern struct {
    bytes: [6]u8,

    pub const zero: MacAddr = .{ .bytes = .{ 0, 0, 0, 0, 0, 0 } };
    pub const broadcast: MacAddr = .{ .bytes = .{ 0xff, 0xff, 0xff, 0xff, 0xff, 0xff } };

    pub fn init(b: [6]u8) MacAddr {
        return .{ .bytes = b };
    }

    pub fn eql(self: MacAddr, other: MacAddr) bool {
        return std.mem.eql(u8, &self.bytes, &other.bytes);
    }

    pub fn isZero(self: MacAddr) bool {
        return self.eql(zero);
    }

    pub fn isBroadcast(self: MacAddr) bool {
        return self.eql(broadcast);
    }

    pub fn isMulticast(self: MacAddr) bool {
        return (self.bytes[0] & 0x01) != 0;
    }
};

/// 32-bit IPv4 address in network byte order (octets[0] is MSB).
pub const Ipv4Addr = extern struct {
    octets: [4]u8,

    pub const unspecified: Ipv4Addr = .{ .octets = .{ 0, 0, 0, 0 } };
    pub const broadcast: Ipv4Addr = .{ .octets = .{ 255, 255, 255, 255 } };
    pub const loopback: Ipv4Addr = .{ .octets = .{ 127, 0, 0, 1 } };

    pub fn init(a: u8, b: u8, c: u8, d: u8) Ipv4Addr {
        return .{ .octets = .{ a, b, c, d } };
    }

    pub fn fromBytes(b: [4]u8) Ipv4Addr {
        return .{ .octets = b };
    }

    pub fn fromU32(val: u32) Ipv4Addr {
        var out: [4]u8 = undefined;
        std.mem.writeInt(u32, &out, val, .big);
        return .{ .octets = out };
    }

    pub fn toU32(self: Ipv4Addr) u32 {
        return std.mem.readInt(u32, &self.octets, .big);
    }

    pub fn eql(self: Ipv4Addr, other: Ipv4Addr) bool {
        return std.mem.eql(u8, &self.octets, &other.octets);
    }

    pub fn isUnspecified(self: Ipv4Addr) bool {
        return self.eql(unspecified);
    }

    pub fn isBroadcast(self: Ipv4Addr) bool {
        return self.eql(broadcast);
    }

    pub fn isMulticast(self: Ipv4Addr) bool {
        return (self.octets[0] & 0xf0) == 0xe0;
    }

    pub fn isLoopback(self: Ipv4Addr) bool {
        return self.octets[0] == 127;
    }

    pub fn isSubnetBroadcast(self: Ipv4Addr, local: Ipv4Addr, mask: Ipv4Addr) bool {
        if (self.isBroadcast()) return true;
        const m = mask.toU32();
        if (m == 0 or m == 0xffff_ffff) return false;
        const sub_bcast = (local.toU32() & m) | (~m);
        return self.toU32() == sub_bcast;
    }

    pub fn inSameSubnet(self: Ipv4Addr, other: Ipv4Addr, mask: Ipv4Addr) bool {
        const m = mask.toU32();
        return (self.toU32() & m) == (other.toU32() & m);
    }

    /// Parse canonical dotted-quad IPv4 literal (no leading zeros, exact length).
    pub fn parse(text: []const u8) ?Ipv4Addr {
        var octets: [4]u8 = .{ 0, 0, 0, 0 };
        var idx: usize = 0;
        for (0..4) |part| {
            if (part > 0) {
                if (idx >= text.len or text[idx] != '.') return null;
                idx += 1;
            }
            if (idx >= text.len) return null;
            if (text[idx] < '0' or text[idx] > '9') return null;
            if (text[idx] == '0' and (idx + 1 < text.len) and text[idx + 1] >= '0' and text[idx + 1] <= '9') {
                return null;
            }
            var val: u32 = 0;
            var digits: usize = 0;
            while (idx < text.len and text[idx] >= '0' and text[idx] <= '9') : (idx += 1) {
                if (digits >= 3) return null;
                val = val * 10 + (text[idx] - '0');
                digits += 1;
            }
            if (val > 255) return null;
            octets[part] = @intCast(val);
        }
        if (idx != text.len) return null;
        return .{ .octets = octets };
    }
};

/// IPv4 address + transport port tuple.
pub const Endpoint = struct {
    ip: Ipv4Addr,
    port: u16,

    pub fn eql(self: Endpoint, other: Endpoint) bool {
        return self.ip.eql(other.ip) and self.port == other.port;
    }
};

/// Static or DHCP-assigned network interface configuration.
pub const NetConfig = struct {
    mac: MacAddr,
    ip: Ipv4Addr = Ipv4Addr.unspecified,
    subnet_mask: Ipv4Addr = Ipv4Addr.unspecified,
    gateway: Ipv4Addr = Ipv4Addr.unspecified,
    dns_server: Ipv4Addr = Ipv4Addr.unspecified,
    mtu: u16 = ethernet_mtu,

    /// Determine the next-hop IPv4 address for routing a packet to `dst`.
    /// Returns `null` if the destination is off-subnet and no gateway is configured.
    pub fn nextHop(self: NetConfig, dst: Ipv4Addr) ?Ipv4Addr {
        if (dst.isBroadcast() or dst.isSubnetBroadcast(self.ip, self.subnet_mask)) {
            return Ipv4Addr.broadcast;
        }
        if (self.ip.isUnspecified() or self.subnet_mask.isUnspecified()) {
            return dst;
        }
        if (dst.inSameSubnet(self.ip, self.subnet_mask)) {
            return dst;
        }
        if (self.gateway.isUnspecified()) {
            return null;
        }
        return self.gateway;
    }
};

/// Abstract Ethernet link-layer device interface.
/// Implemented by `PalAdapter` (wrapping `ra8_net_pal`) and host `VirtualLink`.
pub const LinkDevice = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        sendFrame: *const fn (ctx: *anyopaque, frame: []const u8) Error!void,
        recvFrame: *const fn (ctx: *anyopaque, out_buf: []u8) Error!?usize,
        linkUp: *const fn (ctx: *anyopaque) bool,
        macAddr: *const fn (ctx: *anyopaque) MacAddr,
    };

    pub fn sendFrame(self: LinkDevice, frame: []const u8) Error!void {
        return self.vtable.sendFrame(self.ctx, frame);
    }

    pub fn recvFrame(self: LinkDevice, out_buf: []u8) Error!?usize {
        return self.vtable.recvFrame(self.ctx, out_buf);
    }

    pub fn linkUp(self: LinkDevice) bool {
        return self.vtable.linkUp(self.ctx);
    }

    pub fn macAddr(self: LinkDevice) MacAddr {
        return self.vtable.macAddr(self.ctx);
    }
};

comptime {
    std.debug.assert(@sizeOf(MacAddr) == 6);
    std.debug.assert(@sizeOf(Ipv4Addr) == 4);
    std.debug.assert(default_tcp_mss == 1460);
}
