//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-allocation USB 2.0 descriptor builders and zero-copy safe parsers.
//! Covers standard Chapter 9 descriptors plus CDC-ACM/ECM, MSC, HID, DFU 1.1,
//! UAC 1.0 Audio, and Hub class-specific descriptors.

const std = @import("std");
const ch9 = @import("ch9.zig");

const UsbError = ch9.UsbError;

/// Parsed standard Device Descriptor (18 bytes).
pub const DeviceDesc = struct {
    bcd_usb: u16 = ch9.bcd_usb_2_0,
    device_class: u8 = 0,
    device_subclass: u8 = 0,
    device_protocol: u8 = 0,
    max_packet_size0: u8 = 64,
    vendor_id: u16,
    product_id: u16,
    bcd_device: u16 = 0x0100,
    i_manufacturer: u8 = 1,
    i_product: u8 = 2,
    i_serial_number: u8 = 3,
    num_configurations: u8 = 1,

    pub const wire_len: usize = 18;

    pub fn encode(self: DeviceDesc, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        out[0] = wire_len;
        out[1] = @backingInt(ch9.DescriptorType.device);
        std.mem.writeInt(u16, out[2..4], self.bcd_usb, .little);
        out[4] = self.device_class;
        out[5] = self.device_subclass;
        out[6] = self.device_protocol;
        out[7] = self.max_packet_size0;
        std.mem.writeInt(u16, out[8..10], self.vendor_id, .little);
        std.mem.writeInt(u16, out[10..12], self.product_id, .little);
        std.mem.writeInt(u16, out[12..14], self.bcd_device, .little);
        out[14] = self.i_manufacturer;
        out[15] = self.i_product;
        out[16] = self.i_serial_number;
        out[17] = self.num_configurations;
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!DeviceDesc {
        if (data.len < wire_len) return error.InvalidDescriptor;
        if (data[0] < wire_len or data[1] != @backingInt(ch9.DescriptorType.device)) {
            return error.InvalidDescriptor;
        }
        return .{
            .bcd_usb = std.mem.readInt(u16, data[2..4], .little),
            .device_class = data[4],
            .device_subclass = data[5],
            .device_protocol = data[6],
            .max_packet_size0 = data[7],
            .vendor_id = std.mem.readInt(u16, data[8..10], .little),
            .product_id = std.mem.readInt(u16, data[10..12], .little),
            .bcd_device = std.mem.readInt(u16, data[12..14], .little),
            .i_manufacturer = data[14],
            .i_product = data[15],
            .i_serial_number = data[16],
            .num_configurations = data[17],
        };
    }
};

/// Standard Device Qualifier Descriptor (10 bytes, USB 2.0 sec 9.6.2).
pub const DeviceQualifierDesc = struct {
    bcd_usb: u16 = ch9.bcd_usb_2_0,
    device_class: u8 = 0,
    device_subclass: u8 = 0,
    device_protocol: u8 = 0,
    max_packet_size0: u8 = 64,
    num_configurations: u8 = 1,
    reserved: u8 = 0,

    pub const wire_len: usize = 10;

    pub fn encode(self: DeviceQualifierDesc, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        out[0] = wire_len;
        out[1] = @backingInt(ch9.DescriptorType.device_qualifier);
        std.mem.writeInt(u16, out[2..4], self.bcd_usb, .little);
        out[4] = self.device_class;
        out[5] = self.device_subclass;
        out[6] = self.device_protocol;
        out[7] = self.max_packet_size0;
        out[8] = self.num_configurations;
        out[9] = self.reserved;
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!DeviceQualifierDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != @backingInt(ch9.DescriptorType.device_qualifier))
        {
            return error.InvalidDescriptor;
        }
        return .{
            .bcd_usb = std.mem.readInt(u16, data[2..4], .little),
            .device_class = data[4],
            .device_subclass = data[5],
            .device_protocol = data[6],
            .max_packet_size0 = data[7],
            .num_configurations = data[8],
            .reserved = data[9],
        };
    }
};

