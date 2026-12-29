//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module root for the EK-RA8D2 board layer (zero `export fn`, zero `extern fn`).

pub const api = @import("board_api.zig");
pub const hooks = @import("internal/hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
