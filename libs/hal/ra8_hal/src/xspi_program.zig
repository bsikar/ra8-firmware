//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `xspi_program` forwarding to `direct/xspi_program.zig`.

const impl = @import("direct/xspi_program.zig");

export fn ra8_xspi_flash_program(instance: u8, flash_addr: u32, data: ?[*]const u8, len: u32) u16 {
    return impl.ra8_xspi_flash_program(instance, flash_addr, data, len);
}

export fn ra8_xspi_flash_erase_sector(instance: u8, flash_addr: u32) u16 {
    return impl.ra8_xspi_flash_erase_sector(instance, flash_addr);
}
