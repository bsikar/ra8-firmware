//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Module root for the EK-RA8D2 board layer. Pulls the ABI
//! surface in so the static archive carries it; the internal modules are
//! reached through there, not from here.

pub const board = @import("board.zig");
pub const board_gpt = @import("board_gpt.zig");
pub const board_mipi_panel = @import("board_mipi_panel.zig");
pub const hooks = @import("internal/hooks.zig");
pub const BoardHooks = hooks.BoardHooks;

comptime {
    _ = board;
    _ = board_gpt;
    _ = board_mipi_panel;
}
