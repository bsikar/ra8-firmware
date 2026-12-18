// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Legacy wireless/C++ host test stub (all suites migrated to Zig-native runners).

const std = @import("std");
const special = @import("special_tests.zig");

pub fn wireWirelessAndCxx(_: *std.Build, _: special.SpecialContext) usize {
    return 0;
}
