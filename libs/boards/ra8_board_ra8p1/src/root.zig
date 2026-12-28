//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_board_ra8p1`: board-support layer for the Renesas RA8P1
//! (R7KA8P1KFLCAC), in Zig. Translates board coordinates ("LED1", "SW1", "the
//! console") into HAL calls.
//!
//! Temporary C-ABI archive exports live in `compat_exports.zig` (deleted in W5C).

pub const abi = @import("ra8_board_ra8p1.zig");
pub const compat_exports = @import("compat_exports.zig");
pub const console = @import("internal/console.zig");
pub const identity = @import("internal/identity.zig");
pub const pins = @import("internal/pins.zig");
pub const vocab = @import("internal/vocab.zig");
pub const workloads = @import("internal/workloads.zig");
pub const hooks = @import("internal/hooks.zig");
pub const BoardHooks = hooks.BoardHooks;

comptime {
    _ = compat_exports.exports;
}
