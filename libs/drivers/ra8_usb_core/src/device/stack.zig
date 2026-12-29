//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB 2.0 Device Stack (`DeviceStack`) implementing Chapter 9 EP0 control and
//! enumeration state machine, descriptor dispatch, configuration/alt-setting
//! management, and pluggable `ClassDriver` routing. Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;
const DcdEvent = dcd_mod.DcdEvent;

/// Action returned by a `ClassDriver` when handling an EP0 SETUP request.
pub const ControlAction = union(enum) {
    unhandled: void,
    ack: void,
    stall: void,
    send_in: []const u8,
    /// Expect an EP0 OUT data stage of `usize` bytes before invoking `onControlOutData`.
    recv_out: usize,
};

/// Result of handling an EP0 OUT data stage payload.
pub const ControlOutResult = enum {
    ack,
    stall,
};

/// Pluggable USB Device Class Driver interface (vtable, zero heap allocation).
pub const ClassDriver = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        onConfigure: *const fn (ctx: *anyopaque, dcd: Dcd, config_val: u8) UsbError!void,
        onDeconfigure: *const fn (ctx: *anyopaque, dcd: Dcd) void,
        onReset: *const fn (ctx: *anyopaque, dcd: Dcd) void,
        onSetInterface: *const fn (ctx: *anyopaque, dcd: Dcd, iface: u8, alt: u8) UsbError!bool,
        onControlSetup: *const fn (
            ctx: *anyopaque,
            dcd: Dcd,
            setup: ch9.SetupPacket,
            resp_buf: []u8,
        ) ControlAction,
        onControlOutData: *const fn (
            ctx: *anyopaque,
            dcd: Dcd,
            setup: ch9.SetupPacket,
            data: []const u8,
        ) ControlOutResult,
        onXferComplete: *const fn (
            ctx: *anyopaque,
            dcd: Dcd,
            ep_addr: ch9.EndpointAddr,
            status: ch9.XferStatus,
            bytes_transferred: usize,
        ) void,
    };

    pub fn onConfigure(self: ClassDriver, dcd: Dcd, config_val: u8) UsbError!void {
        return self.vtable.onConfigure(self.ptr, dcd, config_val);
    }
    pub fn onDeconfigure(self: ClassDriver, dcd: Dcd) void {
        self.vtable.onDeconfigure(self.ptr, dcd);
    }
    pub fn onReset(self: ClassDriver, dcd: Dcd) void {
        self.vtable.onReset(self.ptr, dcd);
    }
    pub fn onSetInterface(self: ClassDriver, dcd: Dcd, iface: u8, alt: u8) UsbError!bool {
        return self.vtable.onSetInterface(self.ptr, dcd, iface, alt);
    }
    pub fn onControlSetup(
        self: ClassDriver,
        dcd: Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) ControlAction {
        return self.vtable.onControlSetup(self.ptr, dcd, setup, resp_buf);
    }
    pub fn onControlOutData(
        self: ClassDriver,
        dcd: Dcd,
        setup: ch9.SetupPacket,
        data: []const u8,
    ) ControlOutResult {
        return self.vtable.onControlOutData(self.ptr, dcd, setup, data);
    }
    pub fn onXferComplete(
        self: ClassDriver,
        dcd: Dcd,
        ep_addr: ch9.EndpointAddr,
        status: ch9.XferStatus,
        bytes: usize,
    ) void {
        self.vtable.onXferComplete(self.ptr, dcd, ep_addr, status, bytes);
    }
};

/// Static descriptor & capability configuration for a `DeviceStack`.
pub const DeviceConfig = struct {
    device_desc: desc.DeviceDesc,
    config_desc: []const u8,
    langid: u16 = ch9.langid_en_us,
    /// 1-indexed USB string table (`strings[0]` corresponds to string index 1).
    strings: []const []const u8 = &.{},
    self_powered: bool = false,
    remote_wakeup_capable: bool = false,
    /// Optional USB 2.0 High-Speed Device Qualifier descriptor (stalls if null).
    device_qualifier: ?desc.DeviceQualifierDesc = null,
    /// Optional USB 2.0 Other Speed Configuration descriptor (stalls if null).
    other_speed_config_desc: ?[]const u8 = null,
};

const PendingControlOut = struct {
    class_idx: usize,
    setup: ch9.SetupPacket,
    expected_len: usize,
};