/// Parsed standard Configuration Descriptor header (9 bytes).
pub const ConfigDesc = struct {
    total_length: u16 = 9,
    num_interfaces: u8,
    configuration_value: u8 = 1,
    i_configuration: u8 = 0,
    attributes: u8 = ch9.ConfigAttr.bus_powered,
    max_power_2ma: u8 = 50,

    pub const wire_len: usize = 9;

    pub fn decode(data: []const u8) UsbError!ConfigDesc {
        if (data.len < wire_len) return error.InvalidDescriptor;
        if (data[0] < wire_len or data[1] != @backingInt(ch9.DescriptorType.configuration)) {
            return error.InvalidDescriptor;
        }
        return .{
            .total_length = std.mem.readInt(u16, data[2..4], .little),
            .num_interfaces = data[4],
            .configuration_value = data[5],
            .i_configuration = data[6],
            .attributes = data[7],
            .max_power_2ma = data[8],
        };
    }
};

/// Interface Association Descriptor (IAD, 8 bytes).
pub const IadDesc = struct {
    first_interface: u8,
    interface_count: u8,
    function_class: u8,
    function_subclass: u8,
    function_protocol: u8,
    i_function: u8 = 0,

    pub const wire_len: usize = 8;

    pub fn decode(data: []const u8) UsbError!IadDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != @backingInt(ch9.DescriptorType.interface_association))
        {
            return error.InvalidDescriptor;
        }
        return .{
            .first_interface = data[2],
            .interface_count = data[3],
            .function_class = data[4],
            .function_subclass = data[5],
            .function_protocol = data[6],
            .i_function = data[7],
        };
    }
};

/// Standard Interface Descriptor (9 bytes).
pub const InterfaceDesc = struct {
    interface_number: u8,
    alternate_setting: u8 = 0,
    num_endpoints: u8,
    interface_class: u8,
    interface_subclass: u8,
    interface_protocol: u8,
    i_interface: u8 = 0,

    pub const wire_len: usize = 9;

    pub fn decode(data: []const u8) UsbError!InterfaceDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != @backingInt(ch9.DescriptorType.interface))
        {
            return error.InvalidDescriptor;
        }
        return .{
            .interface_number = data[2],
            .alternate_setting = data[3],
            .num_endpoints = data[4],
            .interface_class = data[5],
            .interface_subclass = data[6],
            .interface_protocol = data[7],
            .i_interface = data[8],
        };
    }
};

/// Standard Endpoint Descriptor (7 bytes; UAC audio endpoints may be 9 bytes).
pub const EndpointDesc = struct {
    address: ch9.EndpointAddr,
    attributes: u8,
    max_packet_size: u16,
    interval: u8,

    pub const wire_len: usize = 7;

    pub fn transferType(self: EndpointDesc) ch9.TransferType {
        return @fromBackingInt(@intCast(@as(u2, @truncate(self.attributes & 0x03))));
    }

    pub fn decode(data: []const u8) UsbError!EndpointDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != @backingInt(ch9.DescriptorType.endpoint))
        {
            return error.InvalidDescriptor;
        }
        const mps = std.mem.readInt(u16, data[4..6], .little);
        if ((mps & 0x07FF) == 0) return error.InvalidDescriptor;
        return .{
            .address = .{ .raw = data[2] },
            .attributes = data[3],
            .max_packet_size = mps,
            .interval = data[6],
        };
    }
};

/// HID Class Descriptor (9 bytes for 1 subordinate report descriptor).
pub const HidDesc = struct {
    bcd_hid: u16 = 0x0111,
    country_code: u8 = 0,
    num_descriptors: u8 = 1,
    report_desc_type: u8 = @backingInt(ch9.DescriptorType.hid_report),
    report_desc_length: u16,

    pub const wire_len: usize = 9;

    pub fn decode(data: []const u8) UsbError!HidDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != @backingInt(ch9.DescriptorType.hid))
        {
            return error.InvalidDescriptor;
        }
        return .{
            .bcd_hid = std.mem.readInt(u16, data[2..4], .little),
            .country_code = data[4],
            .num_descriptors = data[5],
            .report_desc_type = data[6],
            .report_desc_length = std.mem.readInt(u16, data[7..9], .little),
        };
    }
};

/// DFU 1.1 Functional Descriptor (9 bytes).
pub const DfuFuncDesc = struct {
    attributes: u8 = 0x0B, // bitCanDnload | bitCanUpload | bitManifestationTolerant
    detach_timeout_ms: u16 = 255,
    transfer_size: u16 = 64,
    bcd_dfu_version: u16 = 0x0110,

    pub const wire_len: usize = 9;

    pub fn decode(data: []const u8) UsbError!DfuFuncDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != ch9.dfu_functional_desc_type)
        {
            return error.InvalidDescriptor;
        }
        return .{
            .attributes = data[2],
            .detach_timeout_ms = std.mem.readInt(u16, data[3..5], .little),
            .transfer_size = std.mem.readInt(u16, data[5..7], .little),
            .bcd_dfu_version = std.mem.readInt(u16, data[7..9], .little),
        };
    }
};

