//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI compatible NetX Duo control-block layouts and constants.

const std = @import("std");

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

pub const ULONG = usize;
pub const UINT = u32;
pub const CHAR = u8;

pub const TX_SUCCESS: UINT = 0x00;
pub const TX_INHERIT: UINT = 1;
pub const TX_NO_TIME_SLICE: ULONG = 0;
pub const TX_AUTO_START: UINT = 1;
pub const TX_WAIT_FOREVER: ULONG = 0xFFFF_FFFF;

pub const TxTimerInternal = extern struct {
    tx_timer_internal_remaining_ticks: ULONG = 0,
    tx_timer_internal_re_initialize_ticks: ULONG = 0,
    tx_timer_internal_timeout_function: ?*const fn (ULONG) callconv(.c) void = null,
    tx_timer_internal_timeout_param: ULONG = 0,
    tx_timer_internal_active_next: ?*TxTimerInternal = null,
    tx_timer_internal_active_previous: ?*TxTimerInternal = null,
};

pub const TxThread = extern struct {
    tx_thread_id: ULONG = 0,
    tx_thread_run_count: ULONG = 0,
    tx_thread_stack_ptr: ?*anyopaque = null,
    tx_thread_stack_start: ?*anyopaque = null,
    tx_thread_stack_end: ?*anyopaque = null,
    tx_thread_stack_size: ULONG = 0,
    tx_thread_time_slice: ULONG = 0,
    tx_thread_new_time_slice: ULONG = 0,
    tx_thread_ready_next: ?*TxThread = null,
    tx_thread_ready_previous: ?*TxThread = null,
    tx_thread_name: ?[*:0]u8 = null,
    tx_thread_priority: UINT = 0,
    tx_thread_state: UINT = 0,
    tx_thread_delayed_suspend: UINT = 0,
    tx_thread_suspending: UINT = 0,
    tx_thread_preempt_threshold: UINT = 0,
    tx_thread_entry: ?*const fn (ULONG) callconv(.c) void = null,
    tx_thread_entry_parameter: ULONG = 0,
    tx_thread_timer: TxTimerInternal = .{},
    tx_thread_suspend_cleanup: ?*const fn (*TxThread, ULONG) callconv(.c) void = null,
    tx_thread_suspend_control_block: ?*anyopaque = null,
    tx_thread_suspended_next: ?*TxThread = null,
    tx_thread_suspended_previous: ?*TxThread = null,
    tx_thread_suspend_info: ULONG = 0,
    tx_thread_additional_suspend_info: ?*anyopaque = null,
    tx_thread_suspend_option: UINT = 0,
    tx_thread_suspend_status: UINT = 0,
    tx_thread_created_next: ?*TxThread = null,
    tx_thread_created_previous: ?*TxThread = null,
    tx_thread_filex_ptr: ?*anyopaque = null,
    tx_thread_user_priority: UINT = 0,
    tx_thread_user_preempt_threshold: UINT = 0,
    tx_thread_inherit_priority: UINT = 0,
    tx_thread_owned_mutex_count: UINT = 0,
    tx_thread_owned_mutex_list: ?*TxMutex = null,
    ra8_tid: ULONG = 0,
    ra8_magic: ULONG = 0,
    ra8_suspend_seq: ULONG = 0,
    ra8_reserved: ULONG = 0,
};

pub const TxMutex = extern struct {
    tx_mutex_id: ULONG = 0,
    tx_mutex_name: ?[*:0]u8 = null,
    tx_mutex_ownership_count: UINT = 0,
    tx_mutex_owner: ?*TxThread = null,
    tx_mutex_inherit: UINT = 0,
    tx_mutex_original_priority: UINT = 0,
    tx_mutex_suspension_list: ?*TxThread = null,
    tx_mutex_suspended_count: UINT = 0,
    tx_mutex_created_next: ?*TxMutex = null,
    tx_mutex_created_previous: ?*TxMutex = null,
    tx_mutex_owned_next: ?*TxMutex = null,
    tx_mutex_owned_previous: ?*TxMutex = null,
    ra8_slot: ULONG = 0,
};

pub extern fn _tx_thread_create(
    thread_ptr: ?*TxThread,
    name_ptr: ?[*:0]CHAR,
    entry_function: ?*const fn (ULONG) callconv(.c) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
) callconv(.c) UINT;

pub extern fn _txe_thread_create(
    thread_ptr: ?*TxThread,
    name_ptr: ?[*:0]CHAR,
    entry_function: ?*const fn (ULONG) callconv(.c) void,
    entry_input: ULONG,
    stack_start: ?*anyopaque,
    stack_size: ULONG,
    priority: UINT,
    preempt_threshold: UINT,
    time_slice: ULONG,
    auto_start: UINT,
    cb_size: UINT,
) callconv(.c) UINT;

pub extern fn _tx_thread_sleep(timer_ticks: ULONG) callconv(.c) UINT;

pub extern fn _tx_mutex_create(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]CHAR, inherit: UINT) callconv(.c) UINT;
pub extern fn _txe_mutex_create(mutex_ptr: ?*TxMutex, name_ptr: ?[*:0]CHAR, inherit: UINT, cb_size: UINT) callconv(.c) UINT;
pub extern fn _tx_mutex_get(mutex_ptr: ?*TxMutex, wait_option: ULONG) callconv(.c) UINT;
pub extern fn _tx_mutex_put(mutex_ptr: ?*TxMutex) callconv(.c) UINT;
pub extern fn _tx_initialize_kernel_enter() callconv(.c) void;

