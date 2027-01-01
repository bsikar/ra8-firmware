//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_board_ra8p1`: Zig board-support layer for the Renesas RA8P1
//! (R7KA8P1KFLCAC). Translates board coordinates ("LED1", "SW1", "the
//! console") into direct `ra8_hal` calls (zero `export fn`, zero `extern fn`).

pub const abi = @import("ra8_board_ra8p1.zig");
pub const console = @import("internal/console.zig");
pub const identity = @import("internal/identity.zig");
pub const pins = @import("internal/pins.zig");
pub const vocab = @import("internal/vocab.zig");
pub const workloads = @import("internal/workloads.zig");
pub const hooks = @import("internal/hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const peripherals = @import("internal/rev1_peripherals.zig");
