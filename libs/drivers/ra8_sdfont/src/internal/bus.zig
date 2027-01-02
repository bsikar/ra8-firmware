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

const level_low: u8 = 0;
const level_high: u8 = 1;

const SciSpiCfg = extern struct {
    bitrate_hz: u32,
    pclk_hz: u32,
    mode: u8,
};

const BusCtx = struct {
    channel: u8 = 0,
    cs_pin: u16 = 0,
    pclka_hz: u32 = 0,
};

const hal_abi = @import("ra8_hal");
const sdmmc = @import("ra8_sdmmc_spi");
const sdmmc_abi = sdmmc.abi;
const fw_fs = @import("fw_fs");
const Transport = sdmmc.Transport;

var active_bus: BusCtx = .{};
var active_backend: fw_fs.Backend = .{};

fn setClock(ctx: ?*anyopaque, hz: u32) u16 {
    if (builtin.is_test) return err.not_found else {
        const bus: *BusCtx = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
        return hal_abi.sci_spi.setClock(bus.channel, hz, bus.pclka_hz);
    }
}

fn chipSelect(ctx: ?*anyopaque, asserted: bool) u16 {
    if (builtin.is_test) return err.not_found else {
        const bus: *BusCtx = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
        const pin_iface = hal_abi.gpio.pinInterfaceDefault();
        const level: u8 = if (asserted) level_low else level_high;
        return pin_iface.write.?(pin_iface.ctx, bus.cs_pin, level);
    }
}

fn transfer(ctx: ?*anyopaque, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
    if (builtin.is_test) return err.not_found else {
        const bus: *BusCtx = @ptrCast(@alignCast(ctx orelse return err.null_ptr));
        return hal_abi.sci_spi.xfer(bus.channel, tx, rx, len);
    }
}

pub fn bringUpSpi(channel: u8, pclka_hz: u32, pins: Pins) u16 {
    if (builtin.is_test) return err.not_found else {
        const psel_sci: u8 = 0x04;
        for ([_]u16{ pins.sck, pins.cipo, pins.copi }) |pin| {
            const r = hal_abi.gpio.pfsRoutePeripheral(pin, psel_sci, "sdfont");
            if (r != err.ok) return r;
        }
        const pin_iface = hal_abi.gpio.pinInterfaceDefault();
        const cs_err = pin_iface.output_init.?(pin_iface.ctx, pins.cs, level_high);
        if (cs_err != err.ok) return cs_err;

        const spi_cfg: SciSpiCfg = .{
            .bitrate_hz = clock_init_hz,
            .pclk_hz = pclka_hz,
            .mode = 0,
        };
        const init_err = hal_abi.sci_spi.initRaw(channel, @ptrCast(&spi_cfg));
        if (init_err != err.ok) return init_err;

        active_bus = .{ .channel = channel, .cs_pin = pins.cs, .pclka_hz = pclka_hz };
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
        var sd_be: sdmmc.FsBackend = .{};
        const bind_err = sdmmc_abi.ra8_sdmmc_spi_bind_fs_backend(&sd_be);
        if (bind_err != err.ok) return bind_err;
        active_backend = .{
            .read_block = @ptrCast(sd_be.read_block),
            .write_block = @ptrCast(sd_be.write_block),
            .get_capacity = @ptrCast(sd_be.get_capacity),
            .erase_blocks = @ptrCast(sd_be.erase_blocks),
            .ctx = sd_be.ctx,
        };
        var m: ?*fw_fs.Mount = null;
        const rc = fw_fs.mount(&active_backend, &m);
        out_handle.* = @ptrCast(m);
        return rc;
    }
}

pub fn unmount(handle: *anyopaque) void {
    if (builtin.is_test) return else {
        _ = fw_fs.unmount(@ptrCast(@alignCast(handle)));
    }
}

test "bus constants and struct defaults compile cleanly without weak stubs" {
    try std.testing.expectEqual(@as(u32, 400_000), clock_init_hz);
    const p: Pins = .{};
    try std.testing.expectEqual(@as(u16, 0), p.cs);
}