pub extern fn nx_system_initialize() callconv(.c) void;
pub extern fn _nx_packet_pool_create(
    pool_ptr: ?*NxPacketPool,
    name_ptr: ?[*:0]u8,
    payload_size: usize,
    pool_start: ?*anyopaque,
    pool_size: usize,
) callconv(.c) u32;
pub extern fn _nxe_packet_pool_create(
    pool_ptr: ?*NxPacketPool,
    name_ptr: ?[*:0]u8,
    payload_size: usize,
    pool_start: ?*anyopaque,
    pool_size: usize,
    pool_cb_size: u32,
) callconv(.c) u32;
pub extern fn nx_packet_pool_delete(pool_ptr: ?*NxPacketPool) callconv(.c) u32;
pub extern fn nx_packet_allocate(
    pool_ptr: ?*NxPacketPool,
    packet_ptr: ?*?*NxPacket,
    packet_type: u32,
    wait_option: usize,
) callconv(.c) u32;
pub extern fn nx_packet_data_append(
    packet_ptr: ?*NxPacket,
    data_start: ?*anyopaque,
    data_size: usize,
    pool_ptr: ?*NxPacketPool,
    wait_option: usize,
) callconv(.c) u32;
pub extern fn nx_packet_release(packet_ptr: ?*NxPacket) callconv(.c) u32;
pub extern fn nx_packet_transmit_release(packet_ptr: ?*NxPacket) callconv(.c) u32;

pub extern fn _nx_ip_create(
    ip_ptr: ?*NxIp,
    name: ?[*:0]u8,
    ip_address: usize,
    network_mask: usize,
    default_pool: ?*NxPacketPool,
    ip_network_driver: ?*const fn (?*NxIpDriver) callconv(.c) void,
    memory_ptr: ?*anyopaque,
    memory_size: usize,
    priority: u32,
) callconv(.c) u32;
pub extern fn _nxe_ip_create(
    ip_ptr: ?*NxIp,
    name: ?[*:0]u8,
    ip_address: usize,
    network_mask: usize,
    default_pool: ?*NxPacketPool,
    ip_network_driver: ?*const fn (?*NxIpDriver) callconv(.c) void,
    memory_ptr: ?*anyopaque,
    memory_size: usize,
    priority: u32,
    ip_cb_size: u32,
) callconv(.c) u32;
pub extern fn nx_ip_delete(ip_ptr: ?*NxIp) callconv(.c) u32;
pub extern fn nx_ip_address_get(ip_ptr: ?*NxIp, ip_address: ?*usize, network_mask: ?*usize) callconv(.c) u32;
pub extern fn nx_ip_gateway_address_get(ip_ptr: ?*NxIp, ip_address: ?*usize) callconv(.c) u32;
pub extern fn nx_ip_status_check(
    ip_ptr: ?*NxIp,
    needed_status: usize,
    actual_status: ?*usize,
    wait_option: usize,
) callconv(.c) u32;
pub extern fn nx_arp_enable(ip_ptr: ?*NxIp, arp_cache_memory: ?*anyopaque, arp_cache_size: usize) callconv(.c) u32;
pub extern fn nx_udp_enable(ip_ptr: ?*NxIp) callconv(.c) u32;
pub extern fn nx_tcp_enable(ip_ptr: ?*NxIp) callconv(.c) u32;
pub extern fn nx_icmp_enable(ip_ptr: ?*NxIp) callconv(.c) u32;

pub extern fn nx_dhcp_create(dhcp_ptr: ?*NxDhcp, ip_ptr: ?*NxIp, name_ptr: ?[*:0]u8) callconv(.c) u32;
pub extern fn nx_dhcp_start(dhcp_ptr: ?*NxDhcp) callconv(.c) u32;
pub extern fn nx_dhcp_delete(dhcp_ptr: ?*NxDhcp) callconv(.c) u32;
pub extern fn nx_dhcp_server_address_get(dhcp_ptr: ?*NxDhcp, dhcp_server_address: ?*usize) callconv(.c) u32;

pub extern fn _nx_ip_packet_deferred_receive(ip_ptr: ?*NxIp, packet_ptr: ?*NxPacket) callconv(.c) void;
pub extern fn _nx_arp_packet_deferred_receive(ip_ptr: ?*NxIp, packet_ptr: ?*NxPacket) callconv(.c) void;
pub extern fn _nx_rarp_packet_deferred_receive(ip_ptr: ?*NxIp, packet_ptr: ?*NxPacket) callconv(.c) void;

pub extern fn _nx_udp_socket_create(
    ip_ptr: ?*NxIp,
    socket_ptr: ?*NxUdpSocket,
    name: ?[*:0]u8,
    type_of_service: usize,
    fragment: usize,
    time_to_live: u32,
    queue_maximum: usize,
) callconv(.c) u32;
pub extern fn _nxe_udp_socket_create(
    ip_ptr: ?*NxIp,
    socket_ptr: ?*NxUdpSocket,
    name: ?[*:0]u8,
    type_of_service: usize,
    fragment: usize,
    time_to_live: u32,
    queue_maximum: usize,
    udp_socket_size: u32,
) callconv(.c) u32;
pub extern fn nx_udp_socket_delete(socket_ptr: ?*NxUdpSocket) callconv(.c) u32;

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

pub extern fn nx_ether_driver_c6(driver_req: ?*NxIpDriver) callconv(.c) void;
pub extern fn nx_ether_driver_c6_bind(link: ?*anyopaque) callconv(.c) void;
pub extern fn nx_ether_driver_c6_set_mac(mac: ?[*]const u8) callconv(.c) void;

pub extern fn ra8_ipif_up(ipif: ?*Ra8Ipif, cfg: ?*const Ra8IpifCfg) callconv(.c) u16;
pub extern fn ra8_ipif_dhcp(ipif: ?*Ra8Ipif, out: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_ipif_down(ipif: ?*Ra8Ipif) callconv(.c) u16;
