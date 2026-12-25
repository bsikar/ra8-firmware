//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_drv_display`: standalone pure-Zig display, touch, frontlight, and
//! camera flash IC driver library for the RA8P1 e-reader hardware.
//!
//! Zero heap allocation, zero libc/OS dependencies, freestanding Cortex-M85
//! (`thumb-freestanding-eabihf`) compatible, and 100% host-testable via
//! deterministic mock buses.

const std = @import("std");

pub const bus = @import("bus.zig");
pub const mock_bus = @import("mock_bus.zig");
pub const tps651851 = @import("tps651851.zig");
pub const ed060khe = @import("ed060khe.zig");
pub const tt21100 = @import("tt21100.zig");
pub const tps61165 = @import("tps61165.zig");
pub const tps61052 = @import("tps61052.zig");
pub const lut = @import("lut.zig");
pub const dither = @import("dither.zig");
pub const waveform_sched = @import("waveform_sched.zig");
pub const blit = @import("blit.zig");
pub const pipeline = @import("pipeline.zig");
pub const diff_engine = @import("diff_engine.zig");
pub const diagnostics = @import("diagnostics.zig");
pub const bitmap_font = @import("bitmap_font.zig");
pub const transitions = @import("transitions.zig");
pub const compositor = @import("compositor.zig");
pub const thumb_grid = @import("thumb_grid.zig");
pub const screensaver = @import("screensaver.zig");
pub const widgets = @import("widgets.zig");

test {
    std.testing.refAllDecls(@This());
}
