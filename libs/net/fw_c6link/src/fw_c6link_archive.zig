//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal 2-symbol archive bridge for untouched `libs/core/ra8_io/src/ra8_io_netif_c6link.zig`.

const lib = @import("fw_c6link_lib.zig");

comptime {
    lib.exportIoBridge();
}
