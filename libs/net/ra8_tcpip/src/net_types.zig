//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI-compatible NetX Duo control-block layouts, constants, shared ThreadX
//! bindings (re-exported from `tx_types`), and pure-Zig runtime/driver facade.

const tx = @import("tx_types");
const fw_wifi = @import("fw_wifi");

pub const net_pool = @import("net_pool.zig");
pub const net_ip = @import("net_ip.zig");
pub const net_sock = @import("net_sock.zig");
pub const ether_common = @import("nx_ether_common.zig");
pub const ipif = @import("ipif_core.zig");
pub const ipif_wifi = @import("ra8_ipif_wifi.zig");
pub const driver_c6 = @import("nx_ether_driver_c6.zig");
pub const driver_ra8_eth = @import("nx_ether_driver_ra8_eth.zig");
pub const driver_netif = @import("nx_ether_driver_netif.zig");
pub const glue_c6 = @import("nx_ether_driver_netif_glue_c6.zig");
pub const glue_net_pal = @import("nx_ether_driver_netif_glue_net_pal.zig");

pub const NX_SUCCESS: u32 = 0x00;
pub const NX_NO_PACKET: u32 = 0x01;
pub const NX_PTR_ERROR: u32 = 0x07;
pub const NX_SIZE_ERROR: u32 = 0x09;
pub const NX_CALLER_ERROR: u32 = 0x11;
pub const NX_NOT_ENABLED: u32 = 0x14;
pub const NX_NOT_BOUND: u32 = 0x24;
pub const NX_NOT_CONNECTED: u32 = 0x38;
pub const NX_WINDOW_OVERFLOW: u32 = 0x39;
pub const NX_NOT_SUCCESSFUL: u32 = 0x43;

pub const NX_TRUE: u32 = 1;
pub const NX_FALSE: u32 = 0;
pub const NX_WAIT_FOREVER: usize = 0xFFFF_FFFF;
pub const NX_NO_WAIT: usize = 0;

pub const NX_IP_INITIALIZE_DONE: usize = 0x0001;
pub const NX_IP_ADDRESS_RESOLVED: usize = 0x0004;
pub const NX_IP_LINK_ENABLED: usize = 0x0008;
pub const NX_IP_ARP_ENABLED: usize = 0x0010;
pub const NX_IP_UDP_ENABLED: usize = 0x0020;
pub const NX_IP_TCP_ENABLED: usize = 0x0040;

pub const NX_LINK_INITIALIZE: u32 = 1;
pub const NX_LINK_UNINITIALIZE: u32 = 2;
pub const NX_LINK_ENABLE: u32 = 3;
pub const NX_LINK_DISABLE: u32 = 4;
pub const NX_LINK_PACKET_SEND: u32 = 5;
pub const NX_LINK_PACKET_BROADCAST: u32 = 6;
pub const NX_LINK_ARP_SEND: u32 = 7;
pub const NX_LINK_ARP_RESPONSE_SEND: u32 = 8;
pub const NX_LINK_RARP_SEND: u32 = 9;
pub const NX_LINK_INTERFACE_ATTACH: u32 = 12;
pub const NX_LINK_INTERFACE_DETACH: u32 = 13;
pub const NX_LINK_SET_PHYSICAL_ADDRESS: u32 = 14;
pub const NX_LINK_GET_STATUS: u32 = 16;

pub const NX_POOL_ID: usize = 0x5041_434B;
pub const NX_TCP_ID: usize = 0x5443_5020;
pub const NX_UDP_ID: usize = 0x5544_5020;
pub const NX_DHCP_ID: usize = 0x4448_4350;

pub const NxPacket = extern struct {
    nx_packet_pool_owner: ?*NxPacketPool = null,
    nx_packet_queue_next: ?*NxPacket = null,
    nx_packet_next: ?*NxPacket = null,
    nx_packet_last: ?*NxPacket = null,
    nx_packet_prepend_ptr: ?[*]u8 = null,
    nx_packet_append_ptr: ?[*]u8 = null,
    nx_packet_data_start: ?[*]u8 = null,
    nx_packet_data_end: ?[*]u8 = null,
    _nx_packet_hdr_pad: usize = 0,
    nx_packet_length: usize = 0,
    nx_packet_address: extern union {
        nx_packet_interface_ptr: ?*NxInterface,
        _align: usize,
    } = .{ ._align = 0 },
    _nx_packet_tail: [4]usize = @splat(0),
};

