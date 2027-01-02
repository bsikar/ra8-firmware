//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `ra8_tcpip` runtime types, link-driver contracts, and high-level
//! `PacketPool` / `IpStack` / `TcpSocket` / `UdpSocket` / `DhcpClient` / `IcmpClient` facade.

const std = @import("std");
const fw_wifi = @import("fw_wifi");

pub const rtos = @import("rtos_sync.zig");
pub const net_pool = @import("net_pool.zig");
pub const net_ip = @import("net_ip.zig");
pub const net_sock = @import("net_sock.zig");
pub const ether_common = @import("eth_driver_common.zig");
pub const ipif = @import("ipif_core.zig");
pub const ipif_wifi = @import("ra8_ipif_wifi.zig");
pub const driver_c6 = @import("eth_driver_c6.zig");
pub const driver_ra8_eth = @import("eth_driver_ra8.zig");
pub const driver_netif = @import("eth_driver_netif.zig");
pub const glue_c6 = @import("eth_driver_netif_glue_c6.zig");
pub const glue_net_pal = @import("eth_driver_netif_glue_net_pal.zig");

pub const NetError = error{
    NoPacket,
    InvalidArg,
    InvalidSize,
    NotEnabled,
    NotBound,
    NotConnected,
    WindowOverflow,
    Timeout,
    Failed,
    Busy,
    NoMemory,
};

pub const wait_forever: usize = std.math.maxInt(usize);
pub const no_wait: usize = 0;

pub const IpStatus = packed struct(u32) {
    initialized: bool = false,
    address_resolved: bool = false,
    link_enabled: bool = false,
    arp_enabled: bool = false,
    udp_enabled: bool = false,
    tcp_enabled: bool = false,
    _reserved: u26 = 0,

    pub fn satisfies(self: IpStatus, needed: IpStatus) bool {
        const cur_bits: u32 = @bitCast(self);
        const need_bits: u32 = @bitCast(needed);
        return (cur_bits & need_bits) == need_bits;
    }
};

pub const LinkCommand = enum(u8) {
    initialize,
    uninitialize,
    enable,
    disable,
    send_ipv4,
    send_broadcast,
    send_arp,
    send_arp_response,
    send_rarp,
    multicast_join,
    multicast_leave,
    interface_attach,
    interface_detach,
    set_physical_address,
    deferred_rx,
    get_status,
};

pub const AddressInfo = struct {
    ip: u32 = 0,
    mask: u32 = 0,
};

pub const PeerEndpoint = struct {
    ip: u32 = 0,
    port: u16 = 0,
};

pub const IpConfig = struct {
    name: []const u8 = "ip",
    ip_address: u32 = 0,
    subnet_mask: u32 = 0,
    pool: *PacketPool,
    driver: LinkDriverFn,
    worker_stack: ?[]u8 = null,
    worker_priority: u32 = 4,
};

pub const TcpSocketConfig = struct {
    name: []const u8 = "tcp",
    recv_window: usize = 4096,
    ttl: u8 = 64,
};

pub const UdpSocketConfig = struct {
    name: []const u8 = "udp",
    queue_max: usize = 4,
    ttl: u8 = 64,
};

pub const Packet = struct {
    pool_owner: ?*PacketPool = null,
    queue_next: ?*Packet = null,
    next: ?*Packet = null,
    last: ?*Packet = null,
    prepend_ptr: ?[*]u8 = null,
    append_ptr: ?[*]u8 = null,
    data_start: ?[*]u8 = null,
    data_end: ?[*]u8 = null,
    length: usize = 0,
    iface: ?*NetInterface = null,

    pub fn len(self: *const Packet) usize {
        return self.length;
    }

    pub fn append(self: *Packet, data: []const u8) NetError!void {
        return packetAppend(self, data);
    }

    pub fn extractOffset(self: *const Packet, offset: usize, dst: []u8) NetError!usize {
        return net_pool.extractOffset(self, offset, dst);
    }

    pub fn retrieve(self: *const Packet, dst: []u8) NetError!usize {
        return net_pool.retrieve(self, dst);
    }

    pub fn release(self: *Packet) NetError!void {
        return packetRelease(self);
    }

    pub fn transmitRelease(self: *Packet) NetError!void {
        return packetTransmitRelease(self);
    }
};