/// Freestanding USB 2.0 Device Stack (zero heap allocation).
pub const DeviceStack = struct {
    pub const max_classes: usize = 8;
    pub const max_interfaces: usize = 16;
    pub const ep0_buf_size: usize = 512;

    dcd: Dcd,
    cfg: DeviceConfig,
    state: ch9.DeviceState = .detached,
    prev_state: ch9.DeviceState = .detached,
    address: u7 = 0,
    active_config: u8 = 0,
    remote_wakeup_enabled: bool = false,
    configured_ep_in: u16 = 0,
    configured_ep_out: u16 = 0,
    alt_settings: [max_interfaces]u8 = @splat(0),
    classes: [max_classes]?ClassDriver = @splat(null),
    class_count: usize = 0,
    ep0_buf: [ep0_buf_size]u8 = @splat(0),
    pending_out: ?PendingControlOut = null,

    pub fn init(dcd: Dcd, cfg: DeviceConfig) DeviceStack {
        return .{ .dcd = dcd, .cfg = cfg };
    }

    pub fn registerClass(self: *DeviceStack, driver: ClassDriver) UsbError!void {
        if (self.class_count >= max_classes) return error.NoResources;
        self.classes[self.class_count] = driver;
        self.class_count += 1;
    }

    pub fn start(self: *DeviceStack) UsbError!void {
        try self.dcd.init();
        self.state = .powered;
        try self.dcd.attach(true);
        self.state = .attached;
    }

    pub fn stop(self: *DeviceStack) void {
        self.deconfigureAll();
        _ = self.dcd.attach(false) catch {};
        self.dcd.deinit();
        self.state = .detached;
        self.address = 0;
        self.active_config = 0;
        self.remote_wakeup_enabled = false;
        self.configured_ep_in = 0;
        self.configured_ep_out = 0;
        self.pending_out = null;
    }

    /// Trigger USB remote wakeup signaling while suspended and enabled by host.
    pub fn triggerRemoteWakeup(self: *DeviceStack) UsbError!void {
        if (self.state != .suspended) return error.InvalidState;
        if (!self.cfg.remote_wakeup_capable or !self.remote_wakeup_enabled) {
            return error.InvalidState;
        }
        try self.dcd.remoteWakeup();
    }

    /// Returns whether non-zero endpoint `ep_addr` is currently configured.
    pub fn isEndpointConfigured(self: *const DeviceStack, ep_addr: ch9.EndpointAddr) bool {
        const ep_num = ep_addr.num();
        if (ep_num == 0) return true;
        const bit = @as(u16, 1) << ep_num;
        return if (ep_addr.isIn())
            (self.configured_ep_in & bit) != 0
        else
            (self.configured_ep_out & bit) != 0;
    }

    /// Drain all currently pending events from the DCD.
    pub fn poll(self: *DeviceStack) UsbError!usize {
        var handled: usize = 0;
        while (self.dcd.pollEvent()) |ev| {
            try self.handleEvent(ev);
            handled += 1;
        }
        return handled;
    }

    /// Process a single event delivered by the DCD.
    pub fn handleEvent(self: *DeviceStack, ev: DcdEvent) UsbError!void {
        switch (ev) {
            .bus_reset => {
                self.deconfigureAll();
                self.address = 0;
                self.active_config = 0;
                self.remote_wakeup_enabled = false;
                self.configured_ep_in = 0;
                self.configured_ep_out = 0;
                self.alt_settings = @splat(0);
                self.pending_out = null;
                self.state = .default;
                for (0..self.class_count) |i| {
                    if (self.classes[i]) |drv| drv.onReset(self.dcd);
                }
            },
            .suspend_bus => {
                if (self.state != .suspended) {
                    self.prev_state = self.state;
                    self.state = .suspended;
                }
            },
            .resume_bus => {
                if (self.state == .suspended) {
                    self.state = self.prev_state;
                }
            },
            .vbus_change => |present| {
                if (!present) {
                    self.deconfigureAll();
                    self.state = .detached;
                } else if (self.state == .detached) {
                    self.state = .powered;
                }
            },
            .sof => {},
            .setup => |setup| {
                self.pending_out = null;
                try self.handleSetup(setup);
            },
            .xfer_complete => |xc| {
                if (xc.ep_addr.num() == 0) {
                    try self.handleEp0XferComplete(xc);
                } else {
                    for (0..self.class_count) |i| {
                        if (self.classes[i]) |drv| {
                            drv.onXferComplete(self.dcd, xc.ep_addr, xc.status, xc.bytes_transferred);
                        }
                    }
                }
            },
        }
    }

    fn deconfigureAll(self: *DeviceStack) void {
        if (self.active_config == 0) return;
        for (0..self.class_count) |i| {
            if (self.classes[i]) |drv| drv.onDeconfigure(self.dcd);
        }
        var ep_n: u4 = 1;
        while (ep_n != 0) : (ep_n +%= 1) {
            const bit = @as(u16, 1) << ep_n;
            if ((self.configured_ep_in & bit) != 0) {
                self.dcd.unconfigureEndpoint(ch9.EndpointAddr.init(ep_n, .in)) catch {};
            }
            if ((self.configured_ep_out & bit) != 0) {
                self.dcd.unconfigureEndpoint(ch9.EndpointAddr.init(ep_n, .out)) catch {};
            }
        }
        self.configured_ep_in = 0;
        self.configured_ep_out = 0;
        self.active_config = 0;
        self.alt_settings = @splat(0);
    }

    fn handleEp0XferComplete(self: *DeviceStack, xc: dcd_mod.XferComplete) UsbError!void {
        if (xc.ep_addr.isOut()) {
            if (self.pending_out) |po| {
                self.pending_out = null;
                if (xc.status != .ok) {
                    try self.dcd.ep0Stall();
                    return;
                }
                const payload = self.ep0_buf[0..@min(xc.bytes_transferred, po.expected_len)];
                if (self.classes[po.class_idx]) |drv| {
                    const res = drv.onControlOutData(self.dcd, po.setup, payload);
                    switch (res) {
                        .ack => try self.dcd.ep0StatusAck(),
                        .stall => try self.dcd.ep0Stall(),
                    }
                } else {
                    try self.dcd.ep0Stall();
                }
            }
        }
    }

    fn handleSetup(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        switch (setup.requestType()) {
            .standard => try self.handleStandardSetup(setup),
            .class, .vendor => try self.dispatchClassSetup(setup),
            .reserved => try self.dcd.ep0Stall(),
        }
    }

    fn handleStandardSetup(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        const req: ch9.StandardRequest = @fromBackingInt(@intCast(setup.b_request));
        switch (req) {
            .get_status => try self.handleGetStatus(setup),
            .clear_feature => try self.handleFeature(setup, false),
            .set_feature => try self.handleFeature(setup, true),
            .set_address => try self.handleSetAddress(setup),
            .get_descriptor => try self.handleGetDescriptor(setup),
            .get_configuration => try self.handleGetConfiguration(setup),
            .set_configuration => try self.handleSetConfiguration(setup),
            .get_interface => try self.handleGetInterface(setup),
            .set_interface => try self.handleSetInterface(setup),
            else => try self.dcd.ep0Stall(),
        }
    }

    fn handleGetStatus(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        if (setup.direction() != .in or setup.w_value != 0 or setup.w_length < 2) {
            try self.dcd.ep0Stall();
            return;
        }
        var status: u16 = 0;
        switch (setup.recipient()) {
            .device => {
                if (setup.w_index != 0) {
                    try self.dcd.ep0Stall();
                    return;
                }
                if (self.cfg.self_powered) status |= 0x0001;
                if (self.remote_wakeup_enabled) status |= 0x0002;
            },
            .interface => {
                if (self.state != .configured or setup.w_index > 0xFF) {
                    try self.dcd.ep0Stall();
                    return;
                }
                const iface: u8 = @truncate(setup.w_index);
                if (!self.hasInterfaceAlt(iface, 0)) {
                    try self.dcd.ep0Stall();
                    return;
                }
                status = 0;
            },
            .endpoint => {
                if (setup.w_index > 0xFF) {
                    try self.dcd.ep0Stall();
                    return;
                }
                const ep_addr = ch9.EndpointAddr{ .raw = @truncate(setup.w_index) };
                if (ep_addr.num() != 0) {
                    if (self.state != .configured or !self.isEndpointConfigured(ep_addr)) {
                        try self.dcd.ep0Stall();
                        return;
                    }
                    if (self.dcd.isStalled(ep_addr)) status |= 0x0001;
                }
            },
            else => {
                try self.dcd.ep0Stall();
                return;
            },
        }
        std.mem.writeInt(u16, self.ep0_buf[0..2], status, .little);
        try self.dcd.ep0Send(self.ep0_buf[0..2]);
    }

    fn handleFeature(self: *DeviceStack, setup: ch9.SetupPacket, set: bool) UsbError!void {
        if (setup.direction() != .out or setup.w_length != 0) {
            try self.dcd.ep0Stall();
            return;
        }
        const feature: ch9.FeatureSelector = @fromBackingInt(@intCast(setup.w_value));
        switch (setup.recipient()) {
            .device => {
                if (setup.w_index == 0 and feature == .device_remote_wakeup and self.cfg.remote_wakeup_capable) {
                    self.remote_wakeup_enabled = set;
                    try self.dcd.ep0StatusAck();
                    return;
                }
            },
            .endpoint => {
                if (feature == .endpoint_halt and setup.w_index <= 0xFF) {
                    const ep_addr = ch9.EndpointAddr{ .raw = @truncate(setup.w_index) };
                    if (ep_addr.num() != 0 and self.state == .configured and self.isEndpointConfigured(ep_addr)) {
                        if (set) {
                            self.dcd.stallEndpoint(ep_addr) catch {
                                try self.dcd.ep0Stall();
                                return;
                            };
                        } else {
                            self.dcd.clearStall(ep_addr) catch {
                                try self.dcd.ep0Stall();
                                return;
                            };
                        }
                        try self.dcd.ep0StatusAck();
                        return;
                    }
                }
            },
            else => {},
        }
        try self.dcd.ep0Stall();
    }

    fn handleSetAddress(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        // USB 2.0 sec 9.4.6: SET_ADDRESS is only valid in Default or Address state.
        if (setup.direction() != .out or setup.recipient() != .device or
            setup.w_value > 127 or setup.w_index != 0 or setup.w_length != 0 or
            self.state == .configured)
        {
            try self.dcd.ep0Stall();
            return;
        }
        const new_addr: u7 = @intCast(setup.w_value);
        self.address = new_addr;
        try self.dcd.setAddress(new_addr);
        try self.dcd.ep0StatusAck();
        self.state = if (new_addr == 0) .default else .address;
    }

    fn handleGetDescriptor(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        if (setup.direction() != .in) {
            try self.dcd.ep0Stall();
            return;
        }
        // Interface-recipient GET_DESCRIPTOR (e.g. HID 0x21 / HID Report 0x22)
        // is delegated to class drivers first.
        if (setup.recipient() == .interface) {
            try self.dispatchClassSetup(setup);
            return;
        }

        const dtype = setup.descType();
        const dindex = setup.descIndex();
        switch (dtype) {
            .device => {
                const len = try self.cfg.device_desc.encode(&self.ep0_buf);
                try self.dcd.ep0Send(self.ep0_buf[0..@min(len, setup.w_length)]);
            },
            .configuration => {
                if (dindex != 0) {
                    try self.dcd.ep0Stall();
                    return;
                }
                const send_len = @min(self.cfg.config_desc.len, setup.w_length);
                try self.dcd.ep0Send(self.cfg.config_desc[0..send_len]);
            },
            .string => {
                if (dindex == 0) {
                    const len = try desc.encodeLangId(self.cfg.langid, &self.ep0_buf);
                    try self.dcd.ep0Send(self.ep0_buf[0..@min(len, setup.w_length)]);
                    return;
                }
                const str_idx: usize = dindex - 1;
                if (str_idx >= self.cfg.strings.len) {
                    try self.dcd.ep0Stall();
                    return;
                }
                const len = try desc.encodeAsciiString(self.cfg.strings[str_idx], &self.ep0_buf);
                try self.dcd.ep0Send(self.ep0_buf[0..@min(len, setup.w_length)]);
            },
            .device_qualifier => {
                if (self.cfg.device_qualifier) |dq| {
                    const len = try dq.encode(&self.ep0_buf);
                    try self.dcd.ep0Send(self.ep0_buf[0..@min(len, setup.w_length)]);
                } else {
                    try self.dcd.ep0Stall();
                }
            },
            .other_speed_config => {
                if (dindex == 0) {
                    if (self.cfg.other_speed_config_desc) |osc| {
                        try self.dcd.ep0Send(osc[0..@min(osc.len, setup.w_length)]);
                        return;
                    }
                }
                try self.dcd.ep0Stall();
            },
            else => {
                // Allow class drivers (such as Hub 0x29) to serve class descriptors.
                try self.dispatchClassSetup(setup);
            },
        }
    }

    fn handleGetConfiguration(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        if (setup.direction() != .in or setup.w_value != 0 or setup.w_index != 0 or setup.w_length < 1) {
            try self.dcd.ep0Stall();
            return;
        }
        self.ep0_buf[0] = self.active_config;
        try self.dcd.ep0Send(self.ep0_buf[0..1]);
    }

    fn handleSetConfiguration(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        if (setup.direction() != .out or setup.recipient() != .device or
            setup.w_index != 0 or setup.w_length != 0 or setup.w_value > 0xFF or
            (self.state != .address and self.state != .configured))
        {
            try self.dcd.ep0Stall();
            return;
        }
        const req_cfg: u8 = @truncate(setup.w_value & 0xFF);
        if (req_cfg == 0) {
            self.deconfigureAll();
            self.state = if (self.address == 0) .default else .address;
            try self.dcd.ep0StatusAck();
            return;
        }

        const parsed_cfg = desc.ConfigDesc.decode(self.cfg.config_desc) catch {
            try self.dcd.ep0Stall();
            return;
        };
        if (req_cfg != parsed_cfg.configuration_value) {
            try self.dcd.ep0Stall();
            return;
        }

        // Deconfigure previous active config if re-configuring.
        if (self.active_config != 0) {
            self.deconfigureAll();
        }

        // Walk configuration descriptor and configure all alt-setting 0 endpoints.
        try self.configureAltZeroEndpoints();
        self.active_config = req_cfg;
        self.alt_settings = @splat(0);
        self.state = .configured;

        for (0..self.class_count) |i| {
            if (self.classes[i]) |drv| {
                drv.onConfigure(self.dcd, req_cfg) catch {
                    self.deconfigureAll();
                    self.state = .address;
                    try self.dcd.ep0Stall();
                    return;
                };
            }
        }
        try self.dcd.ep0StatusAck();
    }

    fn configureAltZeroEndpoints(self: *DeviceStack) UsbError!void {
        var iter = desc.DescIter.init(self.cfg.config_desc);
        var current_alt: u8 = 0;
        while (try iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface => {
                    const iface = try desc.InterfaceDesc.decode(raw.bytes);
                    current_alt = iface.alternate_setting;
                },
                .endpoint => {
                    if (current_alt == 0) {
                        const ep = try desc.EndpointDesc.decode(raw.bytes);
                        try self.dcd.configureEndpoint(.{
                            .addr = ep.address,
                            .xfer_type = ep.transferType(),
                            .max_packet_size = ep.max_packet_size,
                            .interval = ep.interval,
                        });
                        self.markEndpointConfigured(ep.address, true);
                    }
                },
                else => {},
            }
        }
    }

    fn handleGetInterface(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        if (setup.recipient() != .interface or setup.direction() != .in or
            setup.w_value != 0 or setup.w_length < 1)
        {
            try self.dcd.ep0Stall();
            return;
        }
        const iface: usize = setup.w_index;
        if (iface >= max_interfaces or self.state != .configured or
            !self.hasInterfaceAlt(@intCast(iface), 0))
        {
            try self.dcd.ep0Stall();
            return;
        }
        self.ep0_buf[0] = self.alt_settings[iface];
        try self.dcd.ep0Send(self.ep0_buf[0..1]);
    }

    fn handleSetInterface(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        if (setup.direction() != .out or setup.recipient() != .interface or
            setup.w_length != 0 or setup.w_index > 0xFF or setup.w_value > 0xFF or
            self.state != .configured)
        {
            try self.dcd.ep0Stall();
            return;
        }
        const iface: u8 = @truncate(setup.w_index & 0xFF);
        const alt: u8 = @truncate(setup.w_value & 0xFF);
        if (iface >= max_interfaces) {
            try self.dcd.ep0Stall();
            return;
        }

        // Verify the requested (iface, alt) exists in the configuration descriptor.
        if (!self.hasInterfaceAlt(iface, alt)) {
            try self.dcd.ep0Stall();
            return;
        }

        try self.applyInterfaceAltEndpoints(iface, alt);
        self.alt_settings[iface] = alt;
        for (0..self.class_count) |i| {
            if (self.classes[i]) |drv| {
                _ = drv.onSetInterface(self.dcd, iface, alt) catch {
                    try self.dcd.ep0Stall();
                    return;
                };
            }
        }
        try self.dcd.ep0StatusAck();
    }

    fn hasInterfaceAlt(self: *const DeviceStack, iface: u8, alt: u8) bool {
        var iter = desc.DescIter.init(self.cfg.config_desc);
        while (iter.next() catch return false) |raw| {
            if (raw.desc_type == .interface) {
                const d = desc.InterfaceDesc.decode(raw.bytes) catch return false;
                if (d.interface_number == iface and d.alternate_setting == alt) return true;
            }
        }
        return false;
    }

    fn markEndpointConfigured(self: *DeviceStack, addr: ch9.EndpointAddr, active: bool) void {
        const ep_num = addr.num();
        if (ep_num == 0) return;
        const bit = @as(u16, 1) << ep_num;
        if (addr.isIn()) {
            if (active) self.configured_ep_in |= bit else self.configured_ep_in &= ~bit;
        } else {
            if (active) self.configured_ep_out |= bit else self.configured_ep_out &= ~bit;
        }
    }

    fn applyInterfaceAltEndpoints(self: *DeviceStack, iface: u8, target_alt: u8) UsbError!void {
        const prev_alt = self.alt_settings[iface];
        // First unconfigure endpoints belonging to the previous alternate setting.
        var un_iter = desc.DescIter.init(self.cfg.config_desc);
        var in_prev_iface = false;
        var cur_alt: u8 = 0;
        while (try un_iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface => {
                    const d = try desc.InterfaceDesc.decode(raw.bytes);
                    in_prev_iface = (d.interface_number == iface);
                    cur_alt = d.alternate_setting;
                },
                .endpoint => {
                    if (in_prev_iface and cur_alt == prev_alt) {
                        const ep = try desc.EndpointDesc.decode(raw.bytes);
                        self.dcd.unconfigureEndpoint(ep.address) catch {};
                        self.markEndpointConfigured(ep.address, false);
                    }
                },
                else => {},
            }
        }
        // Then configure all endpoints for the target alternate setting (resets halts).
        var iter = desc.DescIter.init(self.cfg.config_desc);
        var in_target_iface = false;
        var current_alt: u8 = 0;
        while (try iter.next()) |raw| {
            switch (raw.desc_type) {
                .interface => {
                    const d = try desc.InterfaceDesc.decode(raw.bytes);
                    in_target_iface = (d.interface_number == iface);
                    current_alt = d.alternate_setting;
                },
                .endpoint => {
                    if (in_target_iface and current_alt == target_alt) {
                        const ep = try desc.EndpointDesc.decode(raw.bytes);
                        try self.dcd.configureEndpoint(.{
                            .addr = ep.address,
                            .xfer_type = ep.transferType(),
                            .max_packet_size = ep.max_packet_size,
                            .interval = ep.interval,
                        });
                        self.markEndpointConfigured(ep.address, true);
                    }
                },
                else => {},
            }
        }
    }

    fn dispatchClassSetup(self: *DeviceStack, setup: ch9.SetupPacket) UsbError!void {
        for (0..self.class_count) |i| {
            if (self.classes[i]) |drv| {
                const action = drv.onControlSetup(self.dcd, setup, &self.ep0_buf);
                switch (action) {
                    .unhandled => continue,
                    .ack => {
                        try self.dcd.ep0StatusAck();
                        return;
                    },
                    .stall => {
                        try self.dcd.ep0Stall();
                        return;
                    },
                    .send_in => |payload| {
                        const n = @min(payload.len, setup.w_length);
                        try self.dcd.ep0Send(payload[0..n]);
                        return;
                    },
                    .recv_out => |expected| {
                        if (expected > self.ep0_buf.len or expected > setup.w_length) {
                            try self.dcd.ep0Stall();
                            return;
                        }
                        self.pending_out = .{
                            .class_idx = i,
                            .setup = setup,
                            .expected_len = expected,
                        };
                        try self.dcd.ep0Receive(self.ep0_buf[0..expected]);
                        return;
                    },
                }
            }
        }
        try self.dcd.ep0Stall();
    }
};

