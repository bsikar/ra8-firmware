//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root module for `zig_layout`: freestanding Zig EPUB XHTML/CSS cascade,
//! box model, table, and inline layout engine (RA8FW-1623).

pub const arena = @import("arena.zig");
pub const FixedArena = arena.FixedArena;

test {
    _ = arena;
}