pub const PacketPool = struct {
    magic: u32 = 0,
    name: []const u8 = "",
    available: usize = 0,
    total: usize = 0,
    payload_size: usize = 0,
    start: ?[*]u8 = null,
    size: usize = 0,
    available_list: ?*Packet = null,

    pub fn init(self: *PacketPool, name: []const u8, payload_size: usize, memory: []u8) NetError!void {
        return net_pool.init(self, name, payload_size, memory);
    }

    pub fn deinit(self: *PacketPool) NetError!void {
        return net_pool.deinit(self);
    }

    pub fn allocate(self: *PacketPool) NetError!*Packet {
        return packetAllocate(self);
    }
};

pub const NetInterface = struct {
    mac: [6]u8 = @splat(0),
    mtu: usize = 1500,
    address_mapping_needed: bool = true,
    link_up: bool = false,
};

pub const IpStack = struct {
    default_pool: ?*PacketPool = null,
    interfaces: [2]NetInterface = @splat(.{}),

    pub fn init(self: *IpStack, cfg: IpConfig) NetError!void {
        return net_ip.init(self, cfg);
    }

    pub fn deinit(self: *IpStack) NetError!void {
        return net_ip.deinit(self);
    }

    pub fn getAddress(self: *const IpStack) NetError!AddressInfo {
        return net_ip.getAddress(self);
    }

    pub fn setGateway(self: *IpStack, gw: u32) NetError!void {
        return net_ip.setGateway(self, gw);
    }

    pub fn getGateway(self: *const IpStack) NetError!u32 {
        return net_ip.getGateway(self);
    }

    pub fn setMac(self: *IpStack, iface_idx: usize, mac: [6]u8) NetError!void {
        return net_ip.setMac(self, iface_idx, mac);
    }

    pub fn waitStatus(self: *const IpStack, needed: IpStatus, wait_ticks: usize) NetError!IpStatus {
        return net_ip.waitStatus(self, needed, wait_ticks);
    }

    pub fn enableArp(self: *IpStack, cache_bytes: usize) NetError!void {
        return net_ip.enableArp(self, cache_bytes);
    }

    pub fn enableUdp(self: *IpStack) NetError!void {
        return net_ip.enableUdp(self);
    }

    pub fn enableTcp(self: *IpStack) NetError!void {
        return net_ip.enableTcp(self);
    }

    pub fn enableIcmp(self: *IpStack) NetError!void {
        return net_ip.enableIcmp(self);
    }

    pub fn ping(self: *IpStack, target_ip: u32, payload: []const u8, wait_ticks: usize) NetError!?*Packet {
        return net_ip.ping(self, target_ip, payload, wait_ticks);
    }
};

pub const LinkRequest = struct {
    command: LinkCommand = .initialize,
    ip: ?*IpStack = null,
    packet: ?*Packet = null,
    iface: ?*NetInterface = null,
    dst_mac: [6]u8 = @splat(0),
    link_up_out: ?*bool = null,
    ok: bool = false,
};

pub const LinkDriverFn = *const fn (*LinkRequest) void;

pub const TcpSocket = struct {
    magic: u32 = 0,

    pub fn init(self: *TcpSocket, ip: *IpStack, cfg: TcpSocketConfig) NetError!void {
        return net_sock.tcpInit(self, ip, cfg);
    }

    pub fn deinit(self: *TcpSocket) NetError!void {
        return net_sock.tcpDeinit(self);
    }

    pub fn bindClient(self: *TcpSocket, port: u16) NetError!void {
        return net_sock.tcpBindClient(self, port);
    }

    pub fn connect(self: *TcpSocket, server_ip: u32, server_port: u16, wait_ticks: usize) NetError!void {
        return net_sock.tcpConnect(self, server_ip, server_port, wait_ticks);
    }

    pub fn listen(self: *TcpSocket, ip: *IpStack, port: u16, backlog: u32) NetError!void {
        return net_sock.tcpListen(self, ip, port, backlog);
    }

    pub fn accept(self: *TcpSocket, wait_ticks: usize) NetError!void {
        return net_sock.tcpAccept(self, wait_ticks);
    }

    pub fn unaccept(self: *TcpSocket) NetError!void {
        return net_sock.tcpUnaccept(self);
    }

    pub fn relisten(self: *TcpSocket, port: u16) NetError!void {
        return net_sock.tcpRelisten(self, port);
    }

    pub fn send(self: *TcpSocket, pkt: *Packet, wait_ticks: usize) NetError!void {
        return net_sock.tcpSend(self, pkt, wait_ticks);
    }

    pub fn sendOwned(self: *TcpSocket, pkt_ptr: *?*Packet, wait_ticks: usize) NetError!void {
        return net_sock.tcpSendOwned(self, pkt_ptr, wait_ticks);
    }

    pub fn receive(self: *TcpSocket, wait_ticks: usize) NetError!*Packet {
        return net_sock.tcpReceive(self, wait_ticks);
    }

    pub fn disconnect(self: *TcpSocket, wait_ticks: usize) NetError!void {
        return net_sock.tcpDisconnect(self, wait_ticks);
    }

    pub fn peerInfo(self: *const TcpSocket) NetError!PeerEndpoint {
        return net_sock.tcpPeerInfo(self);
    }
};

