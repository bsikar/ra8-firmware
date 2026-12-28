//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public-API tests for `fw_ui`, covering MC/DC vectors for rect containment,
//! hit testing, navigation stack, and pager clamping.

const std = @import("std");
const testing = std.testing;
const ui = @import("fw_ui");

const fixture_rect = ui.Rect{ .x = 10, .y = 20, .w = 30, .h = 40 };

test "rect contains edges and MC/DC vectors" {
    try testing.expect(fixture_rect.contains(10, 20));
    try testing.expect(!fixture_rect.contains(40, 20));
    try testing.expect(!fixture_rect.contains(10, 60));
    try testing.expect(fixture_rect.contains(25, 40));
    try testing.expect(!fixture_rect.contains(5, 40));
    try testing.expect(!fixture_rect.contains(45, 40));
    try testing.expect(!fixture_rect.contains(25, 10));
    try testing.expect(!fixture_rect.contains(25, 70));
}

test "hitTest: overlap priority and empty list" {
    const targets = [_]ui.Target{
        .{ .rect = .{ .x = 0, .y = 0, .w = 40, .h = 40 }, .action_id = 1 },
        .{ .rect = .{ .x = 20, .y = 20, .w = 40, .h = 40 }, .action_id = 2 },
    };
    try testing.expectEqual(@as(?u16, 1), ui.hitTest(&targets, 25, 25));
    try testing.expectEqual(@as(?u16, 2), ui.hitTest(&targets, 45, 45));
    try testing.expectEqual(@as(?u16, null), ui.hitTest(&targets, 100, 100));
    try testing.expectEqual(@as(?u16, null), ui.hitTest(&.{}, 0, 0));
}

test "nav stack lifecycle" {
    var nav = ui.Nav.init(1);
    try testing.expectEqual(@as(u16, 1), try nav.top());
    try nav.push(2);
    try nav.push(3);
    try testing.expectEqual(@as(u16, 3), try nav.top());
    try testing.expectEqual(@as(u16, 2), try nav.pop());
    try nav.replace(3);
    try testing.expectEqual(@as(u16, 3), try nav.top());
    try testing.expectEqual(@as(u16, 1), try nav.pop());
    try testing.expectError(error.AtRoot, nav.pop());
}

test "pager basic and MC/DC vectors" {
    try testing.expectError(error.EmptyTotal, ui.Pager.init(0));
    var pager = try ui.Pager.init(5);
    try testing.expectEqual(@as(u16, 0), pager.current);
    try testing.expect(!pager.prev());
    try testing.expect(pager.goto(99));
    try testing.expectEqual(@as(u16, 4), pager.current);
    try testing.expect(pager.prev());
    try testing.expectEqual(@as(u16, 3), pager.current);

    var v1 = ui.Pager{ .current = 0, .total = 3 };
    try testing.expect(v1.next());
    try testing.expectEqual(@as(u16, 1), v1.current);

    var v2 = ui.Pager{ .current = 0, .total = 0 };
    try testing.expect(!v2.next());
    try testing.expect(v2.goto(5));
    try testing.expectEqual(@as(u16, 5), v2.current);

    var v3 = ui.Pager{ .current = 0, .total = 1 };
    try testing.expect(!v3.next());

    var v4 = ui.Pager{ .current = 0, .total = 3 };
    try testing.expect(v4.goto(1));
    try testing.expectEqual(@as(u16, 1), v4.current);
}
