//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware-facing half of `ra8_sdfont`: routes the SPI pins, opens SCI SPI,
//! brings up `ra8_sdmmc_spi`, and mounts/unmounts `fw_fs`.

const builtin = @import("builtin");
const std = @import("std");
const shared = @import("root.zig");

const err = shared.err;

/// Initial SDMMC SPI clock floor (400 kHz).
pub const clock_init_hz: u32 = 400_000;

pub const Pins = struct {
    sck: u16 = 0,
    cipo: u16 = 0,
    copi: u16 = 0,
    cs: u16 = 0,
};

const Level = enum(u8) { low = 0, high = 1 };

const SciSpiCfg = extern struct {
    bitrate_hz: u32,
    pclk_hz: u32,
    mode: u8,
};

const Transport = extern struct {
    set_clock: *const fn (ctx: ?*anyopaque, hz: u32) callconv(.c) u16,
    cs: *const fn (ctx: ?*anyopaque, asserted: bool) callconv(.c) u16,
    xfer: *const fn (ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16,
    ctx: ?*anyopaque,
};

const PinInterface = extern struct {
    output_init: *const fn (ctx: ?*anyopaque, pin: u16, init_level: Level) callconv(.c) u16,
    input_init: *const fn (ctx: ?*anyopaque, pin: u16, pull: u8) callconv(.c) u16,
    write: *const fn (ctx: ?*anyopaque, pin: u16, level: Level) callconv(.c) u16,
    read: *const fn (ctx: ?*anyopaque, pin: u16, out_level: ?*Level) callconv(.c) u16,
    toggle: *const fn (ctx: ?*anyopaque, pin: u16) callconv(.c) u16,
    release: *const fn (ctx: ?*anyopaque, pin: u16) callconv(.c) u16,
    ctx: ?*anyopaque,
};

const FsBackend = extern struct {
    read_block: ?*const anyopaque = null,
    write_block: ?*const anyopaque = null,
    get_capacity: ?*const anyopaque = null,
    erase_blocks: ?*const anyopaque = null,
    ctx: ?*anyopaque = null,
};

const BusCtx = struct {
    channel: u8 = 0,
    cs_pin: u16 = 0,
};

var active_bus: BusCtx = .{};
var active_backend: FsBackend = .{};

const hal_abi = @import("ra8_hal").abi;
const sdmmc_abi = @import("ra8_sdmmc_spi").abi;
const fs_abi = @import("fw_fs").abi;

fn setClock(ctx: ?*anyopaque, hz: u32) callconv(.c) u16 {
    if (builtin.is_test) return err.not_found else {
        const bus: *BusCtx = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
        return hal_abi.ra8_sci_spi_set_clock(bus.channel, hz);
    }
}

fn chipSelect(ctx: ?*anyopaque, asserted: bool) callconv(.c) u16 {
    if (builtin.is_test) return err.not_found else {
        const bus: *BusCtx = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
        const pin_iface: *const PinInterface = @ptrCast(@alignCast(hal_abi.ra8_pin_interface_default()));
        const level: Level = if (asserted) .low else .high;
        return pin_iface.write(pin_iface.ctx, bus.cs_pin, level);
    }
}

fn transfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) callconv(.c) u16 {
    if (builtin.is_test) return err.not_found else {
        const bus: *BusCtx = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
        return hal_abi.ra8_sci_spi_xfer(bus.channel, tx, rx, len);
    }
}

pub fn bringUpSpi(channel: u8, pclka_hz: u32, pins: Pins) u16 {
    if (builtin.is_test) return err.not_found else {
        const psel_sci: u8 = 0x04;
        for ([_]u16{ pins.sck, pins.cipo, pins.copi }) |pin| {
            const r = hal_abi.ra8_pfs_route_peripheral(pin, psel_sci, "sdfont");
            if (r != err.ok) return r;
        }
        const pin_iface: *const PinInterface = @ptrCast(@alignCast(hal_abi.ra8_pin_interface_default()));
        const cs_err = pin_iface.output_init(pin_iface.ctx, pins.cs, .high);
        if (cs_err != err.ok) return cs_err;

        const spi_cfg: SciSpiCfg = .{
            .bitrate_hz = clock_init_hz,
            .pclk_hz = pclka_hz,
            .mode = 0,
        };
        const init_err = hal_abi.ra8_sci_spi_init(channel, &spi_cfg);
        if (init_err != err.ok) return init_err;

        active_bus = .{ .channel = channel, .cs_pin = pins.cs };
        const transport: Transport = .{
            .set_clock = setClock,
            .cs = chipSelect,
            .xfer = transfer,
            .ctx = &active_bus,
        };
        return sdmmc_abi.ra8_sdmmc_spi_init(&transport);
    }
}

pub fn mount(out_handle: *?*anyopaque) u16 {
    if (builtin.is_test) return err.not_found else {
        active_backend = .{};
        const bind_err = sdmmc_abi.ra8_sdmmc_spi_bind_fs_backend(&active_backend);
        if (bind_err != err.ok) return bind_err;
        return fs_abi.ra8_fs_mount(&active_backend, out_handle);
    }
}

pub fn unmount(handle: *anyopaque) void {
    if (builtin.is_test) return else {
        _ = fs_abi.ra8_fs_unmount(handle);
    }
}

test "bus constants and struct defaults compile cleanly without weak stubs" {
    try std.testing.expectEqual(@as(u32, 400_000), clock_init_hz);
    const p: Pins = .{};
    try std.testing.expectEqual(@as(u16, 0), p.cs);
}
