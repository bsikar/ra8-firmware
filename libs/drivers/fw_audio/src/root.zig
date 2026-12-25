//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `fw_audio`. The facade and both backends live in
//! separate files, so each needs an explicit comptime reference or its
//! exports never reach the static library.

pub const lossless = @import("lossless/root.zig");
pub const lossy = @import("lossy/root.zig");
pub const dsp = @import("dsp/root.zig");
pub const library = @import("library/root.zig");
pub const harness = @import("harness/root.zig");

comptime {
    _ = @import("fw_audio.zig");
    _ = @import("source_memory.zig");
}
