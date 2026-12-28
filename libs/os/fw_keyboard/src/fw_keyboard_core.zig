//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public pure-Zig module root for `fw_keyboard` (no C-ABI exports).

const implementation = @import("internal/root.zig");

pub const rows = implementation.rows;
pub const max_keys = implementation.max_keys;
pub const text_max = implementation.text_max;
pub const Rect = implementation.Rect;
pub const Key = implementation.Key;
pub const Layout = implementation.Layout;
pub const Text = implementation.Text;
pub const Layer = implementation.Layer;
pub const KeyKind = implementation.KeyKind;
pub const FrameFault = implementation.FrameFault;

pub const layoutInit = implementation.layoutInit;
pub const hit = implementation.hit;
pub const keyGlyph = implementation.glyphOf;
pub const textInit = implementation.textInit;
pub const apply = implementation.applyKey;
