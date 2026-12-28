//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `xspi_cmd` (kept external symbols only; pure-Zig implementation in `direct/xspi_cmd.zig`).

const impl = @import("direct/xspi_cmd.zig");

export fn ra8_xspi_flash_read_id(instance: u8, out_id: ?*u32) u16 {
    return impl.ra8_xspi_flash_read_id(instance, out_id);
}