pub const UdpSocket = struct {
    magic: u32 = 0,

    pub fn init(self: *UdpSocket, ip: *IpStack, cfg: UdpSocketConfig) NetError!void {
        return net_sock.udpInit(self, ip, cfg);
    }

    pub fn deinit(self: *UdpSocket) NetError!void {
        return net_sock.udpDeinit(self);
    }
};

pub const DhcpClient = struct {
    magic: u32 = 0,

    pub fn init(self: *DhcpClient, ip: *IpStack, name: []const u8) NetError!void {
        return net_ip.dhcpInit(self, ip, name);
    }

    pub fn start(self: *DhcpClient) NetError!void {
        return net_ip.dhcpStart(self);
    }

    pub fn stop(self: *DhcpClient) NetError!void {
        return net_ip.dhcpStop(self);
    }

    pub fn deinit(self: *DhcpClient) NetError!void {
        return net_ip.dhcpDeinit(self);
    }

    pub fn serverAddress(self: *const DhcpClient) NetError!u32 {
        return net_ip.dhcpServerAddress(self);
    }
};

pub const IcmpClient = struct {
    pub fn ping(ip: *IpStack, target_ip: u32, payload: []const u8, wait_ticks: usize) NetError!?*Packet {
        return net_ip.ping(ip, target_ip, payload, wait_ticks);
    }
};

pub const NetifBackendOps = struct {
    open: ?*const fn (?[*]const u8) u16 = null,
    close: ?*const fn () void = null,
    link_up: ?*const fn () bool = null,
    mtu: u16 = 0,
};

pub const ra8_ipif_name_max: usize = 32;
pub const ra8_ipif_pkt_payload_min: u32 = 1520;

pub const Ra8IpifCfg = struct {
    name: ?[*:0]const u8 = null,
    driver: ?LinkDriverFn = null,
    pool_mem: ?[*]u8 = null,
    pool_bytes: u32 = 0,
    pkt_payload: u32 = 0,
    ip_stack: ?[*]u8 = null,
    ip_stack_bytes: u32 = 0,
    ip_prio: u32 = 0,
    arp_cache: ?*anyopaque = null,
    arp_bytes: u32 = 0,
    ip_address: u32 = 0,
    ip_netmask: u32 = 0,
    enable_tcp: bool = false,
    disable_udp: bool = false,
    dhcp_wait_ms: u32 = 0,
};

pub const Ra8Ipif = struct {
    pool: PacketPool = .{},
    ip: IpStack = .{},
    dhcp: DhcpClient = .{},
    pool_name: [ra8_ipif_name_max]u8 = @splat(0),
    ip_name: [ra8_ipif_name_max]u8 = @splat(0),
    dhcp_name: [ra8_ipif_name_max]u8 = @splat(0),
    dhcp_wait_ms: u32 = 0,
    up: bool = false,
    dhcp_started: bool = false,
};

pub const Ra8IpifWifi = struct {
    ipif: ?*Ra8Ipif = null,
    cfg: ?*const Ra8IpifCfg = null,
    link: ?*anyopaque = null,
};

