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
