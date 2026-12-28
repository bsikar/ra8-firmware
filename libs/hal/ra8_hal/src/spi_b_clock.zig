//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `spi_b_clock` (kept external symbols only; pure-Zig implementation in `direct/spi_b_clock.zig`).

const impl = @import("direct/spi_b_clock.zig");

export fn ra8_spi_set_clock(channel: u8, baud_hz: u32, pclka_hz: u32) u16 {
    return impl.ra8_spi_set_clock(channel, baud_hz, pclka_hz);
}
