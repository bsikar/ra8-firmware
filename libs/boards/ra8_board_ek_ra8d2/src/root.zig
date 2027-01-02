//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig module root for the EK-RA8D2 board layer (zero `export fn`, zero `extern fn`).
//! Aligns `api`, `abi`, `hooks`, and `BoardHooks` exports with `ra8_board_ra8p1`.

pub const api = @import("board_api.zig");
pub const abi = api.abi;
pub const hooks = @import("internal/hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
