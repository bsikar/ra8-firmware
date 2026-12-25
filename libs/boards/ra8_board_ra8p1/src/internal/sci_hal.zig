//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The console's SCI seam against the real HAL. Every register write happens
//! behind these entry points, each of which carries its own RA8P1 HUM citation
//! in the HAL; the board layer never touches a register itself.

const console = @import("console.zig");
const ErrCode = console.vocab.ErrCode;

// Every C HAL entry point returns `ra8_err_t` (`enum : uint16_t`). Reading it as
// `u32` on host targets reads the uninitialized upper half of the return
// register.
const hal_abi = @import("ra8_hal").abi;
fn ra8_cgc_get_clock_hz(id: u8, out_hz: *u32) ErrCode {
    return hal_abi.ra8_cgc_get_clock_hz(id, out_hz);
}
const ra8_pfs_route_peripheral = hal_abi.ra8_pfs_route_peripheral;
fn ra8_sci_init(channel: u8, cfg: *const SciCfg) ErrCode {
    return hal_abi.ra8_sci_init(channel, @ptrCast(cfg));
}
const ra8_sci_write_polling = hal_abi.ra8_sci_write_polling;
const ra8_sci_getc_polling = hal_abi.ra8_sci_getc_polling;
const ra8_sci_flush = hal_abi.ra8_sci_flush;

/// `ra8_sci_cfg_t` (libs/hal/ra8_hal/inc/ra8_sci.h).
const SciCfg = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
    pclk_hz: u32,
};

pub fn pclkaHz(out_hz: *u32) ErrCode {
    return ra8_cgc_get_clock_hz(console.Wiring.clock_id_pclka, out_hz);
}

pub fn route(pin: u16, psel: u8, comptime owner: [:0]const u8) ErrCode {
    return ra8_pfs_route_peripheral(pin, psel, owner.ptr);
}

pub fn init(channel: u8, baud: u32, pclk_hz: u32) ErrCode {
    const cfg = SciCfg{
        .baud = baud,
        .data_bits = console.Framing.data_8,
        .parity = console.Framing.parity_none,
        .stop_bits = console.Framing.stop_1,
        .pclk_hz = pclk_hz,
    };
    return ra8_sci_init(channel, &cfg);
}

pub fn writePolling(channel: u8, data: []const u8) ErrCode {
    return ra8_sci_write_polling(channel, data.ptr, @intCast(data.len));
}

pub fn getc(channel: u8, out_byte: *u8) ErrCode {
    return ra8_sci_getc_polling(channel, out_byte);
}

pub fn flush(channel: u8) ErrCode {
    return ra8_sci_flush(channel);
}
