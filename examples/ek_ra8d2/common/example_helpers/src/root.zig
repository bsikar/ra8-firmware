//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared pure-Zig helper modules and test fixtures for firmware examples.
//! Submodules are lazily analyzed on first reference, so examples pull in
//! only the helpers and fixtures they explicitly touch.

pub const box_ffi = @import("box_ffi.zig");
pub const box_vectors = @import("box_vectors.zig");
pub const c6_cam_types = @import("c6_cam_types.zig");
pub const dualcore_sram = @import("dualcore_sram.zig");
pub const epub_fixture = @import("epub_fixture.zig");
pub const font_fixture = @import("font_fixture.zig");
pub const psa_kat = @import("psa_kat.zig");
pub const ra8_io_roundtrip = @import("ra8_io_roundtrip.zig");
pub const rabook_fixture = @import("rabook_fixture.zig");
pub const reflow_api = @import("reflow_api.zig");
pub const usb_api = @import("usb_api.zig");
pub const widget_api = @import("widget_api.zig");