/// CDC Ethernet Networking Functional Descriptor (13 bytes, subtype 0x0F).
pub const CdcEcmFuncDesc = struct {
    i_mac_address: u8,
    ethernet_statistics: u32 = 0,
    max_segment_size: u16 = 1514,
    num_mc_filters: u16 = 0,
    num_power_filters: u8 = 0,

    pub const wire_len: usize = 13;
    pub const subtype: u8 = 0x0F;

    pub fn decode(data: []const u8) UsbError!CdcEcmFuncDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != @backingInt(ch9.DescriptorType.cs_interface) or
            data[2] != subtype)
        {
            return error.InvalidDescriptor;
        }
        return .{
            .i_mac_address = data[3],
            .ethernet_statistics = std.mem.readInt(u32, data[4..8], .little),
            .max_segment_size = std.mem.readInt(u16, data[8..10], .little),
            .num_mc_filters = std.mem.readInt(u16, data[10..12], .little),
            .num_power_filters = data[12],
        };
    }
};

/// USB 2.0 Hub Class Descriptor (USB 2.0 sec 11.23.2.1, minimum 9 bytes).
pub const HubDesc = struct {
    num_ports: u8,
    hub_characteristics: u16 = 0x0009,
    pwr_on_to_pwr_good_2ms: u8 = 50,
    hub_contr_current_ma: u8 = 100,
    device_removable: u16 = 0,

    pub fn encode(self: HubDesc, out: []u8) UsbError!usize {
        if (self.num_ports == 0 or self.num_ports > 15) return error.InvalidArg;
        const bitmap_bytes: usize = (@as(usize, self.num_ports) / 8) + 1;
        const total: usize = 7 + 2 * bitmap_bytes;
        if (out.len < total) return error.BufferTooSmall;
        out[0] = @intCast(total);
        out[1] = @backingInt(ch9.DescriptorType.hub);
        out[2] = self.num_ports;
        std.mem.writeInt(u16, out[3..5], self.hub_characteristics, .little);
        out[5] = self.pwr_on_to_pwr_good_2ms;
        out[6] = self.hub_contr_current_ma;
        for (0..bitmap_bytes) |i| {
            out[7 + i] = @truncate(self.device_removable >> @intCast(i * 8));
            out[7 + bitmap_bytes + i] = 0xFF;
        }
        return total;
    }

    pub fn decode(data: []const u8) UsbError!HubDesc {
        if (data.len < 9 or data[0] < 9 or data[1] != @backingInt(ch9.DescriptorType.hub)) {
            return error.InvalidDescriptor;
        }
        const n = data[2];
        if (n == 0 or n > 15) return error.InvalidDescriptor;
        const bitmap_bytes: usize = (@as(usize, n) / 8) + 1;
        if (data.len < 7 + bitmap_bytes) return error.InvalidDescriptor;
        var removable: u16 = 0;
        for (0..bitmap_bytes) |i| {
            removable |= @as(u16, data[7 + i]) << @intCast(i * 8);
        }
        return .{
            .num_ports = n,
            .hub_characteristics = std.mem.readInt(u16, data[3..5], .little),
            .pwr_on_to_pwr_good_2ms = data[5],
            .hub_contr_current_ma = data[6],
            .device_removable = removable,
        };
    }
};

