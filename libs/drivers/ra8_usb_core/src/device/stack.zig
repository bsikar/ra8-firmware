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
