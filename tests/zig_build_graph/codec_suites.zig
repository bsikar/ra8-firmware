//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig archive/math-lib invariants for codec libraries.

const std = @import("std");
const graph = @import("build_graph");
const cross_image = graph.cross_image;

test "selectCrossAppsFrom returns empty slice when filter matches no app" {
    const selected = cross_image.selectCrossAppsFrom(std.testing.allocator, &.{}, "nonexistent");
    defer std.testing.allocator.free(selected);
    try std.testing.expectEqual(@as(usize, 0), selected.len);
}
