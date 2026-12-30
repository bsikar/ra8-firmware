//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB 2.0 Host Stack (`HostStack`) implementing root and downstream hub port
//! enumeration, address pool management, descriptor caching, standard Chapter 9
//! control helpers, and pipe management. Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const hcd_mod = @import("../hal/hcd.zig");

const UsbError = ch9.UsbError;
const Hcd = hcd_mod.Hcd;
const PipeHandle = hcd_mod.PipeHandle;

/// Cached descriptor & topology information for an enumerated USB device.
pub const EnumeratedDevice = struct {
    pub const max_config_bytes: usize = 512;

    in_use: bool = false,
    address: u7 = 0,
    speed: ch9.Speed = .full,
    parent_hub_addr: u7 = 0, // 0 = attached directly to root port
    parent_port: u8 = 0,
    device_desc: desc.DeviceDesc = .{ .vendor_id = 0, .product_id = 0 },
    config_desc: desc.ConfigDesc = .{ .num_interfaces = 0 },
    raw_config: [max_config_bytes]u8 = @splat(0),
    raw_config_len: usize = 0,
    active_config: u8 = 0,

    pub fn configSlice(self: *const EnumeratedDevice) []const u8 {
        return self.raw_config[0..self.raw_config_len];
    }

    pub fn ep0MaxPacket(self: *const EnumeratedDevice) u16 {
        return if (self.device_desc.max_packet_size0 == 0) 8 else self.device_desc.max_packet_size0;
    }

    /// Find the first interface descriptor matching `class` (and optional subclass/protocol).
    pub fn findInterface(
        self: *const EnumeratedDevice,
        class_code: u8,
        subclass: ?u8,
        protocol: ?u8,
    ) ?desc.InterfaceDesc {
        var iter = desc.DescIter.init(self.configSlice());
        while (iter.next() catch return null) |raw| {
            if (raw.desc_type == .interface) {
                const iface = desc.InterfaceDesc.decode(raw.bytes) catch continue;
                if (iface.interface_class != class_code) continue;
                if (subclass) |sc| if (iface.interface_subclass != sc) continue;
                if (protocol) |pr| if (iface.interface_protocol != pr) continue;
                return iface;
            }
        }
        return null;
    }
};

