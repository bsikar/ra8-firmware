//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig entry module for host runtime composition.
//! Legacy C-ABI exports are isolated in `compat_exports.zig` (deleted in W5C).

const impl = @import("host_impl.zig");

pub const open = impl.open;
pub const close = impl.close;
