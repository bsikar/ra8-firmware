//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Host CDC-ECM (Communications Device Class - Ethernet Networking Control
//! Model) class driver. Parses ECM functional descriptor & iMACAddress string,
//! activates the bulk data alternate setting, manages packet filter & statistics,
//! decodes link/speed notifications, and transfers Ethernet frames. Zero heap alloc.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const hcd_mod = @import("../hal/hcd.zig");
const host_stack = @import("stack.zig");

pub const UsbError = ch9.UsbError;
pub const HostStack = host_stack.HostStack;
pub const EnumeratedDevice = host_stack.EnumeratedDevice;

/// CDC-ECM class-specific request codes (USB ECM 1.2 sec 6.2).
pub const EcmRequest = struct {
    pub const set_ethernet_multicast_filters: u8 = 0x40;
    pub const set_ethernet_packet_filter: u8 = 0x43;
    pub const get_ethernet_statistic: u8 = 0x44;
};

/// CDC-ECM packet filter bitmap flags (USB ECM 1.2 Table 8).
pub const PacketFilter = struct {
    pub const promiscuous: u16 = 0x0001;
    pub const all_multicast: u16 = 0x0002;
    pub const directed: u16 = 0x0004;
    pub const broadcast: u16 = 0x0008;
    pub const multicast: u16 = 0x0010;
    pub const default_mask: u16 = directed | broadcast;
};

/// CDC-ECM Interrupt IN notification events.
pub const EcmNotification = union(enum) {
    network_connection: bool,
    connection_speed_change: struct {
        dl_bit_rate: u32,
        ul_bit_rate: u32,
    },
    unknown: u8,
};

