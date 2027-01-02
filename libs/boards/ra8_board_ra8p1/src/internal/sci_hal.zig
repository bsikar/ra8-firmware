//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The console's SCI seam against `BoardHooks` and `ra8_hal`. Every register
//! write happens inside `ra8_hal` (HUM R01UH1064EJ Ch 38). On non-freestanding
//! host targets (`off_target`), unhooked calls return safe host defaults.

const builtin = @import("builtin");
const bringup = @import("bringup.zig");
const console = @import("console.zig");
const hooks = @import("hooks.zig");
const Err = console.vocab.Err;
const ErrCode = console.vocab.ErrCode;
const SciCfg = hooks.SciCfg;

const hal_abi = @import("ra8_hal").abi;
const off_target: bool = builtin.os.tag != .freestanding;

pub fn pclkaHz(out_hz: *u32) ErrCode {
    if (hooks.get().cgc_get_clock_hz) |cb| return cb(console.Wiring.clock_id_pclka, out_hz);
    if (comptime off_target) {
        out_hz.* = bringup.StandardRates.pclka_hz;
        return Err.ok;
    }
    return hal_abi.ra8_cgc_get_clock_hz(console.Wiring.clock_id_pclka, out_hz);
}

pub fn route(pin: u16, psel: u8, comptime owner: [:0]const u8) ErrCode {
    if (hooks.get().pfs_route_peripheral) |cb| return cb(pin, psel, owner.ptr);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_pfs_route_peripheral(pin, psel, owner.ptr);
}

pub fn init(channel: u8, baud: u32, pclk_hz: u32) ErrCode {
    const cfg = SciCfg{
        .baud = baud,
        .data_bits = console.Framing.data_8,
        .parity = console.Framing.parity_none,
        .stop_bits = console.Framing.stop_1,
        .pclk_hz = pclk_hz,
    };
    if (hooks.get().sci_init) |cb| return cb(channel, &cfg);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_sci_init(channel, @ptrCast(&cfg));
}

pub fn writePolling(channel: u8, data: []const u8) ErrCode {
    if (hooks.get().sci_write_polling) |cb| return cb(channel, data.ptr, @intCast(data.len));
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_sci_write_polling(channel, data.ptr, @intCast(data.len));
}

pub fn getc(channel: u8, out_byte: *u8) ErrCode {
    if (hooks.get().sci_getc_polling) |cb| return cb(channel, out_byte);
    if (comptime off_target) return Err.invalid_arg;
    return hal_abi.ra8_sci_getc_polling(channel, out_byte);
}

pub fn flush(channel: u8) ErrCode {
    if (hooks.get().sci_flush) |cb| return cb(channel);
    if (comptime off_target) return Err.ok;
    return hal_abi.ra8_sci_flush(channel);
}
