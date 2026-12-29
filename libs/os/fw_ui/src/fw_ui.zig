//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public pure-Zig module root for `fw_ui` (interaction core; no static
//! C-ABI archive).

const core = @import("core");

pub const nav_max_depth = core.nav_max_depth;
pub const Rect = core.Rect;
pub const Target = core.Target;
pub const Nav = core.Nav;
pub const NavError = core.NavError;
pub const Pager = core.Pager;
pub const PagerError = core.PagerError;

pub const hitTest = core.hitTest;
pub const navInit = core.navInit;
pub const navPush = core.navPush;
pub const navPop = core.navPop;
pub const navReplace = core.navReplace;
pub const navTop = core.navTop;
pub const pagerInit = core.pagerInit;
pub const pagerNext = core.pagerNext;
pub const pagerPrev = core.pagerPrev;
pub const pagerGoto = core.pagerGoto;

test "root re-exports exercise hitTest and nav" {
    const std = @import("std");
    const targets = [_]Target{.{ .rect = .{ .x = 0, .y = 0, .w = 10, .h = 10 }, .action_id = 7 }};
    try std.testing.expectEqual(@as(?u16, 7), hitTest(&targets, 5, 5));
    var nav = Nav.init(1);
    try nav.push(2);
    try std.testing.expectEqual(@as(u16, 2), try nav.top());
}

test "rect contains edges and MC/DC vectors" {
    try ui_testing.expect(ui_fixture_rect.contains(10, 20));
    try ui_testing.expect(!ui_fixture_rect.contains(40, 20));
    try ui_testing.expect(!ui_fixture_rect.contains(10, 60));
    try ui_testing.expect(ui_fixture_rect.contains(25, 40));
    try ui_testing.expect(!ui_fixture_rect.contains(5, 40));
    try ui_testing.expect(!ui_fixture_rect.contains(45, 40));
    try ui_testing.expect(!ui_fixture_rect.contains(25, 10));
    try ui_testing.expect(!ui_fixture_rect.contains(25, 70));
}

test "hitTest: overlap priority and empty list" {
    const targets = [_]Target{
        .{ .rect = .{ .x = 0, .y = 0, .w = 40, .h = 40 }, .action_id = 1 },
        .{ .rect = .{ .x = 20, .y = 20, .w = 40, .h = 40 }, .action_id = 2 },
    };
    try ui_testing.expectEqual(@as(?u16, 1), hitTest(&targets, 25, 25));
    try ui_testing.expectEqual(@as(?u16, 2), hitTest(&targets, 45, 45));
    try ui_testing.expectEqual(@as(?u16, null), hitTest(&targets, 100, 100));
    try ui_testing.expectEqual(@as(?u16, null), hitTest(&.{}, 0, 0));
}

test "nav stack lifecycle" {
    var nav = Nav.init(1);
    try ui_testing.expectEqual(@as(u16, 1), try nav.top());
    try nav.push(2);
    try nav.push(3);
    try ui_testing.expectEqual(@as(u16, 3), try nav.top());
    try ui_testing.expectEqual(@as(u16, 2), try nav.pop());
    try nav.replace(3);
    try ui_testing.expectEqual(@as(u16, 3), try nav.top());
    try ui_testing.expectEqual(@as(u16, 1), try nav.pop());
    try ui_testing.expectError(error.AtRoot, nav.pop());
}

test "pager basic and MC/DC vectors" {
    try ui_testing.expectError(error.EmptyTotal, Pager.init(0));
    var pager = try Pager.init(5);
    try ui_testing.expectEqual(@as(u16, 0), pager.current);
    try ui_testing.expect(!pager.prev());
    try ui_testing.expect(pager.goto(99));
    try ui_testing.expectEqual(@as(u16, 4), pager.current);
    try ui_testing.expect(pager.prev());
    try ui_testing.expectEqual(@as(u16, 3), pager.current);

    var v1 = Pager{ .current = 0, .total = 3 };
    try ui_testing.expect(v1.next());
    try ui_testing.expectEqual(@as(u16, 1), v1.current);

    var v2 = Pager{ .current = 0, .total = 0 };
    try ui_testing.expect(!v2.next());
    try ui_testing.expect(v2.goto(5));
    try ui_testing.expectEqual(@as(u16, 5), v2.current);

    var v3 = Pager{ .current = 0, .total = 1 };
    try ui_testing.expect(!v3.next());

    var v4 = Pager{ .current = 0, .total = 3 };
    try ui_testing.expect(v4.goto(1));
    try ui_testing.expectEqual(@as(u16, 1), v4.current);
}

const ui_testing = @import("std").testing;
const ui_fixture_rect = Rect{ .x = 10, .y = 20, .w = 30, .h = 40 };
