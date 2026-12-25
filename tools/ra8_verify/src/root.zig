//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public library surface for `ra8_verify` (RFC 0002 Rev 2 §2).

pub const fs_util = @import("fs_util.zig");
pub const schema = @import("schema.zig");
pub const app_zon = @import("app_zon.zig");
pub const hil_lanes = @import("hil_lanes.zig");
pub const hil_conf = @import("hil_conf.zig");
pub const parity = @import("parity.zig");
pub const manifest = @import("manifest.zig");
pub const affected = @import("affected.zig");
pub const diff_legacy = @import("diff_legacy.zig");
