//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig app-shape ledger formatting and round-trip tests.

const std = @import("std");
const shapes = @import("build_graph").app_shapes;

test "shape ledger renders and parses round-trip" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    var entries = [_]shapes.Entry{
        .{ .row = .{
            .name = "blink",
            .listfile = "examples/ek_ra8d2/blink/app.zon",
            .shape = .{ .board = "ek_ra8d2", .uses = &.{} },
            .stack_bytes = 2200,
        } },
    };
    const rendered = try shapes.renderLedger(a, &entries);
    const parsed = try shapes.parseLedger(a, rendered);
    try std.testing.expectEqual(@as(usize, 1), shapes.countRows(parsed));
    try std.testing.expectEqual(@as(usize, 0), shapes.countRefusals(parsed));
    try std.testing.expectEqualStrings("blink", parsed[0].row.name);
}
