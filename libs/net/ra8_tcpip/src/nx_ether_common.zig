//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared Ethernet II frame, MAC packing, packet linearisation, and NetX
//! deferred-receive dispatch helpers backed by native `net_types`.

const std = @import("std");
const nt = @import("net_types.zig");

pub const max_frame: u16 = 1514;
pub const min_frame: u16 = 60;
pub const mac_len: usize = 6;
pub const hdr_bytes: u16 = 14;
pub const etype_off: usize = 12;
pub const rx_align: usize = 2;

pub const ethertype_ipv4: u16 = 0x0800;
pub const ethertype_arp: u16 = 0x0806;
pub const ethertype_rarp: u16 = 0x8035;

pub fn unpackMac(iface: *const nt.NxInterface, mac: *[mac_len]u8) void {
    const msw: u32 = @truncate(iface.nx_interface_physical_address_msw);
    const lsw: u32 = @truncate(iface.nx_interface_physical_address_lsw);
    mac[0] = @truncate(msw >> 8);
    mac[1] = @truncate(msw);
    mac[2] = @truncate(lsw >> 24);
    mac[3] = @truncate(lsw >> 16);
    mac[4] = @truncate(lsw >> 8);
    mac[5] = @truncate(lsw);
}

pub fn stampMac(iface: *nt.NxInterface, mac: *const [mac_len]u8) void {
    iface.nx_interface_physical_address_msw = (@as(nt.ULONG, mac[0]) << 8) | @as(nt.ULONG, mac[1]);
    iface.nx_interface_physical_address_lsw = (@as(nt.ULONG, mac[2]) << 24) |
        (@as(nt.ULONG, mac[3]) << 16) |
        (@as(nt.ULONG, mac[4]) << 8) |
        @as(nt.ULONG, mac[5]);
}

pub fn ethertypeForCmd(cmd: nt.UINT) u16 {
    if (cmd == nt.NX_LINK_ARP_SEND or cmd == nt.NX_LINK_ARP_RESPONSE_SEND) {
        return ethertype_arp;
    }
    if (cmd == nt.NX_LINK_RARP_SEND) {
        return ethertype_rarp;
    }
    return ethertype_ipv4;
}

pub fn writeEthHeader(
    dst: []u8,
    req: *const nt.NxIpDriver,
    src_mac: *const [mac_len]u8,
) void {
    const msw: u32 = @truncate(req.nx_ip_driver_physical_address_msw);
    const lsw: u32 = @truncate(req.nx_ip_driver_physical_address_lsw);
    const et = ethertypeForCmd(req.nx_ip_driver_command);
    dst[0] = @truncate(msw >> 8);
    dst[1] = @truncate(msw);
    dst[2] = @truncate(lsw >> 24);
    dst[3] = @truncate(lsw >> 16);
    dst[4] = @truncate(lsw >> 8);
    dst[5] = @truncate(lsw);
    @memcpy(dst[mac_len .. mac_len * 2], src_mac);
    dst[etype_off] = @truncate(et >> 8);
    dst[etype_off + 1] = @truncate(et);
}

pub fn packetToBuffer(packet: *const nt.NxPacket, dst: []u8) ?u32 {
    var total: u32 = 0;
    var cur: ?*const nt.NxPacket = packet;
    while (cur) |node| {
        const prepend = node.nx_packet_prepend_ptr orelse return null;
        const append = node.nx_packet_append_ptr orelse return null;
        if (@intFromPtr(append) < @intFromPtr(prepend)) return null;
        const seg_len: usize = @intFromPtr(append) - @intFromPtr(prepend);
        if (@as(u64, total) + seg_len > dst.len) {
            return null;
        }
        @memcpy(dst[total..][0..seg_len], prepend[0..seg_len]);
        total += @intCast(seg_len);
        cur = node.nx_packet_next;
    }
    return total;
}

pub fn padRunt(frame: []u8, len: u32) u32 {
    if (len < min_frame) {
        @memset(frame[len..min_frame], 0);
        return min_frame;
    }
    return len;
}

pub fn setPacketInterface(pkt: *nt.NxPacket, iface: ?*nt.NxInterface) void {
    pkt.nx_packet_address = .{ .nx_packet_interface_ptr = iface };
}

pub fn packetRelease(pkt: ?*nt.NxPacket) void {
    _ = nt.nx_packet_release(pkt);
}

pub fn packetTransmitRelease(pkt: ?*nt.NxPacket) void {
    _ = nt.nx_packet_transmit_release(pkt);
}

pub fn dispatchToNetx(ip: ?*nt.NxIp, pkt: *nt.NxPacket) bool {
    if (pkt.nx_packet_length < hdr_bytes) {
        packetRelease(pkt);
        return false;
    }
    const p = pkt.nx_packet_prepend_ptr orelse {
        packetRelease(pkt);
        return false;
    };
    const et: u16 = (@as(u16, p[etype_off]) << 8) | @as(u16, p[etype_off + 1]);
    pkt.nx_packet_prepend_ptr = p + hdr_bytes;
    pkt.nx_packet_length -= hdr_bytes;
    if (et == ethertype_ipv4) {
        nt._nx_ip_packet_deferred_receive(ip, pkt);
        return true;
    }
    if (et == ethertype_arp) {
        nt._nx_arp_packet_deferred_receive(ip, pkt);
        return true;
    }
    if (et == ethertype_rarp) {
        nt._nx_rarp_packet_deferred_receive(ip, pkt);
        return true;
    }
    packetRelease(pkt);
    return false;
}

pub fn txThreadCreate(
    thread: *nt.TxThread,
    name: ?[*:0]nt.CHAR,
    entry: *const fn (nt.ULONG) callconv(.c) void,
    entry_input: nt.ULONG,
    stack_start: ?*anyopaque,
    stack_size: nt.ULONG,
    priority: nt.UINT,
    preempt_threshold: nt.UINT,
    time_slice: nt.ULONG,
    auto_start: nt.UINT,
) nt.UINT {
    return nt._txe_thread_create(
        thread,
        name,
        entry,
        entry_input,
        stack_start,
        stack_size,
        priority,
        preempt_threshold,
        time_slice,
        auto_start,
        @intCast(@sizeOf(nt.TxThread)),
    );
}

pub fn setLinkState(req: *nt.NxIpDriver, state: *bool, link_up: bool) void {
    state.* = link_up;
    req.nx_ip_driver_status = nt.NX_SUCCESS;
    if (req.nx_ip_driver_interface) |iface| {
        iface.nx_interface_link_up = if (link_up) nt.NX_TRUE else nt.NX_FALSE;
    }
}
