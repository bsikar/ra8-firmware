//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Module and archive root for `ra8_rot_launch`: the authenticating copy-to-run
//! hand-off (`launch` / `launchTrial`).
//!
//! Its own archive because linking it is a distinct opt-in from linking the
//! verifier. An app that only verifies (`rot_verify_hil`) or runs in the
//! non-secure world (`secure_boot_ns_hil`) links `ra8_rot` and never this,
//! so it does not inherit `ra8_dfu`.

const gate_api = @import("launch_gate_api");

pub const launch = gate_api.launch;
pub const launchTrial = gate_api.launchTrial;

comptime {
    _ = @import("compat_exports.zig");
}

test {
    _ = @import("launch_gate");
}
