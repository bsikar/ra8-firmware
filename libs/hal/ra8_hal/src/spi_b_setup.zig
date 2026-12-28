//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `spi_b_setup` (kept external symbols only; pure-Zig implementation in `direct/spi_b_setup.zig`).

const impl = @import("direct/spi_b_setup.zig");
const setup = @import("internal/spi_b_setup.zig");

export fn ra8_spi_init(channel: u8, cfg: ?*const setup.Cfg) u16 {
    return impl.ra8_spi_init(channel, cfg);
}

export fn ra8_spi_deinit(channel: u8) u16 {
    return impl.ra8_spi_deinit(channel);
}
