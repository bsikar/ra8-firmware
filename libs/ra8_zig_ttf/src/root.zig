//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `ra8_zig_ttf`: first-party freestanding Zig
//! TrueType/OpenType outline parser and glyph scanline rasterizer (RA8FW-1609).

pub const reader = @import("reader.zig");
pub const scratch = @import("scratch.zig");

pub const Error = reader.Error;
pub const Scratch = scratch.Scratch;
