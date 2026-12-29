//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig archive/math-lib invariants for codec libraries.

const std = @import("std");
const graph = @import("build_graph");
const cross_image = graph.cross_image;

test "needsMathLib flags only audio/camera/gfx/ttf libraries" {
    try std.testing.expect(cross_image.needsMathLib(&.{"fw_audio"}));
    try std.testing.expect(cross_image.needsMathLib(&.{"fw_camera"}));
    try std.testing.expect(cross_image.needsMathLib(&.{"fw_gfx"}));
    try std.testing.expect(cross_image.needsMathLib(&.{"fw_ttf"}));
    try std.testing.expect(!cross_image.needsMathLib(&.{"fw_webp"}));
    try std.testing.expect(!cross_image.needsMathLib(&.{"fw_unarch"}));
}