pub const NxPacketPool = extern struct {
    nx_packet_pool_id: usize = 0,
    nx_packet_pool_name: ?[*:0]u8 = null,
    nx_packet_pool_available: usize = 0,
    nx_packet_pool_total: usize = 0,
    nx_packet_pool_payload_size: usize = 0,
    nx_packet_pool_start: ?[*]u8 = null,
    nx_packet_pool_size: usize = 0,
    nx_packet_pool_available_list: ?*NxPacket = null,
    _nx_packet_pool_pad: [7]usize = @splat(0),
};

pub const NxInterface = extern struct {
    nx_interface_physical_address_msw: usize = 0,
    nx_interface_physical_address_lsw: usize = 0,
    nx_interface_ip_mtu_size: usize = 1500,
    nx_interface_address_mapping_needed: u32 = 1,
    nx_interface_link_up: u32 = 0,
    _nx_interface_pad: [3]usize = @splat(0),
};

pub const NxIp = extern struct {
    nx_ip_default_packet_pool: ?*NxPacketPool = null,
    nx_ip_interface: [2]NxInterface = @splat(.{}),
    _nx_ip_reserved: [if (@sizeOf(usize) == 4) (3796 - @sizeOf(usize) - 2 * @sizeOf(NxInterface)) else 3700]u8 = @splat(0),
};

pub const NxIpDriver = extern struct {
    nx_ip_driver_command: u32 = 0,
    nx_ip_driver_ptr: ?*NxIp = null,
    nx_ip_driver_packet: ?*NxPacket = null,
    nx_ip_driver_interface: ?*NxInterface = null,
    nx_ip_driver_physical_address_msw: usize = 0,
    nx_ip_driver_physical_address_lsw: usize = 0,
    nx_ip_driver_return_ptr: ?*usize = null,
    nx_ip_driver_status: u32 = 0,
};

pub const NxTcpSocket = extern struct {
    nx_tcp_socket_id: usize = 0,
    _nx_tcp_socket_reserved: [if (@sizeOf(usize) == 4) (316 - @sizeOf(usize)) else 512]u8 = @splat(0),
};

pub const NxUdpSocket = extern struct {
    nx_udp_socket_id: usize = 0,
    _nx_udp_socket_reserved: [256]u8 = @splat(0),
};

pub const NxDhcp = extern struct {
    nx_dhcp_id: usize = 0,
    _nx_dhcp_reserved: [if (@sizeOf(usize) == 4) (8020 - @sizeOf(usize)) else 8192]u8 = @splat(0),
};

comptime {
    if (@sizeOf(usize) == 4) {
        if (@sizeOf(NxPacket) != 60) @compileError("NxPacket 32-bit size != 60");
        if (@offsetOf(NxPacket, "nx_packet_length") != 36) @compileError("nx_packet_length offset != 36");
        if (@sizeOf(NxPacketPool) != 60) @compileError("NxPacketPool 32-bit size != 60");
        if (@sizeOf(NxIp) != 3796) @compileError("NxIp 32-bit size != 3796");
        if (@sizeOf(NxTcpSocket) != 316) @compileError("NxTcpSocket 32-bit size != 316");
        if (@sizeOf(NxDhcp) != 8020) @compileError("NxDhcp 32-bit size != 8020");
    }
}

pub const NX_IP_NORMAL: usize = 0;
pub const NX_FRAGMENT_OKAY: usize = 0;
pub const NX_RECEIVE_PACKET: u32 = 2;

pub const NX_LINK_MULTICAST_JOIN: u32 = 10;
pub const NX_LINK_MULTICAST_LEAVE: u32 = 11;
pub const NX_LINK_DEFERRED_PROCESSING: u32 = 15;

// Single canonical ThreadX ABI types/constants/externs from `tx_types`
pub const ULONG = tx.ULONG;
pub const UINT = tx.UINT;
pub const CHAR = tx.CHAR;
pub const TX_SUCCESS = tx.TX_SUCCESS;
pub const TX_INHERIT = tx.TX_INHERIT;
pub const TX_NO_TIME_SLICE = tx.TX_NO_TIME_SLICE;
pub const TX_AUTO_START = tx.TX_AUTO_START;
pub const TX_WAIT_FOREVER = tx.TX_WAIT_FOREVER;
pub const TxTimerInternal = tx.TxTimerInternal;
pub const TxThread = tx.TxThread;
pub const TxMutex = tx.TxMutex;

