//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-agnostic USB Device Controller Driver (`Dcd`) trait interface.
//! Modeled to bind cleanly to RA8D2 USBFS/USBHS (`ra8_usb_device.h`) as well as
//! deterministic in-memory wire-loopback harnesses. Zero heap allocation.

const ch9 = @import("../core/ch9.zig");

pub const UsbError = ch9.UsbError;

/// Events delivered from the Device Controller to `DeviceStack.handleEvent`.
pub const DcdEvent = union(enum) {
    bus_reset: ch9.Speed,
    suspend_bus: void,
    resume_bus: void,
    vbus_change: bool,
    sof: u16,
    setup: ch9.SetupPacket,
    /// Transfer completion on EP0 or any non-control endpoint.
    xfer_complete: XferComplete,
};

pub const XferComplete = struct {
    ep_addr: ch9.EndpointAddr,
    status: ch9.XferStatus,
    bytes_transferred: usize,
};

/// Hardware-agnostic Device Controller Driver trait (type-erased vtable).
pub const Dcd = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        init: *const fn (ctx: *anyopaque) UsbError!void,
        deinit: *const fn (ctx: *anyopaque) void,
        attach: *const fn (ctx: *anyopaque, attached: bool) UsbError!void,
        getSpeed: *const fn (ctx: *anyopaque) ch9.Speed,
        /// Program USB device address (hardware may commit after EP0 status stage).
        setAddress: *const fn (ctx: *anyopaque, address: u7) UsbError!void,
        configureEndpoint: *const fn (ctx: *anyopaque, cfg: ch9.EndpointConfig) UsbError!void,
        unconfigureEndpoint: *const fn (ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void,
        stallEndpoint: *const fn (ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void,
        clearStall: *const fn (ctx: *anyopaque, addr: ch9.EndpointAddr) UsbError!void,
        isStalled: *const fn (ctx: *anyopaque, addr: ch9.EndpointAddr) bool,
        /// Queue an IN (device -> host) transfer on a non-zero endpoint.
        queueIn: *const fn (ctx: *anyopaque, addr: ch9.EndpointAddr, data: []const u8) UsbError!void,
        /// Arm an OUT (host -> device) receive buffer on a non-zero endpoint.
        queueOut: *const fn (ctx: *anyopaque, addr: ch9.EndpointAddr, buf: []u8) UsbError!void,
        /// Send EP0 control IN data stage followed by status stage.
        ep0Send: *const fn (ctx: *anyopaque, data: []const u8) UsbError!void,
        /// Arm EP0 control OUT data stage into `buf`.
        ep0Receive: *const fn (ctx: *anyopaque, buf: []u8) UsbError!void,
        /// Send EP0 zero-length status ACK (for no-data or OUT-data control transfers).
        ep0StatusAck: *const fn (ctx: *anyopaque) UsbError!void,
        /// Stall EP0 (protocol error / unsupported request).
        ep0Stall: *const fn (ctx: *anyopaque) UsbError!void,
        /// Trigger remote wakeup signaling when suspended.
        remoteWakeup: *const fn (ctx: *anyopaque) UsbError!void,
        /// Non-blocking poll for the next hardware/bus event.
        pollEvent: *const fn (ctx: *anyopaque) ?DcdEvent,
    };

    pub fn init(self: Dcd) UsbError!void {
        return self.vtable.init(self.ptr);
    }

    pub fn deinit(self: Dcd) void {
        self.vtable.deinit(self.ptr);
    }

    pub fn attach(self: Dcd, attached: bool) UsbError!void {
        return self.vtable.attach(self.ptr, attached);
    }

    pub fn getSpeed(self: Dcd) ch9.Speed {
        return self.vtable.getSpeed(self.ptr);
    }

    pub fn setAddress(self: Dcd, address: u7) UsbError!void {
        return self.vtable.setAddress(self.ptr, address);
    }

    pub fn configureEndpoint(self: Dcd, cfg: ch9.EndpointConfig) UsbError!void {
        return self.vtable.configureEndpoint(self.ptr, cfg);
    }

    pub fn unconfigureEndpoint(self: Dcd, addr: ch9.EndpointAddr) UsbError!void {
        return self.vtable.unconfigureEndpoint(self.ptr, addr);
    }

    pub fn stallEndpoint(self: Dcd, addr: ch9.EndpointAddr) UsbError!void {
        return self.vtable.stallEndpoint(self.ptr, addr);
    }

    pub fn clearStall(self: Dcd, addr: ch9.EndpointAddr) UsbError!void {
        return self.vtable.clearStall(self.ptr, addr);
    }

    pub fn isStalled(self: Dcd, addr: ch9.EndpointAddr) bool {
        return self.vtable.isStalled(self.ptr, addr);
    }

    pub fn queueIn(self: Dcd, addr: ch9.EndpointAddr, data: []const u8) UsbError!void {
        return self.vtable.queueIn(self.ptr, addr, data);
    }

    pub fn queueOut(self: Dcd, addr: ch9.EndpointAddr, buf: []u8) UsbError!void {
        return self.vtable.queueOut(self.ptr, addr, buf);
    }

    pub fn ep0Send(self: Dcd, data: []const u8) UsbError!void {
        return self.vtable.ep0Send(self.ptr, data);
    }

    pub fn ep0Receive(self: Dcd, buf: []u8) UsbError!void {
        return self.vtable.ep0Receive(self.ptr, buf);
    }

    pub fn ep0StatusAck(self: Dcd) UsbError!void {
        return self.vtable.ep0StatusAck(self.ptr);
    }

    pub fn ep0Stall(self: Dcd) UsbError!void {
        return self.vtable.ep0Stall(self.ptr);
    }

    pub fn remoteWakeup(self: Dcd) UsbError!void {
        return self.vtable.remoteWakeup(self.ptr);
    }

    pub fn pollEvent(self: Dcd) ?DcdEvent {
        return self.vtable.pollEvent(self.ptr);
    }
};
