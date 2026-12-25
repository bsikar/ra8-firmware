// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie
//
//! Tests for app_local.zig first-party Zig library wiring.

const std = @import("std");
const graph = @import("build_graph");

test "secure_boot_hil links first-party fw_tls_crypto" {
    for (graph.cross_apps) |app| {
        if (!std.mem.eql(u8, app.name, "secure_boot_hil")) continue;
        try std.testing.expect(app.local.vendored == null);
        try std.testing.expectEqualStrings("fw_tls", app.local.zig_archives[0].dep);
        try std.testing.expectEqualStrings("fw_tls_crypto", app.local.zig_archives[0].artifact);
        return;
    }
    return error.TestExpectedSecureBootHil;
}
