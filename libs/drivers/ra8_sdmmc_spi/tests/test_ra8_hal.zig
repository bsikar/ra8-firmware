//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig host test double for `ra8_hal` used by `ra8_sdmmc_spi` unit tests.

pub const SciSpiInitFn = *const fn (u8, ?*const anyopaque) u16;
pub const SciSpiSetClockFn = *const fn (u8, u32, u32) u16;
pub const SciSpiXferFn = *const fn (u8, ?[*]const u8, ?[*]u8, u32) u16;
pub const PinInterfaceDefaultFn = *const fn () *const anyopaque;
pub const PfsRoutePeripheralFn = *const fn (u16, u8, ?[*:0]const u8) u16;

pub var on_sci_spi_init: ?SciSpiInitFn = null;
pub var on_sci_spi_set_clock: ?SciSpiSetClockFn = null;
pub var on_sci_spi_xfer: ?SciSpiXferFn = null;
pub var on_pin_interface_default: ?PinInterfaceDefaultFn = null;
pub var on_pfs_route_peripheral: ?PfsRoutePeripheralFn = null;

const DummyPinIface = extern struct {
    unused: usize = 0,
};
const dummy_pin_iface: DummyPinIface = .{};

pub const sci_spi = struct {
    pub fn initRaw(channel: u8, cfg: ?*const anyopaque) u16 {
        if (on_sci_spi_init) |cb| return cb(channel, cfg);
        return 0;
    }

    pub fn setClock(channel: u8, baud_hz: u32, pclk_hz: u32) u16 {
        if (on_sci_spi_set_clock) |cb| return cb(channel, baud_hz, pclk_hz);
        return 0;
    }

    pub fn xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
        if (on_sci_spi_xfer) |cb| return cb(channel, tx, rx, len);
        return 0;
    }
};

pub const gpio = struct {
    pub fn pfsRoutePeripheral(pin: u16, sel: u8, owner: ?[*:0]const u8) u16 {
        if (on_pfs_route_peripheral) |cb| return cb(pin, sel, owner);
        return 0;
    }

    pub fn pinInterfaceDefault() *const anyopaque {
        if (on_pin_interface_default) |cb| return cb();
        return &dummy_pin_iface;
    }
};

pub const pfs = struct {
    pub const routePeripheral = gpio.pfsRoutePeripheral;
    pub const pinInterfaceDefault = gpio.pinInterfaceDefault;
};