/// Bounded descriptor writer over a caller-provided slice (zero heap allocation).
pub const DescWriter = struct {
    buf: []u8,
    pos: usize = 0,
    config_start: ?usize = null,

    pub fn init(buf: []u8) DescWriter {
        return .{ .buf = buf };
    }

    pub fn written(self: *const DescWriter) []const u8 {
        return self.buf[0..self.pos];
    }

    fn allocBytes(self: *DescWriter, n: usize) UsbError![]u8 {
        if (n > self.buf.len - self.pos) return error.BufferTooSmall;
        const slice = self.buf[self.pos .. self.pos + n];
        self.pos += n;
        return slice;
    }

    pub fn writeRaw(self: *DescWriter, bytes: []const u8) UsbError!void {
        const dst = try self.allocBytes(bytes.len);
        @memcpy(dst, bytes);
    }

    pub fn beginConfig(self: *DescWriter, cfg: ConfigDesc) UsbError!void {
        if (self.config_start != null) return error.InvalidState;
        self.config_start = self.pos;
        const s = try self.allocBytes(ConfigDesc.wire_len);
        s[0] = ConfigDesc.wire_len;
        s[1] = @backingInt(ch9.DescriptorType.configuration);
        std.mem.writeInt(u16, s[2..4], ConfigDesc.wire_len, .little);
        s[4] = cfg.num_interfaces;
        s[5] = cfg.configuration_value;
        s[6] = cfg.i_configuration;
        s[7] = cfg.attributes;
        s[8] = cfg.max_power_2ma;
    }

    pub fn endConfig(self: *DescWriter) UsbError!usize {
        const start = self.config_start orelse return error.InvalidState;
        const total = self.pos - start;
        if (total > std.math.maxInt(u16)) return error.BufferTooSmall;
        std.mem.writeInt(u16, self.buf[start + 2 ..][0..2], @intCast(total), .little);
        self.config_start = null;
        return total;
    }

    pub fn writeIad(self: *DescWriter, iad: IadDesc) UsbError!void {
        const s = try self.allocBytes(IadDesc.wire_len);
        s[0] = IadDesc.wire_len;
        s[1] = @backingInt(ch9.DescriptorType.interface_association);
        s[2] = iad.first_interface;
        s[3] = iad.interface_count;
        s[4] = iad.function_class;
        s[5] = iad.function_subclass;
        s[6] = iad.function_protocol;
        s[7] = iad.i_function;
    }

    pub fn writeInterface(self: *DescWriter, iface: InterfaceDesc) UsbError!void {
        const s = try self.allocBytes(InterfaceDesc.wire_len);
        s[0] = InterfaceDesc.wire_len;
        s[1] = @backingInt(ch9.DescriptorType.interface);
        s[2] = iface.interface_number;
        s[3] = iface.alternate_setting;
        s[4] = iface.num_endpoints;
        s[5] = iface.interface_class;
        s[6] = iface.interface_subclass;
        s[7] = iface.interface_protocol;
        s[8] = iface.i_interface;
    }

    pub fn writeEndpoint(self: *DescWriter, ep: EndpointDesc) UsbError!void {
        const s = try self.allocBytes(EndpointDesc.wire_len);
        s[0] = EndpointDesc.wire_len;
        s[1] = @backingInt(ch9.DescriptorType.endpoint);
        s[2] = ep.address.raw;
        s[3] = ep.attributes;
        std.mem.writeInt(u16, s[4..6], ep.max_packet_size, .little);
        s[6] = ep.interval;
    }

    /// Write a 9-byte UAC 1.0 Standard AS Isochronous Audio Data Endpoint Descriptor.
    pub fn writeAudioEndpoint(self: *DescWriter, ep: EndpointDesc, refresh: u8, synch_addr: u8) UsbError!void {
        const s = try self.allocBytes(9);
        s[0] = 9;
        s[1] = @backingInt(ch9.DescriptorType.endpoint);
        s[2] = ep.address.raw;
        s[3] = ep.attributes;
        std.mem.writeInt(u16, s[4..6], ep.max_packet_size, .little);
        s[6] = ep.interval;
        s[7] = refresh;
        s[8] = synch_addr;
    }

    pub fn writeHid(self: *DescWriter, hid: HidDesc) UsbError!void {
        const s = try self.allocBytes(HidDesc.wire_len);
        s[0] = HidDesc.wire_len;
        s[1] = @backingInt(ch9.DescriptorType.hid);
        std.mem.writeInt(u16, s[2..4], hid.bcd_hid, .little);
        s[4] = hid.country_code;
        s[5] = hid.num_descriptors;
        s[6] = hid.report_desc_type;
        std.mem.writeInt(u16, s[7..9], hid.report_desc_length, .little);
    }

    pub fn writeDfuFunc(self: *DescWriter, dfu: DfuFuncDesc) UsbError!void {
        const s = try self.allocBytes(DfuFuncDesc.wire_len);
        s[0] = DfuFuncDesc.wire_len;
        s[1] = ch9.dfu_functional_desc_type;
        s[2] = dfu.attributes;
        std.mem.writeInt(u16, s[3..5], dfu.detach_timeout_ms, .little);
        std.mem.writeInt(u16, s[5..7], dfu.transfer_size, .little);
        std.mem.writeInt(u16, s[7..9], dfu.bcd_dfu_version, .little);
    }

    pub fn writeCdcHeader(self: *DescWriter, bcd_cdc: u16) UsbError!void {
        const s = try self.allocBytes(5);
        s[0] = 5;
        s[1] = @backingInt(ch9.DescriptorType.cs_interface);
        s[2] = 0x00;
        std.mem.writeInt(u16, s[3..5], bcd_cdc, .little);
    }

    pub fn writeCdcCallMgmt(self: *DescWriter, caps: u8, data_iface: u8) UsbError!void {
        const s = try self.allocBytes(5);
        s[0] = 5;
        s[1] = @backingInt(ch9.DescriptorType.cs_interface);
        s[2] = 0x01;
        s[3] = caps;
        s[4] = data_iface;
    }

    pub fn writeCdcAcm(self: *DescWriter, caps: u8) UsbError!void {
        const s = try self.allocBytes(4);
        s[0] = 4;
        s[1] = @backingInt(ch9.DescriptorType.cs_interface);
        s[2] = 0x02;
        s[3] = caps;
    }

    pub fn writeCdcUnion(self: *DescWriter, control_iface: u8, subordinate_iface: u8) UsbError!void {
        const s = try self.allocBytes(5);
        s[0] = 5;
        s[1] = @backingInt(ch9.DescriptorType.cs_interface);
        s[2] = 0x06;
        s[3] = control_iface;
        s[4] = subordinate_iface;
    }

    pub fn writeCdcEcm(self: *DescWriter, ecm: CdcEcmFuncDesc) UsbError!void {
        const s = try self.allocBytes(CdcEcmFuncDesc.wire_len);
        s[0] = CdcEcmFuncDesc.wire_len;
        s[1] = @backingInt(ch9.DescriptorType.cs_interface);
        s[2] = CdcEcmFuncDesc.subtype;
        s[3] = ecm.i_mac_address;
        std.mem.writeInt(u32, s[4..8], ecm.ethernet_statistics, .little);
        std.mem.writeInt(u16, s[8..10], ecm.max_segment_size, .little);
        std.mem.writeInt(u16, s[10..12], ecm.num_mc_filters, .little);
        s[12] = ecm.num_power_filters;
    }
};

