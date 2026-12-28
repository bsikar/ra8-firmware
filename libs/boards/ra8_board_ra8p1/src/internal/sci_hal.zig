//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The console's SCI seam against `BoardHooks` and the real HAL. Every register
//! write happens behind these entry points, each of which carries its own RA8P1
//! HUM citation in the HAL; the board layer never touches a register itself.

const console = @import("console.zig");
const hooks = @import("hooks.zig");
const ErrCode = console.vocab.ErrCode;
const SciCfg = hooks.SciCfg;

const hal_abi = @import("ra8_hal").abi;

pub fn pclkaHz(out_hz: *u32) ErrCode {
    if (hooks.get().cgc_get_clock_hz) |cb| return cb(console.Wiring.clock_id_pclka, out_hz);
    return hal_abi.ra8_cgc_get_clock_hz(console.Wiring.clock_id_pclka, out_hz);
}

pub fn route(pin: u16, psel: u8, comptime owner: [:0]const u8) ErrCode {
    if (hooks.get().pfs_route_peripheral) |cb| return cb(pin, psel, owner.ptr);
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
    return hal_abi.ra8_sci_init(channel, @ptrCast(&cfg));
}

pub fn writePolling(channel: u8, data: []const u8) ErrCode {
    if (hooks.get().sci_write_polling) |cb| return cb(channel, data.ptr, @intCast(data.len));
    return hal_abi.ra8_sci_write_polling(channel, data.ptr, @intCast(data.len));
}

pub fn getc(channel: u8, out_byte: *u8) ErrCode {
    if (hooks.get().sci_getc_polling) |cb| return cb(channel, out_byte);
    return hal_abi.ra8_sci_getc_polling(channel, out_byte);
}

pub fn flush(channel: u8) ErrCode {
    if (hooks.get().sci_flush) |cb| return cb(channel);
    return hal_abi.ra8_sci_flush(channel);
}