/// Zero-allocation USB 2.0 Host Stack.
pub const HostStack = struct {
    pub const max_devices: usize = 16;

    hcd: Hcd,
    devices: [max_devices]EnumeratedDevice = @splat(.{}),
    next_addr: u7 = 1,
    initialized: bool = false,

    pub fn init(hcd: Hcd) HostStack {
        return .{ .hcd = hcd };
    }

    pub fn initInPlace(self: *HostStack, hcd: Hcd) void {
        self.* = .{ .hcd = hcd };
    }

    pub fn start(self: *HostStack) UsbError!void {
        try self.hcd.init();
        try self.hcd.portPower(true);
        self.initialized = true;
    }

    pub fn stop(self: *HostStack) void {
        self.devices = @splat(.{});
        _ = self.hcd.setBusActive(false) catch {};
        _ = self.hcd.portPower(false) catch {};
        self.hcd.deinit();
        self.initialized = false;
    }

    pub fn getDevice(self: *HostStack, addr: u7) ?*EnumeratedDevice {
        for (&self.devices) |*dev| {
            if (dev.in_use and dev.address == addr) return dev;
        }
        return null;
    }

    pub fn getDeviceConst(self: *const HostStack, addr: u7) ?*const EnumeratedDevice {
        for (&self.devices) |*dev| {
            if (dev.in_use and dev.address == addr) return dev;
        }
        return null;
    }

    pub fn activeDeviceCount(self: *const HostStack) usize {
        var count: usize = 0;
        for (&self.devices) |*dev| {
            if (dev.in_use) count += 1;
        }
        return count;
    }

    fn allocSlot(self: *HostStack) UsbError!*EnumeratedDevice {
        for (&self.devices) |*dev| {
            if (!dev.in_use) {
                dev.* = .{};
                return dev;
            }
        }
        return error.NoResources;
    }

    fn allocAddress(self: *HostStack) UsbError!u7 {
        var tries: usize = 0;
        while (tries < 127) : (tries += 1) {
            const candidate = self.next_addr;
            self.next_addr = if (self.next_addr >= 127) 1 else self.next_addr + 1;
            if (candidate != 0 and self.getDeviceConst(candidate) == null) {
                return candidate;
            }
        }
        return error.NoResources;
    }

    /// Reset and enumerate the device attached to the root hub port.
    pub fn enumerateRoot(self: *HostStack) UsbError!*EnumeratedDevice {
        if (!self.initialized) return error.InvalidState;
        const st = self.hcd.portStatus();
        if (!st.connected) return error.Disconnected;

        try self.hcd.portReset();
        try self.hcd.setBusActive(true);
        const post_reset = self.hcd.portStatus();
        return self.enumerateAtDefaultAddr(0, 0, post_reset.speed);
    }

    /// Enumerate a device behind an external hub port that has already been reset.
    pub fn enumerateDownstream(
        self: *HostStack,
        parent_hub_addr: u7,
        parent_port: u8,
        speed: ch9.Speed,
    ) UsbError!*EnumeratedDevice {
        if (!self.initialized) return error.InvalidState;
        return self.enumerateAtDefaultAddr(parent_hub_addr, parent_port, speed);
    }

    /// Standard USB 2.0 enumeration sequence starting at default address 0:
    ///   1. GET_DESCRIPTOR(Device, 8 bytes) -> discover bMaxPacketSize0
    ///   2. SET_ADDRESS(new_addr)
    ///   3. GET_DESCRIPTOR(Device, 18 bytes)
    ///   4. GET_DESCRIPTOR(Config, 9 bytes) -> discover wTotalLength
    ///   5. GET_DESCRIPTOR(Config, wTotalLength)
    ///   6. SET_CONFIGURATION(bConfigurationValue)
    fn enumerateAtDefaultAddr(
        self: *HostStack,
        parent_hub_addr: u7,
        parent_port: u8,
        speed: ch9.Speed,
    ) UsbError!*EnumeratedDevice {
        const slot = try self.allocSlot();
        const new_addr = try self.allocAddress();

        // 1. Read first 8 bytes of device descriptor at address 0.
        var dev_buf: [18]u8 = @splat(0);
        const initial_mps = speed.defaultEp0MaxPacket();
        const get_dev8 = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.device)) << 8,
            .w_index = 0,
            .w_length = 8,
        };
        const got8 = try self.hcd.controlIn(0, initial_mps, get_dev8, dev_buf[0..8]);
        if (got8.len < 8) return error.InvalidDescriptor;
        const mps0: u16 = if (dev_buf[7] == 0) initial_mps else dev_buf[7];

        // 2. Assign unique USB address.
        const set_addr = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_address),
            .w_value = new_addr,
            .w_index = 0,
            .w_length = 0,
        };
        try self.hcd.controlOut(0, mps0, set_addr, &.{});

        // 3. Read full 18-byte device descriptor at assigned address.
        const get_dev18 = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.device)) << 8,
            .w_index = 0,
            .w_length = 18,
        };
        const got18 = try self.hcd.controlIn(new_addr, mps0, get_dev18, &dev_buf);
        const parsed_dev = try desc.DeviceDesc.decode(got18);

        // 4. Read 9-byte configuration header.
        const get_cfg9 = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.configuration)) << 8,
            .w_index = 0,
            .w_length = 9,
        };
        const cfg_hdr_bytes = try self.hcd.controlIn(new_addr, mps0, get_cfg9, slot.raw_config[0..9]);
        const parsed_cfg = try desc.ConfigDesc.decode(cfg_hdr_bytes);
        if (parsed_cfg.total_length > EnumeratedDevice.max_config_bytes) return error.BufferTooSmall;

        // 5. Read complete configuration descriptor blob.
        const get_cfg_full = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.configuration)) << 8,
            .w_index = 0,
            .w_length = parsed_cfg.total_length,
        };
        const cfg_full = try self.hcd.controlIn(
            new_addr,
            mps0,
            get_cfg_full,
            slot.raw_config[0..parsed_cfg.total_length],
        );

        // 6. Activate configuration.
        const set_cfg = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_configuration),
            .w_value = parsed_cfg.configuration_value,
            .w_index = 0,
            .w_length = 0,
        };
        try self.hcd.controlOut(new_addr, mps0, set_cfg, &.{});

        slot.in_use = true;
        slot.address = new_addr;
        slot.speed = speed;
        slot.parent_hub_addr = parent_hub_addr;
        slot.parent_port = parent_port;
        slot.device_desc = parsed_dev;
        slot.config_desc = parsed_cfg;
        slot.raw_config_len = cfg_full.len;
        slot.active_config = parsed_cfg.configuration_value;
        return slot;
    }

    /// Detach a device and recursively detach any downstream hub children.
    pub fn detachDevice(self: *HostStack, addr: u7) void {
        if (addr == 0) return;
        for (&self.devices) |*dev| {
            if (dev.in_use and dev.parent_hub_addr == addr) {
                const child_addr = dev.address;
                self.detachDevice(child_addr);
            }
        }
        if (self.getDevice(addr)) |dev| {
            dev.* = .{};
        }
    }

    /// Fetch a USB String Descriptor and decode it as ASCII into `out`.
    pub fn getStringAscii(self: *HostStack, addr: u7, string_index: u8, out: []u8) UsbError!usize {
        const dev = self.getDeviceConst(addr) orelse return error.NotFound;
        if (string_index == 0) return error.InvalidArg;
        var raw_buf: [256]u8 = @splat(0);
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = (@as(u16, @backingInt(ch9.DescriptorType.string)) << 8) | string_index,
            .w_index = ch9.langid_en_us,
            .w_length = @intCast(raw_buf.len),
        };
        const raw = try self.hcd.controlIn(addr, dev.ep0MaxPacket(), setup, &raw_buf);
        return desc.decodeAsciiString(raw, out);
    }

    pub fn setInterface(self: *HostStack, addr: u7, iface: u8, alt: u8) UsbError!void {
        const dev = self.getDeviceConst(addr) orelse return error.NotFound;
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .interface),
            .b_request = @backingInt(ch9.StandardRequest.set_interface),
            .w_value = alt,
            .w_index = iface,
            .w_length = 0,
        };
        try self.hcd.controlOut(addr, dev.ep0MaxPacket(), setup, &.{});
    }

    pub fn clearEndpointHalt(self: *HostStack, addr: u7, ep_addr: ch9.EndpointAddr) UsbError!void {
        const dev = self.getDeviceConst(addr) orelse return error.NotFound;
        const setup = ch9.SetupPacket{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.clear_feature),
            .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
            .w_index = ep_addr.raw,
            .w_length = 0,
        };
        try self.hcd.controlOut(addr, dev.ep0MaxPacket(), setup, &.{});
    }

    pub fn openPipe(self: *HostStack, dev: *const EnumeratedDevice, ep: desc.EndpointDesc) UsbError!PipeHandle {
        if ((ep.max_packet_size & 0x07FF) == 0) return error.InvalidArg;
        return self.hcd.openPipe(.{
            .dev_addr = dev.address,
            .speed = dev.speed,
            .ep_addr = ep.address,
            .xfer_type = ep.transferType(),
            .max_packet_size = ep.max_packet_size,
            .interval = ep.interval,
        });
    }
};