pub const _tx_thread_create = tx._tx_thread_create;
pub const _txe_thread_create = tx._txe_thread_create;
pub const _tx_thread_terminate = tx._tx_thread_terminate;
pub const _tx_thread_delete = tx._tx_thread_delete;
pub const _tx_thread_sleep = tx._tx_thread_sleep;
pub const _tx_mutex_create = tx._tx_mutex_create;
pub const _txe_mutex_create = tx._txe_mutex_create;
pub const _tx_mutex_delete = tx._tx_mutex_delete;
pub const _tx_mutex_get = tx._tx_mutex_get;
pub const _tx_mutex_put = tx._tx_mutex_put;
pub const _tx_initialize_kernel_enter = tx._tx_initialize_kernel_enter;

pub const NxNetifBackendOps = extern struct {
    open: ?*const fn (?[*]const u8) callconv(.c) u16 = null,
    close: ?*const fn () callconv(.c) void = null,
    link_up: ?*const fn () callconv(.c) bool = null,
    mtu: u16 = 0,
};

pub const k_ra8_ipif_name_max: usize = 32;
pub const k_ra8_ipif_pkt_payload_min: u32 = 1520;

pub const Ra8IpifCfg = extern struct {
    name: ?[*:0]const u8 = null,
    driver: ?*const fn (?*NxIpDriver) callconv(.c) void = null,
    pool_mem: ?*anyopaque = null,
    pool_bytes: u32 = 0,
    pkt_payload: u32 = 0,
    ip_stack: ?*anyopaque = null,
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

pub const Ra8Ipif = extern struct {
    pool: NxPacketPool = .{},
    ip: NxIp = .{},
    dhcp: NxDhcp = .{},
    pool_name: [k_ra8_ipif_name_max]CHAR = @splat(0),
    ip_name: [k_ra8_ipif_name_max]CHAR = @splat(0),
    dhcp_name: [k_ra8_ipif_name_max]CHAR = @splat(0),
    dhcp_wait_ms: u32 = 0,
    up: bool = false,
    dhcp_started: bool = false,
};

pub const Ra8IpifWifi = extern struct {
    ipif: ?*Ra8Ipif = null,
    cfg: ?*const Ra8IpifCfg = null,
    link: ?*anyopaque = null,
};

/// Optional test hooks allowing isolated driver unit tests without C symbol overrides.
pub const Hooks = struct {
    packet_allocate: ?*const fn (?*NxPacketPool, ?*?*NxPacket, u32, usize) callconv(.c) u32 = null,
    packet_data_append: ?*const fn (?*NxPacket, ?*anyopaque, usize, ?*NxPacketPool, usize) callconv(.c) u32 = null,
    packet_release: ?*const fn (?*NxPacket) callconv(.c) u32 = null,
    packet_transmit_release: ?*const fn (?*NxPacket) callconv(.c) u32 = null,
    ip_deferred_receive: ?*const fn (?*NxIp, ?*NxPacket) callconv(.c) void = null,
    arp_deferred_receive: ?*const fn (?*NxIp, ?*NxPacket) callconv(.c) void = null,
    rarp_deferred_receive: ?*const fn (?*NxIp, ?*NxPacket) callconv(.c) void = null,
};

var active_hooks: Hooks = .{};

pub fn setHooks(h: Hooks) void {
    active_hooks = h;
}

pub fn resetHooks() void {
    active_hooks = .{};
}

pub fn ipCreatedCount() ULONG {
    return net_ip.ip_created_count;
}

// Pure-Zig runtime bindings (zero `extern fn nx_*`)
pub const nx_system_initialize = net_ip.nx_system_initialize;
pub const _nx_system_initialize = net_ip._nx_system_initialize;
pub const _nx_packet_pool_create = net_pool._nx_packet_pool_create;
pub const _nxe_packet_pool_create = net_pool._nxe_packet_pool_create;
pub const nx_packet_pool_delete = net_pool.nx_packet_pool_delete;
pub const _nxe_packet_pool_delete = net_pool._nxe_packet_pool_delete;

pub fn nx_packet_allocate(
    pool_ptr: ?*NxPacketPool,
    packet_ptr: ?*?*NxPacket,
    packet_type: u32,
    wait_option: usize,
) callconv(.c) u32 {
    if (active_hooks.packet_allocate) |f| return f(pool_ptr, packet_ptr, packet_type, wait_option);
    return net_pool.nx_packet_allocate(pool_ptr, packet_ptr, packet_type, wait_option);
}

pub const _nxe_packet_allocate = net_pool._nxe_packet_allocate;

pub fn nx_packet_data_append(
    packet_ptr: ?*NxPacket,
    data_start: ?*anyopaque,
    data_size: usize,
    pool_ptr: ?*NxPacketPool,
    wait_option: usize,
) callconv(.c) u32 {
    if (active_hooks.packet_data_append) |f| return f(packet_ptr, data_start, data_size, pool_ptr, wait_option);
    return net_pool.nx_packet_data_append(packet_ptr, data_start, data_size, pool_ptr, wait_option);
}

pub const _nxe_packet_data_append = net_pool._nxe_packet_data_append;
pub const nx_packet_data_extract_offset = net_pool.nx_packet_data_extract_offset;
pub const nx_packet_data_retrieve = net_pool.nx_packet_data_retrieve;
pub const nx_packet_length_get = net_pool.nx_packet_length_get;

pub fn nx_packet_release(packet_ptr: ?*NxPacket) callconv(.c) u32 {
    if (active_hooks.packet_release) |f| return f(packet_ptr);
    return net_pool.nx_packet_release(packet_ptr);
}

pub const _nxe_packet_release = net_pool._nxe_packet_release;

pub fn nx_packet_transmit_release(packet_ptr: ?*NxPacket) callconv(.c) u32 {
    if (active_hooks.packet_transmit_release) |f| return f(packet_ptr);
    return net_pool.nx_packet_transmit_release(packet_ptr);
}

pub const _nxe_packet_transmit_release = net_pool._nxe_packet_transmit_release;

pub const _nx_ip_create = net_ip._nx_ip_create;
pub const _nxe_ip_create = net_ip._nxe_ip_create;
pub const nx_ip_delete = net_ip.nx_ip_delete;
pub const nx_ip_address_get = net_ip.nx_ip_address_get;
pub const nx_ip_gateway_address_set = net_ip.nx_ip_gateway_address_set;
pub const _nxe_ip_gateway_address_set = net_ip._nxe_ip_gateway_address_set;
pub const nx_ip_gateway_address_get = net_ip.nx_ip_gateway_address_get;
pub const nx_ip_interface_physical_address_set = net_ip.nx_ip_interface_physical_address_set;
pub const _nxe_ip_interface_physical_address_set = net_ip._nxe_ip_interface_physical_address_set;
pub const nx_ip_status_check = net_ip.nx_ip_status_check;
pub const nx_ip_fragment_enable = net_ip.nx_ip_fragment_enable;
pub const _nxe_ip_fragment_enable = net_ip._nxe_ip_fragment_enable;
pub const nx_arp_enable = net_ip.nx_arp_enable;
pub const _nxe_arp_enable = net_ip._nxe_arp_enable;
pub const nx_udp_enable = net_ip.nx_udp_enable;
pub const _nxe_udp_enable = net_ip._nxe_udp_enable;
pub const nx_tcp_enable = net_ip.nx_tcp_enable;
pub const _nxe_tcp_enable = net_ip._nxe_tcp_enable;
pub const nx_icmp_enable = net_ip.nx_icmp_enable;
pub const _nxe_icmp_enable = net_ip._nxe_icmp_enable;
pub const nx_icmp_ping = net_ip.nx_icmp_ping;
pub const _nxe_icmp_ping = net_ip._nxe_icmp_ping;

pub const nx_dhcp_create = net_ip.nx_dhcp_create;
pub const nx_dhcp_start = net_ip.nx_dhcp_start;
pub const nx_dhcp_stop = net_ip.nx_dhcp_stop;
pub const nx_dhcp_delete = net_ip.nx_dhcp_delete;
pub const nx_dhcp_server_address_get = net_ip.nx_dhcp_server_address_get;

pub fn _nx_ip_packet_deferred_receive(ip_ptr: ?*NxIp, packet_ptr: ?*NxPacket) callconv(.c) void {
    if (active_hooks.ip_deferred_receive) |f| return f(ip_ptr, packet_ptr);
    net_ip._nx_ip_packet_deferred_receive(ip_ptr, packet_ptr);
}

pub fn _nx_arp_packet_deferred_receive(ip_ptr: ?*NxIp, packet_ptr: ?*NxPacket) callconv(.c) void {
    if (active_hooks.arp_deferred_receive) |f| return f(ip_ptr, packet_ptr);
    net_ip._nx_arp_packet_deferred_receive(ip_ptr, packet_ptr);
}

pub fn _nx_rarp_packet_deferred_receive(ip_ptr: ?*NxIp, packet_ptr: ?*NxPacket) callconv(.c) void {
    if (active_hooks.rarp_deferred_receive) |f| return f(ip_ptr, packet_ptr);
    net_ip._nx_rarp_packet_deferred_receive(ip_ptr, packet_ptr);
}

pub const _nx_udp_socket_create = net_sock._nx_udp_socket_create;
pub const _nxe_udp_socket_create = net_sock._nxe_udp_socket_create;
pub const nx_udp_socket_delete = net_sock.nx_udp_socket_delete;
pub const _nx_tcp_socket_create = net_sock._nx_tcp_socket_create;
pub const _nxe_tcp_socket_create = net_sock._nxe_tcp_socket_create;
pub const nx_tcp_socket_delete = net_sock.nx_tcp_socket_delete;
pub const nx_tcp_client_socket_bind = net_sock.nx_tcp_client_socket_bind;
pub const _nxe_tcp_client_socket_bind = net_sock._nxe_tcp_client_socket_bind;
pub const nx_tcp_client_socket_connect = net_sock.nx_tcp_client_socket_connect;
pub const _nxe_tcp_client_socket_connect = net_sock._nxe_tcp_client_socket_connect;
pub const nx_tcp_server_socket_listen = net_sock.nx_tcp_server_socket_listen;
pub const _nxe_tcp_server_socket_listen = net_sock._nxe_tcp_server_socket_listen;
pub const nx_tcp_server_socket_accept = net_sock.nx_tcp_server_socket_accept;
pub const _nxe_tcp_server_socket_accept = net_sock._nxe_tcp_server_socket_accept;
pub const nx_tcp_server_socket_unaccept = net_sock.nx_tcp_server_socket_unaccept;
pub const _nxe_tcp_server_socket_unaccept = net_sock._nxe_tcp_server_socket_unaccept;
pub const nx_tcp_server_socket_relisten = net_sock.nx_tcp_server_socket_relisten;
pub const _nxe_tcp_server_socket_relisten = net_sock._nxe_tcp_server_socket_relisten;
pub const nx_tcp_socket_send = net_sock.nx_tcp_socket_send;
pub const _nxe_tcp_socket_send = net_sock._nxe_tcp_socket_send;
pub const nx_tcp_socket_receive = net_sock.nx_tcp_socket_receive;
pub const _nxe_tcp_socket_receive = net_sock._nxe_tcp_socket_receive;
pub const nx_tcp_socket_disconnect = net_sock.nx_tcp_socket_disconnect;
pub const _nxe_tcp_socket_disconnect = net_sock._nxe_tcp_socket_disconnect;
pub const nx_tcp_socket_peer_info_get = net_sock.nx_tcp_socket_peer_info_get;
pub const _nxe_tcp_socket_peer_info_get = net_sock._nxe_tcp_socket_peer_info_get;

pub const nx_ether_driver_c6 = driver_c6.nx_ether_driver_c6;
pub fn nx_ether_driver_c6_bind(link: ?*anyopaque) callconv(.c) void {
    driver_c6.nx_ether_driver_c6_bind(@ptrCast(@alignCast(link)));
}
pub const nx_ether_driver_c6_set_mac = driver_c6.nx_ether_driver_c6_set_mac;
pub const nx_ether_driver_c6_rx = driver_c6.nx_ether_driver_c6_rx;

pub const nx_ether_driver_ra8_eth = driver_ra8_eth.nx_ether_driver_ra8_eth;
pub const nx_ether_driver_ra8_eth_set_mac = driver_ra8_eth.nx_ether_driver_ra8_eth_set_mac;

pub const nx_ether_driver_netif = driver_netif.nx_ether_driver_netif;
pub const nx_ether_driver_netif_bind = driver_netif.nx_ether_driver_netif_bind;
pub const nx_ether_driver_netif_set_mac = driver_netif.nx_ether_driver_netif_set_mac;
pub const nx_ether_driver_netif_c6_ops = glue_c6.nx_ether_driver_netif_c6_ops;
pub const nx_ether_driver_netif_net_pal_ops = glue_net_pal.nx_ether_driver_netif_net_pal_ops;

pub const ra8_ipif_up = ipif.ra8_ipif_up;
pub fn ra8_ipif_dhcp(ipif_ptr: ?*Ra8Ipif, out: ?*anyopaque) callconv(.c) u16 {
    return ipif.ra8_ipif_dhcp(ipif_ptr, @ptrCast(@alignCast(out)));
}
pub const ra8_ipif_down = ipif.ra8_ipif_down;
pub fn ra8_ipif_wifi_bind(ip_ctx: ?*anyopaque, mac_opt: ?*const fw_wifi.Mac, out_opt: ?*fw_wifi.Lease) callconv(.c) u16 {
    return ipif_wifi.ra8_ipif_wifi_bind(ip_ctx, mac_opt, out_opt);
}
