//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Data Operation Circuit (DOC).

const impl = @import("../internal/doc.zig");
const d_doc = @import("../direct/doc.zig");

pub const WindowError = impl.WindowError;
pub const CompareError = impl.CompareError;
pub const Block = impl.Block;

pub const window_inside = impl.window_inside;
pub const window_outside = impl.window_outside;

pub const init = d_doc.ra8_doc_init;
pub const add16 = d_doc.ra8_doc_add16;
pub const sub16 = d_doc.ra8_doc_sub16;
pub const setWindow = d_doc.ra8_doc_set_window;
pub const windowCompare = d_doc.ra8_doc_window_compare;
