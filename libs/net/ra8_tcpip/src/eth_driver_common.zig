//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared Ethernet II frame, MAC, packet linearisation, and deferred-receive
//! dispatch helpers backed by native `ra8_tcpip` types.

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

pub fn unpackMac(iface: *const nt.NetInterface, mac: *[mac_len]u8) void {
    mac.* = iface.mac;
}

pub fn stampMac(iface: *nt.NetInterface, mac: *const [mac_len]u8) void {
    iface.mac = mac.*;
}

pub fn ethertypeForCmd(cmd: nt.LinkCommand) u16 {
    return switch (cmd) {
        .send_arp, .send_arp_response => ethertype_arp,
        .send_rarp => ethertype_rarp,
        else => ethertype_ipv4,
    };
}

pub fn writeEthHeader(
    dst: []u8,
    req: *const nt.LinkRequest,
    src_mac: *const [mac_len]u8,
) void {
    const et = ethertypeForCmd(req.command);
    @memcpy(dst[0..mac_len], &req.dst_mac);
    @memcpy(dst[mac_len .. mac_len * 2], src_mac);
    dst[etype_off] = @truncate(et >> 8);
    dst[etype_off + 1] = @truncate(et);
}

pub fn packetToBuffer(packet: *const nt.Packet, dst: []u8) ?u32 {
    var total: u32 = 0;
    var cur: ?*const nt.Packet = packet;
    while (cur) |node| {
        const prepend = node.prepend_ptr orelse return null;
        const append = node.append_ptr orelse return null;
        if (@intFromPtr(append) < @intFromPtr(prepend)) return null;
        const seg_len: usize = @intFromPtr(append) - @intFromPtr(prepend);
        if (@as(u64, total) + seg_len > dst.len) {
            return null;
        }
        @memcpy(dst[total..][0..seg_len], prepend[0..seg_len]);
        total += @intCast(seg_len);
        cur = node.next;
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

pub fn setPacketInterface(pkt: *nt.Packet, iface: ?*nt.NetInterface) void {
    pkt.iface = iface;
}

pub fn packetRelease(pkt: *nt.Packet) void {
    nt.packetRelease(pkt) catch {};
}

pub fn packetTransmitRelease(pkt: *nt.Packet) void {
    nt.packetTransmitRelease(pkt) catch {};
}

pub fn dispatchFrame(ip: ?*nt.IpStack, pkt: *nt.Packet) bool {
    if (pkt.length < hdr_bytes) {
        packetRelease(pkt);
        return false;
    }
    const p = pkt.prepend_ptr orelse {
        packetRelease(pkt);
        return false;
    };
    const et: u16 = (@as(u16, p[etype_off]) << 8) | @as(u16, p[etype_off + 1]);
    pkt.prepend_ptr = p + hdr_bytes;
    pkt.length -= hdr_bytes;
    if (et == ethertype_ipv4) {
        nt.deliverIpFrame(ip, pkt);
        return true;
    }
    if (et == ethertype_arp) {
        nt.deliverArpFrame(ip, pkt);
        return true;
    }
    if (et == ethertype_rarp) {
        nt.deliverRarpFrame(ip, pkt);
        return true;
    }
    packetRelease(pkt);
    return false;
}

pub fn setLinkState(req: *nt.LinkRequest, state: *bool, link_up: bool) void {
    state.* = link_up;
    req.ok = true;
    if (req.iface) |iface| {
        iface.link_up = link_up;
    }
}
