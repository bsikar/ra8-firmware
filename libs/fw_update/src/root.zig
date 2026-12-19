//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root module and archive entry for `libs/fw_update`.

pub const update = @import("update_api");
pub const bundle = @import("bundle_api");
pub const reconcile = @import("reconcile_api");

comptime {
    _ = update;
    _ = bundle;
    _ = reconcile;
}
