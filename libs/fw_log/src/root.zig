//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public entry point for `fw_log`: structured ring-buffer kernel logger
//! (`RA8FW-1813`), persistent post-mortem crashdump recorder (`RA8FW-1814`),
//! and deterministic power-state governor with refcounted wake-locks (`RA8FW-1816`).

pub const ring_log = @import("ring_log.zig");
pub const crashdump = @import("crashdump.zig");
pub const power = @import("power.zig");

pub const RingLog = ring_log.RingLog;
pub const DefaultRingLog = ring_log.DefaultRingLog;
pub const CrashDump = crashdump.CrashDump;
pub const PowerGovernor = power.Governor;
pub const PowerState = power.PowerState;

// --- tests ---

const std = @import("std");

test {
    std.testing.refAllDecls(@This());
}
