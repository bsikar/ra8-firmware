//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Module root for the EK-RA8D2 board layer. Exposes the pure-Zig `board_api`
//! and pulls temporary W5C C-ABI wrappers from `compat_exports.exports` into
//! the static archive.

pub const api = @import("board_api.zig");
pub const compat_exports = @import("compat_exports.zig");
pub const hooks = @import("internal/hooks.zig");
pub const BoardHooks = hooks.BoardHooks;

comptime {
    _ = compat_exports.exports;
}
