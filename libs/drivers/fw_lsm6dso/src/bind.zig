//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! One module root gathering the driver membrane and the binder, so a test
//! binary that needs both compiles the exported API exactly once and the types
//! on both sides of a call are the same types.

pub const driver = @import("fw_lsm6dso.zig");
pub const binder = @import("fw_lsm6dso_bind.zig");
pub const framing = @import("internal/i2c_bind.zig");
