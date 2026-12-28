//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Module entry point for `fw_keyboard` (re-exports pure-Zig API; no static
//! C-ABI symbols).

pub const core = @import("core");

pub const rows = core.rows;
pub const max_keys = core.max_keys;
pub const text_max = core.text_max;
pub const Rect = core.Rect;
pub const Key = core.Key;
pub const Layout = core.Layout;
pub const Text = core.Text;
pub const Layer = core.Layer;
pub const KeyKind = core.KeyKind;
pub const FrameFault = core.FrameFault;

pub const layoutInit = core.layoutInit;
pub const hit = core.hit;
pub const keyGlyph = core.keyGlyph;
pub const textInit = core.textInit;
pub const apply = core.apply;