/// Optional test hooks allowing isolated driver unit tests without link-time symbol overrides.
pub const Hooks = struct {
    packet_allocate: ?*const fn (*PacketPool) NetError!*Packet = null,
    packet_append: ?*const fn (*Packet, []const u8) NetError!void = null,
    packet_release: ?*const fn (*Packet) NetError!void = null,
    packet_transmit_release: ?*const fn (*Packet) NetError!void = null,
    ip_deferred_receive: ?*const fn (?*IpStack, *Packet) void = null,
    arp_deferred_receive: ?*const fn (?*IpStack, *Packet) void = null,
    rarp_deferred_receive: ?*const fn (?*IpStack, *Packet) void = null,
};

var active_hooks: Hooks = .{};

pub fn setHooks(h: Hooks) void {
    active_hooks = h;
}

pub fn resetHooks() void {
    active_hooks = .{};
}

pub fn ipCreatedCount() usize {
    return net_ip.ip_created_count;
}

pub fn packetAllocate(pool: *PacketPool) NetError!*Packet {
    if (active_hooks.packet_allocate) |f| return f(pool);
    return net_pool.allocate(pool);
}

pub fn packetAppend(pkt: *Packet, data: []const u8) NetError!void {
    if (active_hooks.packet_append) |f| return f(pkt, data);
    return net_pool.append(pkt, data);
}

pub fn packetRelease(pkt: *Packet) NetError!void {
    if (active_hooks.packet_release) |f| return f(pkt);
    return net_pool.release(pkt);
}

pub fn packetReleaseOwned(pkt_ptr: *?*Packet) void {
    if (pkt_ptr.*) |pkt| {
        pkt_ptr.* = null;
        packetRelease(pkt) catch {};
    }
}

pub fn packetTransmitRelease(pkt: *Packet) NetError!void {
    if (active_hooks.packet_transmit_release) |f| return f(pkt);
    return net_pool.transmitRelease(pkt);
}

pub fn deliverIpFrame(ip: ?*IpStack, pkt: *Packet) void {
    if (active_hooks.ip_deferred_receive) |f| return f(ip, pkt);
    net_ip.deliverIpFrame(ip, pkt);
}

pub fn deliverArpFrame(ip: ?*IpStack, pkt: *Packet) void {
    if (active_hooks.arp_deferred_receive) |f| return f(ip, pkt);
    net_ip.deliverArpFrame(ip, pkt);
}

pub fn deliverRarpFrame(ip: ?*IpStack, pkt: *Packet) void {
    if (active_hooks.rarp_deferred_receive) |f| return f(ip, pkt);
    net_ip.deliverRarpFrame(ip, pkt);
}

// Link drivers
pub const eth_driver_c6 = driver_c6.ethDriverC6;
pub fn eth_driver_c6_bind(link: ?*anyopaque) void {
    driver_c6.bind(@ptrCast(@alignCast(link)));
}
pub const eth_driver_c6_set_mac = driver_c6.setMac;
pub const eth_driver_c6_rx = driver_c6.onRx;

pub const eth_driver_ra8 = driver_ra8_eth.ethDriverRa8;
pub const eth_driver_ra8_set_mac = driver_ra8_eth.setMac;

pub const eth_driver_netif = driver_netif.ethDriverNetif;
pub const eth_driver_netif_bind = driver_netif.bind;
pub const eth_driver_netif_set_mac = driver_netif.setMac;
pub const eth_driver_netif_c6_ops = glue_c6.c6Ops;
pub const eth_driver_netif_net_pal_ops = glue_net_pal.netPalOps;

// Interface bring-up helpers
pub const ra8_ipif_up = ipif.ra8_ipif_up;
pub fn ra8_ipif_dhcp(ipif_ptr: ?*Ra8Ipif, out: ?*anyopaque) u16 {
    return ipif.ra8_ipif_dhcp(ipif_ptr, @ptrCast(@alignCast(out)));
}
pub const ra8_ipif_down = ipif.ra8_ipif_down;
pub fn ra8_ipif_wifi_bind(ip_ctx: ?*anyopaque, mac_opt: ?*const fw_wifi.Mac, out_opt: ?*fw_wifi.Lease) u16 {
    return ipif_wifi.ra8_ipif_wifi_bind(ip_ctx, mac_opt, out_opt);
}

test {
    _ = net_pool;
    _ = net_ip;
    _ = net_sock;
    _ = driver_netif;
    _ = driver_ra8_eth;
}
