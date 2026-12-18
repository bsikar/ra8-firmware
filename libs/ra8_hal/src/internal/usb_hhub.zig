//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB host hub class driver, ported from ra8_usb_hhub.c (RA8FW-771):
//! request envelopes and the polled 7-step enumeration machine. The
//! machine runs against any `host` value with busReset, setAddress and
//! setup methods, so tests use a recording fake. USB 2.0 Ch 9 and Ch 11.

/// Mirror of ra8_usb_setup_t.
pub const Setup = extern struct {
    bm_request_type: u8,
    b_request: u8,
    w_value: u16,
    w_index: u16,
    w_length: u16,
};

/// Mirror of ra8_usb_hhub_device_t.
pub const Device = extern struct {
    device_address: u8 = 0,
    port_count: u8 = 0,
    vendor_id: u16 = 0,
    product_id: u16 = 0,
};

comptime {
    if (@sizeOf(Setup) != 8) @compileError("ra8_usb_setup_t is 8 bytes");
    if (@sizeOf(Device) != 6) @compileError("ra8_usb_hhub_device_t is 6 bytes");
}

pub const AttachFn = *const fn (?*anyopaque, *const Device) callconv(.c) void;

pub const Step = enum(u8) { idle, bus_reset, set_address, get_dev_desc, get_cfg_desc, set_config, get_hub_desc, done };

pub const ok: u16 = 0;
pub const assigned_address: u8 = 1;
pub const default_config: u8 = 1;
pub const default_ports: u8 = 4;
pub const first_port: u8 = 1;
const desc_device: u8 = 0x01;
const desc_configuration: u8 = 0x02;
const desc_hub: u8 = 0x29;

fn getDescriptor(desc_type: u8, length: u16) Setup {
    return .{ .bm_request_type = 0x80, .b_request = 0x06, .w_value = @as(u16, desc_type) << 8, .w_index = 0, .w_length = length };
}

pub fn setAddress(address: u8) Setup {
    return .{ .bm_request_type = 0x00, .b_request = 0x05, .w_value = address, .w_index = 0, .w_length = 0 };
}

pub fn setConfig(value: u8) Setup {
    return .{ .bm_request_type = 0x00, .b_request = 0x09, .w_value = value, .w_index = 0, .w_length = 0 };
}

fn getHubDescriptor() Setup {
    return .{ .bm_request_type = 0xA0, .b_request = 0x06, .w_value = @as(u16, desc_hub) << 8, .w_index = 0, .w_length = 9 };
}

pub fn portStatus(port: u8) Setup {
    return .{ .bm_request_type = 0xA3, .b_request = 0x00, .w_value = 0, .w_index = port, .w_length = 4 };
}

pub fn portFeature(port: u8, feature: u16, set: bool) Setup {
    return .{ .bm_request_type = 0x23, .b_request = if (set) 0x03 else 0x01, .w_value = feature, .w_index = port, .w_length = 0 };
}

pub const Hub = struct {
    initialized: bool = false,
    attached: bool = false,
    speed: u8 = 0,
    step: Step = .idle,
    attach_cb: ?AttachFn = null,
    attach_ctx: ?*anyopaque = null,
    device: Device = .{},

    pub fn portOk(self: *const Hub, port: u8) bool {
        return port >= first_port and port <= self.device.port_count;
    }

    /// Run the current step and move to the next one; returns its status.
    pub fn advance(self: *Hub, host: anytype) u16 {
        switch (self.step) {
            .idle => {
                self.step = .bus_reset;
                return host.busReset(self.speed, true);
            },
            .bus_reset => {
                _ = host.busReset(self.speed, false);
                self.step = .set_address;
                return host.setup(self.speed, setAddress(assigned_address));
            },
            .set_address => {
                _ = host.setAddress(self.speed, assigned_address);
                self.step = .get_dev_desc;
                return host.setup(self.speed, getDescriptor(desc_device, 18));
            },
            .get_dev_desc => {
                self.step = .get_cfg_desc;
                return host.setup(self.speed, getDescriptor(desc_configuration, 9));
            },
            .get_cfg_desc => {
                self.step = .set_config;
                return host.setup(self.speed, setConfig(default_config));
            },
            .set_config => {
                self.step = .get_hub_desc;
                return host.setup(self.speed, getHubDescriptor());
            },
            .get_hub_desc => {
                self.publish();
                return ok;
            },
            .done => return ok,
        }
    }

    fn publish(self: *Hub) void {
        self.device = .{ .device_address = assigned_address, .port_count = default_ports };
        self.attached = true;
        self.step = .done;
        if (self.attach_cb) |cb| cb(self.attach_ctx, &self.device);
    }
};

