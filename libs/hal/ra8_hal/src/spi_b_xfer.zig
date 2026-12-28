//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `spi_b_xfer` forwarding to `direct/spi_b_xfer.zig`.

const impl = @import("direct/spi_b_xfer.zig");

export fn ra8_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) u16 {
    return impl.ra8_spi_xfer8(channel, tx, rx);
}

export fn ra8_spi_write(channel: u8, tx: ?[*]const u8, len: u32, width: u8) u16 {
    return impl.ra8_spi_write(channel, tx, len, width);
}

export fn ra8_spi_read(channel: u8, rx: ?[*]u8, len: u32, width: u8) u16 {
    return impl.ra8_spi_read(channel, rx, len, width);
}

export fn ra8_spi_write_read(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32, width: u8) u16 {
    return impl.ra8_spi_write_read(channel, tx, rx, len, width);
}
