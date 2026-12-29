//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_usb_core`: First-party freestanding Zig 0.17.0 USB 2.0 Device & Host stack
//! over hardware-agnostic `Dcd` / `Hcd` traits and `ra8_hal` USB adapters.
//! Zero heap allocation.

pub const ch9 = @import("core/ch9.zig");
pub const descriptor = @import("core/descriptor.zig");

pub const dcd = @import("hal/dcd.zig");
pub const hcd = @import("hal/hcd.zig");
pub const ra8_hal_adapter = @import("hal/ra8_hal_adapter.zig");

pub const device = struct {
    pub const stack = @import("device/stack.zig");
    pub const cdc_acm = @import("device/cdc_acm.zig");
    pub const msc_bot = @import("device/msc_bot.zig");
    pub const hid = @import("device/hid.zig");
    pub const dfu = @import("device/dfu.zig");
    pub const uac_audio = @import("device/uac_audio.zig");
    pub const uac2_audio = @import("device/uac2_audio.zig");
    pub const composite = @import("device/composite.zig");
};

pub const host = struct {
    pub const stack = @import("host/stack.zig");
    pub const hub = @import("host/hub.zig");
    pub const msc = @import("host/msc.zig");
    pub const hid = @import("host/hid.zig");
    pub const cdc_ecm = @import("host/cdc_ecm.zig");
};

pub const sim = struct {
    pub const wire_bus = @import("sim/wire_bus.zig");
    pub const virtual_hub = @import("sim/virtual_hub.zig");
    pub const usbip = @import("sim/usbip.zig");
};

comptime {
    _ = ch9;
    _ = descriptor;
    _ = dcd;
    _ = hcd;
    _ = ra8_hal_adapter;
    _ = device.stack;
    _ = device.cdc_acm;
    _ = device.msc_bot;
    _ = device.hid;
    _ = device.dfu;
    _ = device.uac_audio;
    _ = device.uac2_audio;
    _ = device.composite;
    _ = host.stack;
    _ = host.hub;
    _ = host.msc;
    _ = host.hid;
    _ = host.cdc_ecm;
    _ = sim.wire_bus;
    _ = sim.virtual_hub;
    _ = sim.usbip;
}

test {
    _ = descriptor;
    _ = ra8_hal_adapter;
    _ = device.stack;
    _ = device.cdc_acm;
    _ = device.msc_bot;
    _ = device.hid;
    _ = device.dfu;
    _ = device.uac_audio;
    _ = device.uac2_audio;
    _ = device.composite;
    _ = host.hub;
    _ = host.hid;
    _ = host.cdc_ecm;
    _ = sim.virtual_hub;
    _ = sim.usbip;
}
