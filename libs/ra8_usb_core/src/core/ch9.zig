//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB 2.0 Chapter 9 wire types, constants, SETUP packet codec, and errors.
//! Freestanding, zero heap allocation.

const std = @import("std");

/// USB bus speed.
pub const Speed = enum(u8) {
    low = 0,
    full = 1,
    high = 2,

    pub fn defaultEp0MaxPacket(self: Speed) u16 {
        return switch (self) {
            .low => 8,
            .full => 64,
            .high => 64,
        };
    }

    pub fn bulkMaxPacket(self: Speed) u16 {
        return switch (self) {
            .low => 8,
            .full => 64,
            .high => 512,
        };
    }
};

/// USB 2.0 Chapter 9.1 device states.
pub const DeviceState = enum(u8) {
    detached = 0,
    attached = 1,
    powered = 2,
    default = 3,
    address = 4,
    configured = 5,
    suspended = 6,
};

/// Endpoint direction (bit 7 of bEndpointAddress).
pub const Direction = enum(u1) {
    out = 0,
    in = 1,
};

/// Endpoint transfer type (bits 1:0 of bmAttributes).
pub const TransferType = enum(u2) {
    control = 0,
    isochronous = 1,
    bulk = 2,
    interrupt = 3,
};

/// Endpoint address helper (EP number 0..15 + direction).
pub const EndpointAddr = struct {
    raw: u8,

    pub fn init(ep_num: u4, direction: Direction) EndpointAddr {
        return .{ .raw = @as(u8, ep_num) | (@as(u8, @backingInt(direction)) << 7) };
    }

    pub fn num(self: EndpointAddr) u4 {
        return @truncate(self.raw & 0x0F);
    }

    pub fn dir(self: EndpointAddr) Direction {
        return if ((self.raw & 0x80) != 0) .in else .out;
    }

    pub fn isIn(self: EndpointAddr) bool {
        return (self.raw & 0x80) != 0;
    }

    pub fn isOut(self: EndpointAddr) bool {
        return (self.raw & 0x80) == 0;
    }
};

/// Endpoint configuration parameters passed to DCD / HCD.
pub const EndpointConfig = struct {
    addr: EndpointAddr,
    xfer_type: TransferType,
    max_packet_size: u16,
    interval: u8 = 0,
};

/// bmRequestType request type (bits 6:5).
pub const RequestType = enum(u2) {
    standard = 0,
    class = 1,
    vendor = 2,
    reserved = 3,
};

/// bmRequestType recipient (bits 4:0).
pub const Recipient = enum(u5) {
    device = 0,
    interface = 1,
    endpoint = 2,
    other = 3,
    _,
};

/// Build a bmRequestType byte.
pub fn makeRequestType(dir: Direction, req_type: RequestType, recipient: Recipient) u8 {
    return (@as(u8, @backingInt(dir)) << 7) |
        (@as(u8, @backingInt(req_type)) << 5) |
        @as(u8, @backingInt(recipient));
}

/// Standard USB 2.0 bRequest codes (Table 9-4).
pub const StandardRequest = enum(u8) {
    get_status = 0x00,
    clear_feature = 0x01,
    set_feature = 0x03,
    set_address = 0x05,
    get_descriptor = 0x06,
    set_descriptor = 0x07,
    get_configuration = 0x08,
    set_configuration = 0x09,
    get_interface = 0x0A,
    set_interface = 0x0B,
    synch_frame = 0x0C,
    _,
};

/// Standard & common class USB descriptor types.
pub const DescriptorType = enum(u8) {
    device = 0x01,
    configuration = 0x02,
    string = 0x03,
    interface = 0x04,
    endpoint = 0x05,
    device_qualifier = 0x06,
    other_speed_config = 0x07,
    interface_power = 0x08,
    otg = 0x09,
    debug = 0x0A,
    interface_association = 0x0B,
    hid = 0x21,
    hid_report = 0x22,
    hid_physical = 0x23,
    cs_interface = 0x24,
    cs_endpoint = 0x25,
    hub = 0x29,
    _,
};

