//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `sci_spi` forwarding to `direct/sci_spi.zig`.

const impl = @import("direct/sci_spi.zig");
const spi = @import("internal/sci_spi.zig");

export fn ra8_sci_spi_init(channel: u8, cfg: ?*const spi.Cfg) u16 {
    return impl.ra8_sci_spi_init(channel, cfg);
}

export fn ra8_sci_spi_deinit(channel: u8) u16 {
    return impl.ra8_sci_spi_deinit(channel);
}

export fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) u16 {
    return impl.ra8_sci_spi_set_clock(channel, baud_hz, pclk_hz);
}

export fn ra8_sci_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) u16 {
    return impl.ra8_sci_spi_xfer8(channel, tx, rx);
}

export fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
    return impl.ra8_sci_spi_xfer(channel, tx, rx, len);
}
