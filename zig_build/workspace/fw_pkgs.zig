//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Workspace package registrations for the `fw` group (16 packages).

const ws = @import("workspace.zig");

const fw_app = @import("fw/fw_app.zig");
const fw_secure_app = @import("fw/fw_secure_app.zig");
const fw_ota = @import("fw/fw_ota.zig");
const fw_update = @import("fw/fw_update.zig");
const fw_wdt_supervisor = @import("fw/fw_wdt_supervisor.zig");
const fw_power_profile = @import("fw/fw_power_profile.zig");
const fw_batt = @import("fw/fw_batt.zig");
const fw_lsm6dso = @import("fw/fw_lsm6dso.zig");
const fw_ov5640 = @import("fw/fw_ov5640.zig");
const fw_modem_at = @import("fw/fw_modem_at.zig");
const fw_touch_cal = @import("fw/fw_touch_cal.zig");
const fw_cache_store = @import("fw/fw_cache_store.zig");
const fw_ftl = @import("fw/fw_ftl.zig");
const fw_tls = @import("fw/fw_tls.zig");
const fw_crypto = @import("fw/fw_crypto.zig");
const fw_fs = @import("fw/fw_fs.zig");

pub const specs: []const ws.Spec = &.{
    .{ .name = "fw_app", .root = "libs/os/fw_app", .build_fn = fw_app.build },
    .{ .name = "fw_secure_app", .root = "libs/security/fw_secure_app", .build_fn = fw_secure_app.build },
    .{ .name = "fw_ota", .root = "libs/os/fw_ota", .build_fn = fw_ota.build },
    .{ .name = "fw_update", .root = "libs/os/fw_update", .build_fn = fw_update.build },
    .{ .name = "fw_wdt_supervisor", .root = "libs/os/fw_wdt_supervisor", .build_fn = fw_wdt_supervisor.build },
    .{ .name = "fw_power_profile", .root = "libs/drivers/fw_power_profile", .build_fn = fw_power_profile.build },
    .{ .name = "fw_batt", .root = "libs/drivers/fw_batt", .build_fn = fw_batt.build },
    .{ .name = "fw_lsm6dso", .root = "libs/drivers/fw_lsm6dso", .build_fn = fw_lsm6dso.build },
    .{ .name = "fw_ov5640", .root = "libs/drivers/fw_ov5640", .build_fn = fw_ov5640.build },
    .{ .name = "fw_modem_at", .root = "libs/net/fw_modem_at", .build_fn = fw_modem_at.build },
    .{ .name = "fw_touch_cal", .root = "libs/drivers/fw_touch_cal", .build_fn = fw_touch_cal.build },
    .{ .name = "fw_cache_store", .root = "libs/core/fw_cache_store", .build_fn = fw_cache_store.build },
    .{ .name = "fw_ftl", .root = "libs/core/fw_ftl", .build_fn = fw_ftl.build },
    .{ .name = "fw_tls", .root = "libs/security/fw_tls", .build_fn = fw_tls.build },
    .{ .name = "fw_crypto", .root = "libs/security/fw_crypto", .build_fn = fw_crypto.build },
    .{ .name = "fw_fs", .root = "libs/core/fw_fs", .build_fn = fw_fs.build },
};
