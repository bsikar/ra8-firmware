//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig entry module for host runtime composition.

const impl = @import("host_impl.zig");

pub const open = impl.open;
pub const close = impl.close;
