//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `ra8_tz_secure_boot` (zero `export fn` / `extern fn`).

pub const tz = @import("tz_secure_boot.zig");
pub const abi = tz;
