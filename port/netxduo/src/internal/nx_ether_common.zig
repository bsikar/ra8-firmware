//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared Ethernet II frame, MAC packing, packet linearisation, and NetX
//! deferred-receive dispatch helpers parameterized over a `translate-c` module.

const std = @import("std");

pub const max_frame: u16 = 1514;
pub const min_frame: u16 = 60;
pub const mac_len: usize = 6;
pub const hdr_bytes: u16 = 14;
pub const etype_off: usize = 12;
pub const rx_align: usize = 2;

pub const ethertype_ipv4: u16 = 0x0800;
pub const ethertype_arp: u16 = 0x0806;
pub const ethertype_rarp: u16 = 0x8035;

pub fn Common(comptime c: type) type {
    return struct {
        pub fn unpackMac(iface: *const c.NX_INTERFACE, mac: *[mac_len]u8) void {
            const msw: u32 = @truncate(iface.nx_interface_physical_address_msw);
            const lsw: u32 = @truncate(iface.nx_interface_physical_address_lsw);
            mac[0] = @truncate(msw >> 8);
            mac[1] = @truncate(msw);
            mac[2] = @truncate(lsw >> 24);
            mac[3] = @truncate(lsw >> 16);
            mac[4] = @truncate(lsw >> 8);
            mac[5] = @truncate(lsw);
        }

        pub fn stampMac(iface: *c.NX_INTERFACE, mac: *const [mac_len]u8) void {
            iface.nx_interface_physical_address_msw = (@as(c.ULONG, mac[0]) << 8) | @as(c.ULONG, mac[1]);
            iface.nx_interface_physical_address_lsw = (@as(c.ULONG, mac[2]) << 24) |
                (@as(c.ULONG, mac[3]) << 16) |
                (@as(c.ULONG, mac[4]) << 8) |
                @as(c.ULONG, mac[5]);
        }

        pub fn ethertypeForCmd(cmd: c.UINT) u16 {
            if (cmd == c.NX_LINK_ARP_SEND or cmd == c.NX_LINK_ARP_RESPONSE_SEND) {
                return ethertype_arp;
            }
            if (cmd == c.NX_LINK_RARP_SEND) {
                return ethertype_rarp;
            }
            return ethertype_ipv4;
        }

        pub fn writeEthHeader(
            dst: []u8,
            req: *const c.NX_IP_DRIVER,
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

        pub fn packetToBuffer(packet: *const c.NX_PACKET, dst: []u8) ?u32 {
            var total: u32 = 0;
            var cur: ?*const c.NX_PACKET = packet;
            while (cur) |node| {
                const prepend: [*]const u8 = @ptrCast(node.nx_packet_prepend_ptr);
                const append: [*]const u8 = @ptrCast(node.nx_packet_append_ptr);
                const seg_len: usize = @intFromPtr(append) - @intFromPtr(prepend);
                if (@as(u64, total) + seg_len > dst.len) {
                    return null;
                }
                @memcpy(dst[total..][0..seg_len], prepend[0..seg_len]);
                total += @intCast(seg_len);
                cur = if (comptime @hasField(c.NX_PACKET, "nx_packet_next"))
                    node.nx_packet_next
                else
                    null;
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

        pub fn setPacketInterface(pkt: *c.NX_PACKET, iface: [*c]c.NX_INTERFACE) void {
            if (comptime @hasField(c.NX_PACKET, "nx_packet_address")) {
                pkt.nx_packet_address = .{ .nx_packet_interface_ptr = iface };
            } else {
                pkt.nx_packet_ip_interface = iface;
            }
        }

        pub fn packetRelease(pkt: [*c]c.NX_PACKET) void {
            var ptr = pkt;
            if (comptime @hasDecl(c, "_nxe_packet_release")) {
                _ = c._nxe_packet_release(&ptr);
            } else {
                _ = c.nx_packet_release(ptr);
            }
        }

        pub fn packetTransmitRelease(pkt: [*c]c.NX_PACKET) void {
            var ptr = pkt;
            if (comptime @hasDecl(c, "_nxe_packet_transmit_release")) {
                _ = c._nxe_packet_transmit_release(&ptr);
            } else {
                _ = c.nx_packet_transmit_release(ptr);
            }
        }

        pub fn dispatchToNetx(ip: ?*c.NX_IP, pkt: *c.NX_PACKET) bool {
            if (pkt.nx_packet_length < hdr_bytes) {
                packetRelease(pkt);
                return false;
            }
            const p: [*]u8 = @ptrCast(pkt.nx_packet_prepend_ptr);
            const et: u16 = (@as(u16, p[etype_off]) << 8) | @as(u16, p[etype_off + 1]);
            pkt.nx_packet_prepend_ptr = @ptrCast(p + hdr_bytes);
            pkt.nx_packet_length -= hdr_bytes;
            if (et == ethertype_ipv4) {
                c._nx_ip_packet_deferred_receive(ip, pkt);
                return true;
            }
            if (comptime @hasDecl(c, "_nx_arp_packet_deferred_receive")) {
                if (et == ethertype_arp) {
                    c._nx_arp_packet_deferred_receive(ip, pkt);
                    return true;
                }
            }
            if (comptime @hasDecl(c, "_nx_rarp_packet_deferred_receive")) {
                if (et == ethertype_rarp) {
                    c._nx_rarp_packet_deferred_receive(ip, pkt);
                    return true;
                }
            }
            packetRelease(pkt);
            return false;
        }

        pub fn txThreadCreate(
            thread: *c.TX_THREAD,
            name: [*c]c.CHAR,
            entry: *const fn (c.ULONG) callconv(.c) void,
            entry_input: c.ULONG,
            stack_start: ?*anyopaque,
            stack_size: c.ULONG,
            priority: c.UINT,
            preempt_threshold: c.UINT,
            time_slice: c.ULONG,
            auto_start: c.UINT,
        ) c.UINT {
            if (comptime @hasDecl(c, "_txe_thread_create")) {
                return c._txe_thread_create(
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
                    @intCast(@sizeOf(c.TX_THREAD)),
                );
            }
            return c.tx_thread_create(thread, name, entry, entry_input, stack_start, stack_size, priority, preempt_threshold, time_slice, auto_start);
        }

        pub fn setLinkState(req: *c.NX_IP_DRIVER, state: *u8, link_up: u8) void {
            state.* = link_up;
            req.nx_ip_driver_status = c.NX_SUCCESS;
            if (req.nx_ip_driver_interface) |iface| {
                iface.*.nx_interface_link_up = if (link_up != 0) c.NX_TRUE else c.NX_FALSE;
            }
        }
    };
}