/// Encode a LANGID (String Descriptor 0) into `out`.
pub fn encodeLangId(langid: u16, out: []u8) UsbError!usize {
    if (out.len < 4) return error.BufferTooSmall;
    out[0] = 4;
    out[1] = @backingInt(ch9.DescriptorType.string);
    std.mem.writeInt(u16, out[2..4], langid, .little);
    return 4;
}

/// Encode an ASCII string into a USB UTF-16LE String Descriptor.
pub fn encodeAsciiString(text: []const u8, out: []u8) UsbError!usize {
    const wire_len = 2 + text.len * 2;
    if (wire_len > 255) return error.InvalidArg;
    if (out.len < wire_len) return error.BufferTooSmall;
    out[0] = @intCast(wire_len);
    out[1] = @backingInt(ch9.DescriptorType.string);
    for (text, 0..) |ch, i| {
        out[2 + i * 2] = ch;
        out[2 + i * 2 + 1] = 0;
    }
    return wire_len;
}

/// Decode a USB UTF-16LE String Descriptor into ASCII bytes in `out`.
pub fn decodeAsciiString(desc: []const u8, out: []u8) UsbError!usize {
    if (desc.len < 2 or desc[1] != @backingInt(ch9.DescriptorType.string)) {
        return error.InvalidDescriptor;
    }
    const wire_len = @min(@as(usize, desc[0]), desc.len);
    if (wire_len < 2 or ((wire_len - 2) & 1) != 0) return error.InvalidDescriptor;
    const count = (wire_len - 2) / 2;
    if (out.len < count) return error.BufferTooSmall;
    for (0..count) |i| {
        const lo = desc[2 + i * 2];
        const hi = desc[2 + i * 2 + 1];
        out[i] = if (hi == 0) lo else '?';
    }
    return count;
}

