//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_sdmmc_spi` (zero `export fn` emissions).

pub const core = @import("internal/root.zig");
pub const Transport = core.Transport;
pub const State = core.State;
pub const CardType = core.CardType;

pub const abi = struct {
    pub extern fn ra8_sdmmc_spi_init(transport: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_sdmmc_spi_bind_fs_backend(out_backend: ?*anyopaque) callconv(.c) u16;
};
