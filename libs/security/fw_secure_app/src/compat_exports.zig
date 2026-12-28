//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary W5A->W5C singleton state bridge for `fw_secure_app`.
//!
//! Needed only while `ra8_nsc` is compiled as a separate static archive
//! (`libra8_nsc.a`) alongside app objects that also `@import("fw_secure_app")`.
//! Using weak exported data symbols avoids `extern fn` / `export fn` /
//! `callconv(.c)` indirection while keeping one shared singleton state across
//! object boundaries.
//!
//! W5C removal: once `ra8_nsc` is single-module and `build/workspace/simple_pkgs.zig`
//! drops `.shared_archive_state = true` and `.lib_src = "src/secure_app.zig"`,
//! delete this file and `src/secure_app.zig`.

const builtin = @import("builtin");
const build_config = @import("build_config");
const ota = @import("internal/ota.zig");
const vault = @import("internal/vault.zig");

pub const use_archive_state = @hasDecl(build_config, "use_archive_state") and build_config.use_archive_state;

comptime {
    if (!builtin.is_test and use_archive_state) {
        @export(&vault.local_state, .{ .name = "fw_secure_app_vault_state_data", .linkage = .weak });
        @export(&ota.local_state, .{ .name = "fw_secure_app_ota_state_data", .linkage = .weak });
    }
}

pub fn vaultState() *vault.State {
    if (comptime !builtin.is_test and use_archive_state) {
        return @extern(*vault.State, .{ .name = "fw_secure_app_vault_state_data" });
    }
    return &vault.local_state;
}

pub fn otaState() *ota.State {
    if (comptime !builtin.is_test and use_archive_state) {
        return @extern(*ota.State, .{ .name = "fw_secure_app_ota_state_data" });
    }
    return &ota.local_state;
}