/// DFU 1.1 functional descriptor type shares numeric value 0x21 with HID.
pub const dfu_functional_desc_type: u8 = 0x21;

/// Standard USB Feature Selectors (Table 9-6).
pub const FeatureSelector = enum(u16) {
    endpoint_halt = 0x0000,
    device_remote_wakeup = 0x0001,
    test_mode = 0x0002,
    _,
};

/// Standard USB Class codes.
pub const ClassCode = struct {
    pub const per_interface: u8 = 0x00;
    pub const audio: u8 = 0x01;
    pub const cdc: u8 = 0x02;
    pub const hid: u8 = 0x03;
    pub const mass_storage: u8 = 0x08;
    pub const hub: u8 = 0x09;
    pub const cdc_data: u8 = 0x0A;
    pub const app_specific: u8 = 0xFE;
    pub const vendor_specific: u8 = 0xFF;
    pub const misc: u8 = 0xEF;
};

/// USB 2.0 8-byte SETUP packet (Table 9-2).
pub const SetupPacket = struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,

    pub fn direction(self: SetupPacket) Direction {
        return if ((self.bm_request_type & 0x80) != 0) .in else .out;
    }

    pub fn requestType(self: SetupPacket) RequestType {
        return @fromBackingInt(@intCast(@as(u2, @truncate((self.bm_request_type >> 5) & 0x03))));
    }

    pub fn recipient(self: SetupPacket) Recipient {
        return @fromBackingInt(@intCast(@as(u5, @truncate(self.bm_request_type & 0x1F))));
    }

    pub fn descType(self: SetupPacket) DescriptorType {
        return @fromBackingInt(@intCast(@as(u8, @truncate(self.w_value >> 8))));
    }

    pub fn descIndex(self: SetupPacket) u8 {
        return @truncate(self.w_value & 0xFF);
    }

    pub fn encode(self: SetupPacket) [8]u8 {
        var out: [8]u8 = undefined;
        out[0] = self.bm_request_type;
        out[1] = self.b_request;
        std.mem.writeInt(u16, out[2..4], self.w_value, .little);
        std.mem.writeInt(u16, out[4..6], self.w_index, .little);
        std.mem.writeInt(u16, out[6..8], self.w_length, .little);
        return out;
    }

    pub fn decode(bytes: *const [8]u8) SetupPacket {
        return .{
            .bm_request_type = bytes[0],
            .b_request = bytes[1],
            .w_value = std.mem.readInt(u16, bytes[2..4], .little),
            .w_index = std.mem.readInt(u16, bytes[4..6], .little),
            .w_length = std.mem.readInt(u16, bytes[6..8], .little),
        };
    }
};

/// Transfer completion result shared across DCD and HCD.
pub const XferStatus = enum(u8) {
    ok = 0,
    stalled = 1,
    nak = 2,
    babble = 3,
    timeout = 4,
    cancelled = 5,
    bus_error = 6,
};

/// Common error set across the freestanding USB stack.
pub const UsbError = error{
    BufferTooSmall,
    InvalidArg,
    InvalidDescriptor,
    InvalidState,
    NotSupported,
    NotFound,
    NoResources,
    Stalled,
    Nak,
    Busy,
    Timeout,
    Disconnected,
    ProtocolError,
    IoError,
    DeviceError,
};

/// Standard USB LANGID for US English.
pub const langid_en_us: u16 = 0x0409;

/// Standard USB 2.0 BCD version number (2.00).
pub const bcd_usb_2_0: u16 = 0x0200;

/// Configuration bmAttributes flags.
pub const ConfigAttr = struct {
    pub const bus_powered: u8 = 0x80;
    pub const self_powered: u8 = 0xC0;
    pub const remote_wakeup: u8 = 0xA0;
};
