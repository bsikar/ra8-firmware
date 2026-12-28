//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Placeholder archive root retained only while `build/workspace/simple_pkgs.zig`
//! still references `.lib_src = "src/secure_app.zig"`. `fw_secure_app` is
//! archive-free and all callers (including `ra8_nsc`) import `fw_secure_app`
//! directly in Zig.
//!
//! W5C removal: drop `.lib_src` and `.shared_archive_state` from
//! `build/workspace/simple_pkgs.zig` and delete this file.

pub const fw_secure_app = @import("fw_secure_app.zig");
