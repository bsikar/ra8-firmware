//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI compatible NetX Duo control-block layouts and constants.

const std = @import("std");

pub const NX_SUCCESS: c_uint = 0x00;
pub const NX_NO_PACKET: c_uint = 0x01;
pub const NX_PTR_ERROR: c_uint = 0x07;
pub const NX_SIZE_ERROR: c_uint = 0x09;
pub const NX_CALLER_ERROR: c_uint = 0x11;
pub const NX_NOT_ENABLED: c_uint = 0x14;
pub const NX_NOT_BOUND: c_uint = 0x24;
pub const NX_NOT_CONNECTED: c_uint = 0x38;
pub const NX_WINDOW_OVERFLOW: c_uint = 0x39;
pub const NX_NOT_SUCCESSFUL: c_uint = 0x43;

pub const NX_TRUE: c_uint = 1;
pub const NX_FALSE: c_uint = 0;
pub const NX_WAIT_FOREVER: c_ulong = 0xFFFF_FFFF;
pub const NX_NO_WAIT: c_ulong = 0;

pub const NX_IP_INITIALIZE_DONE: c_ulong = 0x0001;
pub const NX_IP_ADDRESS_RESOLVED: c_ulong = 0x0004;
pub const NX_IP_LINK_ENABLED: c_ulong = 0x0008;
pub const NX_IP_ARP_ENABLED: c_ulong = 0x0010;
pub const NX_IP_UDP_ENABLED: c_ulong = 0x0020;
pub const NX_IP_TCP_ENABLED: c_ulong = 0x0040;

pub const NX_LINK_INITIALIZE: c_uint = 1;
pub const NX_LINK_UNINITIALIZE: c_uint = 2;
pub const NX_LINK_ENABLE: c_uint = 3;
pub const NX_LINK_DISABLE: c_uint = 4;
pub const NX_LINK_PACKET_SEND: c_uint = 5;
pub const NX_LINK_PACKET_BROADCAST: c_uint = 6;
pub const NX_LINK_ARP_SEND: c_uint = 7;
pub const NX_LINK_ARP_RESPONSE_SEND: c_uint = 8;
pub const NX_LINK_RARP_SEND: c_uint = 9;
pub const NX_LINK_INTERFACE_ATTACH: c_uint = 12;
pub const NX_LINK_INTERFACE_DETACH: c_uint = 13;
pub const NX_LINK_SET_PHYSICAL_ADDRESS: c_uint = 14;
pub const NX_LINK_GET_STATUS: c_uint = 16;

pub const NX_POOL_ID: c_ulong = 0x5041_434B;
pub const NX_TCP_ID: c_ulong = 0x5443_5020;
pub const NX_UDP_ID: c_ulong = 0x5544_5020;
pub const NX_DHCP_ID: c_ulong = 0x4448_4350;

pub const NxPacket = extern struct {
    nx_packet_pool_owner: ?*NxPacketPool = null,
    nx_packet_queue_next: ?*NxPacket = null,
    nx_packet_next: ?*NxPacket = null,
    nx_packet_last: ?*NxPacket = null,
    nx_packet_prepend_ptr: ?[*]u8 = null,
    nx_packet_append_ptr: ?[*]u8 = null,
    nx_packet_data_start: ?[*]u8 = null,
    nx_packet_data_end: ?[*]u8 = null,
    _nx_packet_hdr_pad: c_ulong = 0,
    nx_packet_length: c_ulong = 0,
    nx_packet_address: extern union {
        nx_packet_interface_ptr: ?*NxInterface,
        _align: c_ulong,
    } = .{ ._align = 0 },
    _nx_packet_tail: [4]c_ulong = @splat(0),
};

pub const NxPacketPool = extern struct {
    nx_packet_pool_id: c_ulong = 0,
    nx_packet_pool_name: ?[*:0]u8 = null,
    nx_packet_pool_available: c_ulong = 0,
    nx_packet_pool_total: c_ulong = 0,
    nx_packet_pool_payload_size: c_ulong = 0,
    nx_packet_pool_start: ?[*]u8 = null,
    nx_packet_pool_size: c_ulong = 0,
    nx_packet_pool_available_list: ?*NxPacket = null,
    _nx_packet_pool_pad: [7]c_ulong = @splat(0),
};

pub const NxInterface = extern struct {
    nx_interface_physical_address_msw: c_ulong = 0,
    nx_interface_physical_address_lsw: c_ulong = 0,
    nx_interface_ip_mtu_size: c_ulong = 1500,
    nx_interface_address_mapping_needed: c_uint = 1,
    nx_interface_link_up: c_uint = 0,
    _nx_interface_pad: [3]c_ulong = @splat(0),
};

pub const NxIp = extern struct {
    nx_ip_default_packet_pool: ?*NxPacketPool = null,
    nx_ip_interface: [2]NxInterface = @splat(.{}),
    _nx_ip_reserved: [if (@sizeOf(usize) == 4) (3796 - @sizeOf(usize) - 2 * @sizeOf(NxInterface)) else 3700]u8 = @splat(0),
};

pub const NxIpDriver = extern struct {
    nx_ip_driver_command: c_uint = 0,
    nx_ip_driver_ptr: ?*NxIp = null,
    nx_ip_driver_packet: ?*NxPacket = null,
    nx_ip_driver_interface: ?*NxInterface = null,
    nx_ip_driver_physical_address_msw: c_ulong = 0,
    nx_ip_driver_physical_address_lsw: c_ulong = 0,
    nx_ip_driver_return_ptr: ?*c_ulong = null,
    nx_ip_driver_status: c_uint = 0,
};

pub const NxTcpSocket = extern struct {
    nx_tcp_socket_id: c_ulong = 0,
    _nx_tcp_socket_reserved: [if (@sizeOf(usize) == 4) (316 - @sizeOf(c_ulong)) else 512]u8 = @splat(0),
};

pub const NxUdpSocket = extern struct {
    nx_udp_socket_id: c_ulong = 0,
    _nx_udp_socket_reserved: [256]u8 = @splat(0),
};

pub const NxDhcp = extern struct {
    nx_dhcp_id: c_ulong = 0,
    _nx_dhcp_reserved: [if (@sizeOf(usize) == 4) (8020 - @sizeOf(c_ulong)) else 8192]u8 = @splat(0),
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
