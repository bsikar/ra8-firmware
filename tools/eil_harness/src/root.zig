//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public library surface for `tools/eil_harness` (`ra8_eil`, RFC 0002 Rev 2 §1.3, §3, §4).
//!
//! Enforces compile-time diamond pointer identity across `ra8_target_model` and `fw_rpc`
//! so `ra8-firmware` and `ra8-emulator` can never silently drift to mismatched leaf hashes.

const ra8 = @import("ra8");
const ra8_target_model = @import("ra8_target_model");
const fw_rpc = @import("fw_rpc");

comptime {
    if (ra8_target_model != ra8.session.target_model.raw)
        @compileError("Diamond skew: ra8-firmware and ra8-emulator resolved different ra8_target_model hashes");
    if (fw_rpc != ra8.rpc.wire)
        @compileError("Diamond skew: ra8-firmware and ra8-emulator resolved different fw_rpc hashes");
}

pub const ipc = @import("ipc.zig");
pub const os_limits = @import("os_limits.zig");
pub const manifest_loader = @import("manifest_loader.zig");
pub const hardware_truth = @import("hardware_truth.zig");
pub const forensics = @import("forensics.zig");
pub const runner = @import("runner.zig");
pub const supervisor = @import("supervisor.zig");
pub const bench = @import("bench.zig");
pub const reports = @import("reports.zig");