/// Parse a 12-hex-digit ASCII MAC string (e.g. "021122334455") into 6 bytes.
pub fn parseHexMac(ascii: []const u8) UsbError![6]u8 {
    if (ascii.len < 12) return error.InvalidDescriptor;
    var mac: [6]u8 = undefined;
    for (0..6) |i| {
        const hi = hexNibble(ascii[i * 2]) orelse return error.InvalidDescriptor;
        const lo = hexNibble(ascii[i * 2 + 1]) orelse return error.InvalidDescriptor;
        mac[i] = (@as(u8, hi) << 4) | lo;
    }
    return mac;
}

fn hexNibble(c: u8) ?u4 {
    return switch (c) {
        '0'...'9' => @intCast(c - '0'),
        'a'...'f' => @intCast(c - 'a' + 10),
        'A'...'F' => @intCast(c - 'A' + 10),
        else => null,
    };
}

/// Zero-copy bounds-checked iterator over concatenated USB descriptors.
pub const DescIter = struct {
    data: []const u8,
    offset: usize = 0,

    pub const RawDesc = struct {
        desc_type: ch9.DescriptorType,
        bytes: []const u8,
    };

    pub fn init(data: []const u8) DescIter {
        return .{ .data = data };
    }

    pub fn next(self: *DescIter) UsbError!?RawDesc {
        if (self.offset >= self.data.len) return null;
        if (self.data.len - self.offset < 2) return error.InvalidDescriptor;
        const len = self.data[self.offset];
        if (len < 2 or len > self.data.len - self.offset) return error.InvalidDescriptor;
        const slice = self.data[self.offset .. self.offset + len];
        self.offset += len;
        return .{
            .desc_type = @fromBackingInt(@intCast(slice[1])),
            .bytes = slice,
        };
    }
};

test {
    _ = ch9_desc_tests;
}

