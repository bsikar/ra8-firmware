//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-agnostic USB Host Controller Driver (`Hcd`) trait interface.
//! Modeled to bind cleanly to RA8D2 USBFS/USBHS (`ra8_usb_host.h`) as well as
//! deterministic in-memory wire-loopback harnesses. Zero heap allocation.

const ch9 = @import("../core/ch9.zig");

pub const UsbError = ch9.UsbError;

/// Root port status snapshot.
pub const RootPortStatus = struct {
    connected: bool = false,
    enabled: bool = false,
    powered: bool = false,
    resetting: bool = false,
    speed: ch9.Speed = .full,
    connect_change: bool = false,
};

/// Opaque pipe handle returned by `Hcd.openPipe`.
pub const PipeHandle = struct {
    id: u8,
    dev_addr: u7,
    ep_addr: ch9.EndpointAddr,
    xfer_type: ch9.TransferType,
    max_packet_size: u16,
    interval: u8,
};

/// Parameters for opening a host pipe to a remote device endpoint.
pub const PipeConfig = struct {
    dev_addr: u7,
    speed: ch9.Speed = .full,
    ep_addr: ch9.EndpointAddr,
    xfer_type: ch9.TransferType,
    max_packet_size: u16,
    interval: u8 = 0,
};

/// Hardware-agnostic Host Controller Driver trait (type-erased vtable).
pub const Hcd = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        init: *const fn (ctx: *anyopaque) UsbError!void,
        deinit: *const fn (ctx: *anyopaque) void,
        portPower: *const fn (ctx: *anyopaque, on: bool) UsbError!void,
        portReset: *const fn (ctx: *anyopaque) UsbError!void,
        portStatus: *const fn (ctx: *anyopaque) RootPortStatus,
        setBusActive: *const fn (ctx: *anyopaque, active: bool) UsbError!void,
        openPipe: *const fn (ctx: *anyopaque, cfg: PipeConfig) UsbError!PipeHandle,
        closePipe: *const fn (ctx: *anyopaque, pipe: PipeHandle) void,
        /// Execute a synchronous control transfer (SETUP + optional DATA + STATUS).
        /// For IN transfers, received data is written into `data_in` and the byte count is returned.
        /// For OUT transfers, `data_out` is sent and `data_out.len` is returned.
        controlTransfer: *const fn (
            ctx: *anyopaque,
            dev_addr: u7,
            max_packet0: u16,
            setup: ch9.SetupPacket,
            data_out: []const u8,
            data_in: []u8,
        ) UsbError!usize,
        /// Execute a bulk OUT transfer. Returns bytes sent.
        bulkOut: *const fn (ctx: *anyopaque, pipe: PipeHandle, data: []const u8) UsbError!usize,
        /// Execute a bulk IN transfer. Returns bytes received.
        bulkIn: *const fn (ctx: *anyopaque, pipe: PipeHandle, buf: []u8) UsbError!usize,
        /// Execute an interrupt OUT transfer. Returns bytes sent.
        interruptOut: *const fn (ctx: *anyopaque, pipe: PipeHandle, data: []const u8) UsbError!usize,
        /// Execute an interrupt IN transfer. Returns bytes received (or `error.Nak` if no data ready).
        interruptIn: *const fn (ctx: *anyopaque, pipe: PipeHandle, buf: []u8) UsbError!usize,
        /// Execute an isochronous OUT transfer. Returns bytes sent.
        isoOut: *const fn (ctx: *anyopaque, pipe: PipeHandle, data: []const u8) UsbError!usize,
        /// Execute an isochronous IN transfer. Returns bytes received.
        isoIn: *const fn (ctx: *anyopaque, pipe: PipeHandle, buf: []u8) UsbError!usize,
        /// Clear pipe halt / reset data toggle after endpoint stall recovery.
        clearPipeHalt: *const fn (ctx: *anyopaque, pipe: PipeHandle) UsbError!void,
    };

    pub fn init(self: Hcd) UsbError!void {
        return self.vtable.init(self.ptr);
    }

    pub fn deinit(self: Hcd) void {
        self.vtable.deinit(self.ptr);
    }

    pub fn portPower(self: Hcd, on: bool) UsbError!void {
        return self.vtable.portPower(self.ptr, on);
    }

    pub fn portReset(self: Hcd) UsbError!void {
        return self.vtable.portReset(self.ptr);
    }

    pub fn portStatus(self: Hcd) RootPortStatus {
        return self.vtable.portStatus(self.ptr);
    }

    pub fn setBusActive(self: Hcd, active: bool) UsbError!void {
        return self.vtable.setBusActive(self.ptr, active);
    }

    pub fn openPipe(self: Hcd, cfg: PipeConfig) UsbError!PipeHandle {
        return self.vtable.openPipe(self.ptr, cfg);
    }

    pub fn closePipe(self: Hcd, pipe: PipeHandle) void {
        self.vtable.closePipe(self.ptr, pipe);
    }

    pub fn controlTransfer(
        self: Hcd,
        dev_addr: u7,
        max_packet0: u16,
        setup: ch9.SetupPacket,
        data_out: []const u8,
        data_in: []u8,
    ) UsbError!usize {
        return self.vtable.controlTransfer(self.ptr, dev_addr, max_packet0, setup, data_out, data_in);
    }

    pub fn controlIn(
        self: Hcd,
        dev_addr: u7,
        max_packet0: u16,
        setup: ch9.SetupPacket,
        buf: []u8,
    ) UsbError![]u8 {
        const n = try self.controlTransfer(dev_addr, max_packet0, setup, &.{}, buf);
        return buf[0..n];
    }

    pub fn controlOut(
        self: Hcd,
        dev_addr: u7,
        max_packet0: u16,
        setup: ch9.SetupPacket,
        data: []const u8,
    ) UsbError!void {
        var dummy: [0]u8 = .{};
        _ = try self.controlTransfer(dev_addr, max_packet0, setup, data, &dummy);
    }

    pub fn bulkOut(self: Hcd, pipe: PipeHandle, data: []const u8) UsbError!usize {
        return self.vtable.bulkOut(self.ptr, pipe, data);
    }

    pub fn bulkIn(self: Hcd, pipe: PipeHandle, buf: []u8) UsbError!usize {
        return self.vtable.bulkIn(self.ptr, pipe, buf);
    }

    pub fn interruptOut(self: Hcd, pipe: PipeHandle, data: []const u8) UsbError!usize {
        return self.vtable.interruptOut(self.ptr, pipe, data);
    }

    pub fn interruptIn(self: Hcd, pipe: PipeHandle, buf: []u8) UsbError!usize {
        return self.vtable.interruptIn(self.ptr, pipe, buf);
    }

    pub fn isoOut(self: Hcd, pipe: PipeHandle, data: []const u8) UsbError!usize {
        return self.vtable.isoOut(self.ptr, pipe, data);
    }

    pub fn isoIn(self: Hcd, pipe: PipeHandle, buf: []u8) UsbError!usize {
        return self.vtable.isoIn(self.ptr, pipe, buf);
    }

    pub fn clearPipeHalt(self: Hcd, pipe: PipeHandle) UsbError!void {
        return self.vtable.clearPipeHalt(self.ptr, pipe);
    }
};