// --- tests ---

const std = @import("std");
const h = @This();

const eq = std.testing.expectEqual;
const expect = std.testing.expect;

const Fake = struct {
    resets: [4]bool = undefined,
    n_reset: usize = 0,
    addr: u8 = 0,
    setups: [8]h.Setup = undefined,
    n_setup: usize = 0,
    rc: u16 = 0,

    pub fn busReset(self: *Fake, _: u8, assert_reset: bool) u16 {
        self.resets[self.n_reset] = assert_reset;
        self.n_reset += 1;
        return self.rc;
    }
    pub fn setAddress(self: *Fake, _: u8, address: u8) u16 {
        self.addr = address;
        return 0;
    }
    pub fn setup(self: *Fake, _: u8, s: h.Setup) u16 {
        self.setups[self.n_setup] = s;
        self.n_setup += 1;
        return self.rc;
    }
};

var seen: ?h.Device = null;
var seen_ctx: ?*anyopaque = null;

fn onAttach(ctx: ?*anyopaque, dev: *const h.Device) callconv(.c) void {
    seen = dev.*;
    seen_ctx = ctx;
}

test "request envelopes" {
    try eq(h.Setup{ .bm_request_type = 0x80, .b_request = 6, .w_value = 0x0100, .w_index = 0, .w_length = 18 }, h.getDescriptor(1, 18));
    try eq(h.Setup{ .bm_request_type = 0, .b_request = 5, .w_value = 1, .w_index = 0, .w_length = 0 }, h.setAddress(1));
    try eq(h.Setup{ .bm_request_type = 0, .b_request = 9, .w_value = 1, .w_index = 0, .w_length = 0 }, h.setConfig(1));
    try eq(h.Setup{ .bm_request_type = 0xA0, .b_request = 6, .w_value = 0x2900, .w_index = 0, .w_length = 9 }, h.getHubDescriptor());
    try eq(h.Setup{ .bm_request_type = 0xA3, .b_request = 0, .w_value = 0, .w_index = 3, .w_length = 4 }, h.portStatus(3));
    try eq(h.Setup{ .bm_request_type = 0x23, .b_request = 3, .w_value = 4, .w_index = 2, .w_length = 0 }, h.portFeature(2, 4, true));
    try eq(@as(u8, 1), h.portFeature(2, 4, false).b_request);
}

test "seven steps walk to attach and fire the callback once" {
    var hub = h.Hub{ .initialized = true, .speed = 1 };
    var token: u8 = 0;
    hub.attach_cb = onAttach;
    hub.attach_ctx = &token;
    seen = null;
    var f = Fake{};
    var i: usize = 0;
    while (i < 7) : (i += 1) try eq(@as(u16, 0), hub.advance(&f));
    try eq(h.Step.done, hub.step);
    try expect(hub.attached);
    try eq(@as(usize, 2), f.n_reset);
    try expect(f.resets[0] and !f.resets[1]);
    try eq(@as(u8, 1), f.addr);
    try eq(@as(usize, 5), f.n_setup);
    try eq(@as(u8, 5), f.setups[0].b_request);
    try eq(@as(u16, 0x0200), f.setups[2].w_value);
    try eq(@as(u8, 0xA0), f.setups[4].bm_request_type);
    try eq(h.Device{ .device_address = 1, .port_count = 4 }, seen.?);
    try eq(@as(?*anyopaque, &token), seen_ctx);
    seen = null;
    try eq(@as(u16, 0), hub.advance(&f));
    try eq(@as(?h.Device, null), seen);
}

test "a failing step still advances and reports the error" {
    var hub = h.Hub{ .initialized = true };
    var f = Fake{ .rc = 0x203 };
    try eq(@as(u16, 0x203), hub.advance(&f));
    try eq(h.Step.bus_reset, hub.step);
}

test "port range is 1 to port_count" {
    var hub = h.Hub{};
    hub.device.port_count = 4;
    try expect(!hub.portOk(0));
    try expect(hub.portOk(1));
    try expect(hub.portOk(4));
    try expect(!hub.portOk(5));
}