/// Zero-allocation USB Host CDC-ECM driver.
pub const HostCdcEcm = struct {
    dev_addr: u7,
    mps0: u16,
    comm_iface: u8,
    data_iface: u8,
    data_alt_setting: u8,
    mac_addr: [6]u8,
    max_segment_size: u16,
    link_up: bool = false,
    dl_bit_rate: u32 = 0,
    ul_bit_rate: u32 = 0,
    pipe_bulk_in: hcd_mod.PipeHandle,
    pipe_bulk_out: hcd_mod.PipeHandle,
    pipe_intr_in: ?hcd_mod.PipeHandle = null,

    /// Attach to an enumerated CDC-ECM Ethernet adapter, read its MAC address,
    /// activate the data interface alternate setting, and open pipes.
    pub fn attach(host: *HostStack, dev: *const EnumeratedDevice) UsbError!HostCdcEcm {
        var iter = desc.DescIter.init(dev.configSlice());
        var comm_iface: ?u8 = null;
        var ecm_func: ?desc.CdcEcmFuncDesc = null;
        var intr_ep: ?desc.EndpointDesc = null;
        var data_iface: ?u8 = null;
        var data_alt: u8 = 0;
        var bulk_in_ep: ?desc.EndpointDesc = null;
        var bulk_out_ep: ?desc.EndpointDesc = null;

        var in_comm = false;
        var in_data = false;
        var cur_data_iface: u8 = 0;
        var cur_data_alt: u8 = 0;

        while (try iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface => {
                    const iface = try desc.InterfaceDesc.decode(raw.bytes);
                    in_comm = false;
                    in_data = false;
                    if (iface.interface_class == ch9.ClassCode.cdc and
                        iface.interface_subclass == 0x06) // Ethernet Control Model
                    {
                        comm_iface = iface.interface_number;
                        in_comm = true;
                    } else if (iface.interface_class == ch9.ClassCode.cdc_data) {
                        in_data = true;
                        cur_data_iface = iface.interface_number;
                        cur_data_alt = iface.alternate_setting;
                    }
                },
                .cs_interface => {
                    if (in_comm and raw.bytes.len >= 3 and raw.bytes[2] == desc.CdcEcmFuncDesc.subtype) {
                        ecm_func = try desc.CdcEcmFuncDesc.decode(raw.bytes);
                    }
                },
                .endpoint => {
                    const ep = try desc.EndpointDesc.decode(raw.bytes);
                    if (in_comm and ep.address.isIn() and ep.transferType() == .interrupt) {
                        intr_ep = ep;
                    } else if (in_data and ep.transferType() == .bulk) {
                        data_iface = cur_data_iface;
                        data_alt = cur_data_alt;
                        if (ep.address.isIn()) bulk_in_ep = ep else bulk_out_ep = ep;
                    }
                },
                else => {},
            }
        }

        const c_iface = comm_iface orelse return error.NotFound;
        const d_iface = data_iface orelse return error.NotFound;
        const ecm = ecm_func orelse return error.InvalidDescriptor;
        const ep_in = bulk_in_ep orelse return error.InvalidDescriptor;
        const ep_out = bulk_out_ep orelse return error.InvalidDescriptor;

        // Read iMACAddress string descriptor and parse 12 hex digits -> 6-byte MAC.
        var mac_ascii: [32]u8 = @splat(0);
        const mac_len = try host.getStringAscii(dev.address, ecm.i_mac_address, &mac_ascii);
        const mac = try desc.parseHexMac(mac_ascii[0..mac_len]);

        // Select the active data interface alt-setting (typically alt 1).
        if (data_alt != 0) {
            try host.setInterface(dev.address, d_iface, data_alt);
        }

        const p_in = try host.openPipe(dev, ep_in);
        errdefer host.hcd.closePipe(p_in);
        const p_out = try host.openPipe(dev, ep_out);
        errdefer host.hcd.closePipe(p_out);
        const p_intr = if (intr_ep) |ie| try host.openPipe(dev, ie) else null;

        return .{
            .dev_addr = dev.address,
            .mps0 = dev.ep0MaxPacket(),
            .comm_iface = c_iface,
            .data_iface = d_iface,
            .data_alt_setting = data_alt,
            .mac_addr = mac,
            .max_segment_size = ecm.max_segment_size,
            .pipe_bulk_in = p_in,
            .pipe_bulk_out = p_out,
            .pipe_intr_in = p_intr,
        };
    }

    pub fn detach(self: *HostCdcEcm, host: *HostStack) void {
        host.hcd.closePipe(self.pipe_bulk_in);
        host.hcd.closePipe(self.pipe_bulk_out);
        if (self.pipe_intr_in) |p| host.hcd.closePipe(p);
    }

    pub fn setPacketFilter(self: *const HostCdcEcm, host: *HostStack, filter_mask: u16) UsbError!void {
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = EcmRequest.set_ethernet_packet_filter,
            .w_value = filter_mask,
            .w_index = self.comm_iface,
            .w_length = 0,
        };
        try host.hcd.controlOut(self.dev_addr, self.mps0, setup, &.{});
    }

    pub fn getStatistic(self: *const HostCdcEcm, host: *HostStack, feature_selector: u16) UsbError!u32 {
        var buf: [4]u8 = @splat(0);
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = EcmRequest.get_ethernet_statistic,
            .w_value = feature_selector,
            .w_index = self.comm_iface,
            .w_length = 4,
        };
        const got = try host.hcd.controlIn(self.dev_addr, self.mps0, setup, &buf);
        if (got.len < 4) return error.ProtocolError;
        return std.mem.readInt(u32, got[0..4], .little);
    }

    /// Poll Interrupt IN for `NETWORK_CONNECTION` or `CONNECTION_SPEED_CHANGE`.
    pub fn pollNotification(self: *HostCdcEcm, host: *HostStack) UsbError!?EcmNotification {
        const pipe = self.pipe_intr_in orelse return null;
        var buf: [16]u8 = @splat(0);
        const n = host.hcd.interruptIn(pipe, &buf) catch |err| switch (err) {
            error.Nak => return null,
            else => return err,
        };
        if (n < 8) return error.ProtocolError;
        const notif_code = buf[1];
        const w_value = std.mem.readInt(u16, buf[2..4], .little);
        switch (notif_code) {
            0x00 => { // NETWORK_CONNECTION
                self.link_up = (w_value != 0);
                return .{ .network_connection = self.link_up };
            },
            0x2A => { // CONNECTION_SPEED_CHANGE
                if (n < 16) return error.ProtocolError;
                const dl = std.mem.readInt(u32, buf[8..12], .little);
                const ul = std.mem.readInt(u32, buf[12..16], .little);
                self.dl_bit_rate = dl;
                self.ul_bit_rate = ul;
                return .{ .connection_speed_change = .{ .dl_bit_rate = dl, .ul_bit_rate = ul } };
            },
            else => return .{ .unknown = notif_code },
        }
    }

    /// Transmit one Ethernet frame over Bulk OUT, appending a ZLP when the frame
    /// length is a non-zero exact multiple of `wMaxPacketSize` (USB ECM 1.2 sec 3.3.1).
    pub fn sendFrame(self: *const HostCdcEcm, host: *HostStack, frame: []const u8) UsbError!void {
        if (frame.len == 0 or frame.len > self.max_segment_size) return error.InvalidArg;
        const mps: usize = self.pipe_bulk_out.max_packet_size;
        var offset: usize = 0;
        while (offset < frame.len) {
            const chunk = @min(frame.len - offset, mps);
            _ = try host.hcd.bulkOut(self.pipe_bulk_out, frame[offset .. offset + chunk]);
            offset += chunk;
        }
        if ((frame.len % mps) == 0) {
            _ = try host.hcd.bulkOut(self.pipe_bulk_out, &.{});
        }
    }

    /// Receive one Ethernet frame over Bulk IN (terminates on short packet or ZLP).
    pub fn recvFrame(self: *const HostCdcEcm, host: *HostStack, out: []u8) UsbError!usize {
        const mps: usize = self.pipe_bulk_in.max_packet_size;
        var total: usize = 0;
        while (total < out.len) {
            const cap = @min(out.len - total, mps);
            const n = host.hcd.bulkIn(self.pipe_bulk_in, out[total .. total + cap]) catch |err| switch (err) {
                error.Nak => return if (total == 0) error.Nak else total,
                else => return err,
            };
            total += n;
            if (n < mps) break; // Short packet or ZLP marks end of Ethernet frame
        }
        return total;
    }
};