const ch9_desc_tests = struct {
    const usb = @import("../root.zig");
    const desc = usb.descriptor;

    test "SetupPacket encode/decode roundtrip and field helpers" {
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = (@as(u16, @backingInt(ch9.DescriptorType.configuration)) << 8) | 0x02,
            .w_index = 0x0409,
            .w_length = 255,
        };
        const raw = setup.encode();
        const decoded = ch9.SetupPacket.decode(&raw);
        try std.testing.expectEqual(setup, decoded);
        try std.testing.expectEqual(ch9.Direction.in, decoded.direction());
        try std.testing.expectEqual(ch9.RequestType.standard, decoded.requestType());
        try std.testing.expectEqual(ch9.Recipient.device, decoded.recipient());
        try std.testing.expectEqual(ch9.DescriptorType.configuration, decoded.descType());
        try std.testing.expectEqual(@as(u8, 2), decoded.descIndex());
    }

    test "EndpointAddr helpers" {
        const ep_in = ch9.EndpointAddr.init(3, .in);
        try std.testing.expectEqual(@as(u8, 0x83), ep_in.raw);
        try std.testing.expectEqual(@as(u4, 3), ep_in.num());
        try std.testing.expect(ep_in.isIn());
        try std.testing.expect(!ep_in.isOut());

        const ep_out = ch9.EndpointAddr.init(5, .out);
        try std.testing.expectEqual(@as(u8, 0x05), ep_out.raw);
        try std.testing.expectEqual(@as(u4, 5), ep_out.num());
        try std.testing.expect(ep_out.isOut());
    }

    test "DeviceDesc and HubDesc encode/decode roundtrip" {
        var buf: [32]u8 = undefined;
        const dd = desc.DeviceDesc{
            .vendor_id = 0x045B,
            .product_id = 0x1234,
            .device_class = ch9.ClassCode.misc,
            .device_subclass = 0x02,
            .device_protocol = 0x01,
        };
        const n = try dd.encode(&buf);
        try std.testing.expectEqual(@as(usize, 18), n);
        const parsed = try desc.DeviceDesc.decode(buf[0..n]);
        try std.testing.expectEqual(dd, parsed);

        const hd = desc.HubDesc{ .num_ports = 4, .device_removable = 0x0002 };
        const hn = try hd.encode(&buf);
        try std.testing.expectEqual(@as(usize, 9), hn);
        const parsed_hub = try desc.HubDesc.decode(buf[0..hn]);
        try std.testing.expectEqual(@as(u8, 4), parsed_hub.num_ports);
        try std.testing.expectEqual(@as(u16, 0x0002), parsed_hub.device_removable);
    }

    test "DescWriter beginConfig/endConfig patches wTotalLength and DescIter walks cleanly" {
        var buf: [128]u8 = undefined;
        var w = desc.DescWriter.init(&buf);
        try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try w.writeInterface(.{
            .interface_number = 0,
            .num_endpoints = 1,
            .interface_class = ch9.ClassCode.hid,
            .interface_subclass = 1,
            .interface_protocol = 1,
        });
        try w.writeHid(.{ .report_desc_length = 63 });
        try w.writeEndpoint(.{
            .address = ch9.EndpointAddr.init(1, .in),
            .attributes = @backingInt(ch9.TransferType.interrupt),
            .max_packet_size = 8,
            .interval = 10,
        });
        const total = try w.endConfig();
        try std.testing.expectEqual(@as(usize, 9 + 9 + 9 + 7), total);

        var iter = desc.DescIter.init(w.written());
        const cfg_raw = (try iter.next()).?;
        const cfg = try desc.ConfigDesc.decode(cfg_raw.bytes);
        try std.testing.expectEqual(@as(u16, 34), cfg.total_length);

        const if_raw = (try iter.next()).?;
        const iface = try desc.InterfaceDesc.decode(if_raw.bytes);
        try std.testing.expectEqual(ch9.ClassCode.hid, iface.interface_class);

        const hid_raw = (try iter.next()).?;
        const hid = try desc.HidDesc.decode(hid_raw.bytes);
        try std.testing.expectEqual(@as(u16, 63), hid.report_desc_length);

        const ep_raw = (try iter.next()).?;
        const ep = try desc.EndpointDesc.decode(ep_raw.bytes);
        try std.testing.expectEqual(@as(u8, 0x81), ep.address.raw);
        try std.testing.expectEqual(ch9.TransferType.interrupt, ep.transferType());

        try std.testing.expect((try iter.next()) == null);
    }

    test "DescIter rejects truncated and zero-length malformed descriptors" {
        const zero_len = [_]u8{ 0, 0x04, 0, 0 };
        var it1 = desc.DescIter.init(&zero_len);
        try std.testing.expectError(error.InvalidDescriptor, it1.next());

        const truncated = [_]u8{ 9, 0x04, 0, 0 };
        var it2 = desc.DescIter.init(&truncated);
        try std.testing.expectError(error.InvalidDescriptor, it2.next());

        const dangling = [_]u8{5};
        var it3 = desc.DescIter.init(&dangling);
        try std.testing.expectError(error.InvalidDescriptor, it3.next());
    }

    test "String descriptor UTF-16LE roundtrip and hex MAC parser" {
        var wire: [64]u8 = undefined;
        var ascii: [32]u8 = undefined;

        const lang_n = try desc.encodeLangId(ch9.langid_en_us, &wire);
        try std.testing.expectEqual(@as(usize, 4), lang_n);

        const str_n = try desc.encodeAsciiString("RA8D2-USB", &wire);
        try std.testing.expectEqual(@as(usize, 2 + 9 * 2), str_n);
        const out_n = try desc.decodeAsciiString(wire[0..str_n], &ascii);
        try std.testing.expectEqualStrings("RA8D2-USB", ascii[0..out_n]);

        const mac = try desc.parseHexMac("02112233aAbB");
        try std.testing.expectEqualSlices(u8, &[_]u8{ 0x02, 0x11, 0x22, 0x33, 0xAA, 0xBB }, &mac);
        try std.testing.expectError(error.InvalidDescriptor, desc.parseHexMac("02112233ZZBB"));
        try std.testing.expectError(error.InvalidDescriptor, desc.parseHexMac("0211"));
    }
};

test "EndpointDesc.decode rejects wMaxPacketSize == 0" {
    const bad = [_]u8{ 7, @backingInt(ch9.DescriptorType.endpoint), 0x81, 0x02, 0x00, 0x00, 0 };
    try std.testing.expectError(error.InvalidDescriptor, EndpointDesc.decode(&bad));
    // Non-zero upper transaction-opportunity bits with zero base packet size must also fail.
    const bad_hs = [_]u8{ 7, @backingInt(ch9.DescriptorType.endpoint), 0x81, 0x01, 0x00, 0x08, 1 };
    try std.testing.expectError(error.InvalidDescriptor, EndpointDesc.decode(&bad_hs));
}