test "HostStack.openPipe rejects wMaxPacketSize == 0" {
    const hcd_dummy = struct {
        fn init(_: *anyopaque) UsbError!void {}
        fn deinit(_: *anyopaque) void {}
        fn portPower(_: *anyopaque, _: bool) UsbError!void {}
        fn portReset(_: *anyopaque) UsbError!void {}
        fn portStatus(_: *anyopaque) hcd_mod.RootPortStatus {
            return .{};
        }
        fn setBusActive(_: *anyopaque, _: bool) UsbError!void {}
        fn openPipe(_: *anyopaque, _: hcd_mod.PipeConfig) UsbError!PipeHandle {
            return error.NoResources;
        }
        fn closePipe(_: *anyopaque, _: PipeHandle) void {}
        fn controlTransfer(_: *anyopaque, _: u7, _: u16, _: ch9.SetupPacket, _: []const u8, _: []u8) UsbError!usize {
            return 0;
        }
        fn bulkOut(_: *anyopaque, _: PipeHandle, _: []const u8) UsbError!usize {
            return 0;
        }
        fn bulkIn(_: *anyopaque, _: PipeHandle, _: []u8) UsbError!usize {
            return 0;
        }
        fn interruptOut(_: *anyopaque, _: PipeHandle, _: []const u8) UsbError!usize {
            return 0;
        }
        fn interruptIn(_: *anyopaque, _: PipeHandle, _: []u8) UsbError!usize {
            return 0;
        }
        fn isoOut(_: *anyopaque, _: PipeHandle, _: []const u8) UsbError!usize {
            return 0;
        }
        fn isoIn(_: *anyopaque, _: PipeHandle, _: []u8) UsbError!usize {
            return 0;
        }
        fn clearPipeHalt(_: *anyopaque, _: PipeHandle) UsbError!void {}
    };
    var ctx: u8 = 0;
    var hs = HostStack.init(.{
        .ptr = &ctx,
        .vtable = &.{
            .init = hcd_dummy.init,
            .deinit = hcd_dummy.deinit,
            .portPower = hcd_dummy.portPower,
            .portReset = hcd_dummy.portReset,
            .portStatus = hcd_dummy.portStatus,
            .setBusActive = hcd_dummy.setBusActive,
            .openPipe = hcd_dummy.openPipe,
            .closePipe = hcd_dummy.closePipe,
            .controlTransfer = hcd_dummy.controlTransfer,
            .bulkOut = hcd_dummy.bulkOut,
            .bulkIn = hcd_dummy.bulkIn,
            .interruptOut = hcd_dummy.interruptOut,
            .interruptIn = hcd_dummy.interruptIn,
            .isoOut = hcd_dummy.isoOut,
            .isoIn = hcd_dummy.isoIn,
            .clearPipeHalt = hcd_dummy.clearPipeHalt,
        },
    });
    const dev: EnumeratedDevice = .{ .address = 1, .speed = .full };
    const zero_ep: desc.EndpointDesc = .{
        .address = .{ .raw = 0x81 },
        .attributes = 0x02,
        .max_packet_size = 0,
        .interval = 0,
    };
    try std.testing.expectError(error.InvalidArg, hs.openPipe(&dev, zero_ep));
}
