//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const npu = @import("ra8_zig_npu");

test "scaffold smoke" {
    try std.testing.expectEqualStrings("0.1.0", npu.version);
}