test {
    _ = ch9_conformance_tests;
}

const ch9_conformance_tests = struct {
    const usb = @import("../root.zig");
    const dev_stack = usb.device.stack;
    const cdc = usb.device.cdc_acm;
    const host_stack = usb.host.stack;
    const wire = usb.sim.wire_bus;

    fn makeCdcDeviceFixture(
        bus: *wire.WireBus,
        cdc_dev: *cdc.CdcAcmDevice,
        cfg_buf: *[128]u8,
        remote_wakeup_capable: bool,
        self_powered: bool,
        with_hs_qual: bool,
    ) !dev_stack.DeviceStack {
        var w = desc.DescWriter.init(cfg_buf);
        var attrs: u8 = ch9.ConfigAttr.bus_powered;
        if (self_powered) attrs |= 0x40;
        if (remote_wakeup_capable) attrs |= 0x20;
        try w.beginConfig(.{
            .num_interfaces = 2,
            .configuration_value = 1,
            .attributes = attrs,
        });
        try cdc_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        const strings = [_][]const u8{ "RA8 Labs", "Ch9 Test Device", "SN-CH9" };
        return dev_stack.DeviceStack.init(bus.rootNode().dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
                .vendor_id = 0x045B,
                .product_id = 0x9001,
            },
            .config_desc = w.written(),
            .strings = &strings,
            .self_powered = self_powered,
            .remote_wakeup_capable = remote_wakeup_capable,
            .device_qualifier = if (with_hs_qual) desc.DeviceQualifierDesc{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
            } else null,
        });
    }

    test "Chapter 9 addressing, config transitions, and invalid-state STALL recovery" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        var cdc_dev = cdc.CdcAcmDevice.init(.{});
        var cfg_buf: [128]u8 = undefined;
        var dstack = try makeCdcDeviceFixture(&bus, &cdc_dev, &cfg_buf, true, true, true);
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();
        try std.testing.expectEqual(ch9.DeviceState.attached, dstack.state);

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();

        // Reset root port -> Default state at address 0.
        try hstack.hcd.portReset();
        try hstack.hcd.setBusActive(true);
        try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
        try std.testing.expectEqual(@as(u7, 0), dstack.address);

        // In Default state: SET_CONFIGURATION(1) must STALL per USB 2.0 sec 9.4.7.
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(0, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_configuration),
            .w_value = 1,
            .w_index = 0,
            .w_length = 0,
        }, &.{}));
        try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);

        // Protocol STALL recovery: very next valid GET_DESCRIPTOR(Device) succeeds.
        var dev_raw: [18]u8 = undefined;
        const got_dev = try hstack.hcd.controlIn(0, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.device)) << 8,
            .w_index = 0,
            .w_length = 18,
        }, &dev_raw);
        try std.testing.expectEqual(@as(usize, 18), got_dev.len);

        // Invalid SET_ADDRESS (>127 or non-zero wIndex) stalls; valid SET_ADDRESS(5) moves to Address.
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(0, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_address),
            .w_value = 128,
            .w_index = 0,
            .w_length = 0,
        }, &.{}));
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(0, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_address),
            .w_value = 5,
            .w_index = 1,
            .w_length = 0,
        }, &.{}));
        try hstack.hcd.controlOut(0, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_address),
            .w_value = 5,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(ch9.DeviceState.address, dstack.state);
        try std.testing.expectEqual(@as(u7, 5), dstack.address);

        // In Address state: GET_CONFIGURATION returns 0; GET_INTERFACE and non-EP0 GET_STATUS stall.
        var cfg_val: [1]u8 = .{0xFF};
        _ = try hstack.hcd.controlIn(5, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_configuration),
            .w_value = 0,
            .w_index = 0,
            .w_length = 1,
        }, &cfg_val);
        try std.testing.expectEqual(@as(u8, 0), cfg_val[0]);

        var dummy2: [2]u8 = undefined;
        try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(5, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .interface),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = 0,
            .w_length = 2,
        }, &dummy2));
        try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(5, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = cdc_dev.cfg.ep_in.raw,
            .w_length = 2,
        }, &dummy2));
        // EP0 GET_STATUS is allowed in Address state and returns 0.
        _ = try hstack.hcd.controlIn(5, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = 0,
            .w_length = 2,
        }, &dummy2);
        try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, &dummy2, .little));

        // Device Qualifier descriptor roundtrip (USB 2.0 sec 9.6.2).
        var dq_raw: [10]u8 = undefined;
        const got_dq = try hstack.hcd.controlIn(5, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.device_qualifier)) << 8,
            .w_index = 0,
            .w_length = 10,
        }, &dq_raw);
        const dq = try desc.DeviceQualifierDesc.decode(got_dq);
        try std.testing.expectEqual(@as(u8, ch9.ClassCode.misc), dq.device_class);

        // SET_ADDRESS(0) from Address state returns to Default state, then re-address to 7.
        try hstack.hcd.controlOut(5, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_address),
            .w_value = 0,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
        try hstack.hcd.controlOut(0, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_address),
            .w_value = 7,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(ch9.DeviceState.address, dstack.state);

        // SET_CONFIGURATION(1) moves to Configured state; SET_ADDRESS now stalls!
        try hstack.hcd.controlOut(7, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_configuration),
            .w_value = 1,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);
        try std.testing.expect(cdc_dev.configured);

        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(7, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_address),
            .w_value = 8,
            .w_index = 0,
            .w_length = 0,
        }, &.{}));
        try std.testing.expectEqual(@as(u7, 7), dstack.address);

        // SET_CONFIGURATION(0) deconfigures classes & endpoints and returns to Address state.
        try hstack.hcd.controlOut(7, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_configuration),
            .w_value = 0,
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        try std.testing.expectEqual(ch9.DeviceState.address, dstack.state);
        try std.testing.expect(!cdc_dev.configured);
        try std.testing.expect(!dstack.isEndpointConfigured(cdc_dev.cfg.ep_in));
    }

    test "Chapter 9 endpoint HALT STALL recovery and unconfigured endpoint rejection" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        var cdc_dev = cdc.CdcAcmDevice.init(.{});
        var cfg_buf: [128]u8 = undefined;
        var dstack = try makeCdcDeviceFixture(&bus, &cdc_dev, &cfg_buf, false, false, false);
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();

        // Non-HS device stalls GET_DESCRIPTOR(DEVICE_QUALIFIER).
        var dq_buf: [10]u8 = undefined;
        try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
            .w_value = @as(u16, @backingInt(ch9.DescriptorType.device_qualifier)) << 8,
            .w_index = 0,
            .w_length = 10,
        }, &dq_buf));

        // Unconfigured endpoint (EP9 IN) and non-existent interface (9) must STALL.
        var st2: [2]u8 = undefined;
        try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = ch9.EndpointAddr.init(9, .in).raw,
            .w_length = 2,
        }, &st2));
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
            .w_index = ch9.EndpointAddr.init(9, .in).raw,
            .w_length = 0,
        }, &.{}));
        try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .interface),
            .b_request = @backingInt(ch9.StandardRequest.get_interface),
            .w_value = 0,
            .w_index = 9,
            .w_length = 1,
        }, st2[0..1]));

        // Open Bulk OUT pipe to CDC, verify normal write, halt EP, observe Stalled, clear halt, verify recovery.
        const bulk_out = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .ep_addr = cdc_dev.cfg.ep_out,
            .xfer_type = .bulk,
            .max_packet_size = 64,
        });
        _ = try hstack.hcd.bulkOut(bulk_out, "pre");

        try hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
            .w_index = cdc_dev.cfg.ep_out.raw,
            .w_length = 0,
        }, &.{});
        try std.testing.expectError(error.Stalled, hstack.hcd.bulkOut(bulk_out, "blocked"));

        _ = try hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = cdc_dev.cfg.ep_out.raw,
            .w_length = 2,
        }, &st2);
        try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, &st2, .little));

        try hstack.clearEndpointHalt(dev.address, cdc_dev.cfg.ep_out);
        _ = try hstack.hcd.bulkOut(bulk_out, "post");

        var rx: [16]u8 = undefined;
        const n = cdc_dev.read(node.dcd(), &rx);
        try std.testing.expectEqualStrings("prepost", rx[0..n]);

        // Non-remote-wakeup-capable device stalls SET_FEATURE(DEVICE_REMOTE_WAKEUP).
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(ch9.FeatureSelector.device_remote_wakeup),
            .w_index = 0,
            .w_length = 0,
        }, &.{}));
    }

    test "Chapter 9 suspend, host resume, and remote wakeup state-machine gating" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        var cdc_dev = cdc.CdcAcmDevice.init(.{});
        var cfg_buf: [128]u8 = undefined;
        var dstack = try makeCdcDeviceFixture(&bus, &cdc_dev, &cfg_buf, true, true, false);
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();

        // GET_STATUS(device) reports self-powered (bit 0) only initially.
        var st_buf: [2]u8 = undefined;
        _ = try hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = 0,
            .w_length = 2,
        }, &st_buf);
        try std.testing.expectEqual(@as(u16, 0x0001), std.mem.readInt(u16, &st_buf, .little));

        // Remote wakeup refused while not suspended and while not enabled.
        try std.testing.expectError(error.InvalidState, dstack.triggerRemoteWakeup());
        try node.suspendOnBus();
        try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
        try std.testing.expectError(error.InvalidState, dstack.triggerRemoteWakeup());

        // Host resumes -> returns cleanly to Configured state.
        try node.resumeOnBus();
        try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);

        // Enable remote wakeup via SET_FEATURE -> GET_STATUS reflects bits 0 & 1 (0x0003).
        try hstack.hcd.controlOut(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_feature),
            .w_value = @backingInt(ch9.FeatureSelector.device_remote_wakeup),
            .w_index = 0,
            .w_length = 0,
        }, &.{});
        _ = try hstack.hcd.controlIn(dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.get_status),
            .w_value = 0,
            .w_index = 0,
            .w_length = 2,
        }, &st_buf);
        try std.testing.expectEqual(@as(u16, 0x0003), std.mem.readInt(u16, &st_buf, .little));

        // Suspend -> device signals remote wakeup -> resumes to Configured state!
        try bus.suspendAll();
        try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
        try dstack.triggerRemoteWakeup();
        try std.testing.expect(node.remote_wakeup_signaled);
        try std.testing.expectEqual(@as(u32, 1), node.remote_wakeup_count);
        try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);

        // Bus reset clears remote_wakeup_enabled and transitions to Default state.
        try node.resetOnBus();
        try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
        try std.testing.expect(!dstack.remote_wakeup_enabled);

        // Suspend from Default state preserves Default on resume.
        try node.suspendOnBus();
        try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
        try node.resumeOnBus();
        try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
    }

    test "adversarial Ch9: SET_CONFIGURATION/SET_INTERFACE reject high-byte truncation and wrong direction" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        var cdc_dev = cdc.CdcAcmDevice.init(.{});
        var cfg_buf: [128]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
        try cdc_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x1209, .product_id = 0x4551 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const enum_dev = try hstack.enumerateRoot();

        // SET_CONFIGURATION with w_value=0x0101 (> 0xFF) must STALL instead of truncating to 1.
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
            .b_request = @backingInt(ch9.StandardRequest.set_configuration),
            .w_value = 0x0101,
            .w_index = 0,
            .w_length = 0,
        }, &.{}));

        // SET_INTERFACE with w_index=0x0100 or w_value=0x0100 or IN direction must STALL.
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .interface),
            .b_request = @backingInt(ch9.StandardRequest.set_interface),
            .w_value = 0,
            .w_index = 0x0100,
            .w_length = 0,
        }, &.{}));
        try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .standard, .interface),
            .b_request = @backingInt(ch9.StandardRequest.set_interface),
            .w_value = 0x0100,
            .w_index = 0,
            .w_length = 0,
        }, &.{}));
        var tmp: [4]u8 = undefined;
        try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .standard, .interface),
            .b_request = @backingInt(ch9.StandardRequest.set_interface),
            .w_value = 0,
            .w_index = 0,
            .w_length = 0,
        }, &tmp));
    }
};
