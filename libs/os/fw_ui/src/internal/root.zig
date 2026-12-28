//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interaction core for `fw_ui`: rectangle hit-testing, a
//! fixed-depth screen-id stack, and a clamped page cursor.

const std = @import("std");

/// Max screen-stack depth.
pub const nav_max_depth: u8 = 8;

/// Axis-aligned rectangle, top-left inclusive and bottom-right exclusive.
pub const Rect = struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,

    /// Containment test: `(px >= x) && (px < x+w) && (py >= y) && (py < y+h)`.
    /// Computed in 64-bit so large widths never overflow `i32`.
    pub fn contains(self: *const Rect, px: i32, py: i32) bool {
        const left: i64 = self.x;
        const top: i64 = self.y;
        const right: i64 = left + @as(i64, self.w);
        const bottom: i64 = top + @as(i64, self.h);
        const point_x: i64 = px;
        const point_y: i64 = py;
        return (point_x >= left) and (point_x < right) and (point_y >= top) and (point_y < bottom);
    }
};

/// One tap target: a rectangle bound to an opaque action id.
pub const Target = struct {
    rect: Rect = .{},
    action_id: u16 = 0,
};

/// First target containing the point, or null when nothing is hit.
/// Earlier entries win on overlap.
pub fn hitTest(targets: []const Target, px: i32, py: i32) ?u16 {
    for (targets) |*target| {
        if (target.rect.contains(px, py)) {
            return target.action_id;
        }
    }
    return null;
}

/// Errors returned by `Nav` operations.
pub const NavError = error{
    /// `depth == 0`: the stack was never initialised.
    NotInitialised,
    /// Already at `nav_max_depth`.
    Full,
    /// A pop at the root, which is never removed.
    AtRoot,
};

/// Fixed-depth screen-id stack, caller-owned.
pub const Nav = struct {
    stack: [nav_max_depth]u16 = @splat(0),
    depth: u8 = 0,

    pub fn init(root_screen: u16) Nav {
        var nav: Nav = .{};
        navInit(&nav, root_screen);
        return nav;
    }

    pub fn push(self: *Nav, screen: u16) NavError!void {
        return navPush(self, screen);
    }

    pub fn pop(self: *Nav) NavError!u16 {
        return navPop(self);
    }

    pub fn replace(self: *Nav, screen: u16) NavError!void {
        return navReplace(self, screen);
    }

    pub fn top(self: *const Nav) NavError!u16 {
        return navTop(self);
    }
};

/// Seat `root_screen` at the stack base and set the depth to one.
pub fn navInit(nav: *Nav, root_screen: u16) void {
    nav.stack[0] = root_screen;
    nav.depth = 1;
}

/// Push a screen, refusing an uninitialised or full stack.
pub fn navPush(nav: *Nav, screen: u16) NavError!void {
    if (nav.depth == 0) return error.NotInitialised;
    if (nav.depth >= nav_max_depth) return error.Full;
    nav.stack[nav.depth] = screen;
    nav.depth += 1;
}

/// Pop the top screen and return the one revealed beneath it.
pub fn navPop(nav: *Nav) NavError!u16 {
    if (nav.depth == 0 or nav.depth > nav_max_depth) return error.NotInitialised;
    if (nav.depth <= 1) return error.AtRoot;
    nav.depth -= 1;
    return nav.stack[nav.depth - 1];
}

/// Swap the top screen in place, leaving the depth alone.
pub fn navReplace(nav: *Nav, screen: u16) NavError!void {
    if (nav.depth == 0 or nav.depth > nav_max_depth) return error.NotInitialised;
    nav.stack[nav.depth - 1] = screen;
}

/// Read the current top screen.
pub fn navTop(nav: *const Nav) NavError!u16 {
    if (nav.depth == 0 or nav.depth > nav_max_depth) return error.NotInitialised;
    return nav.stack[nav.depth - 1];
}

/// Errors returned by `Pager` operations.
pub const PagerError = error{
    /// `total == 0`, which leaves no page to sit on.
    EmptyTotal,
};

/// Clamped `(current, total)` page cursor.
pub const Pager = struct {
    current: u16 = 0,
    total: u16 = 0,

    pub fn init(total: u16) PagerError!Pager {
        var pager: Pager = .{};
        try pagerInit(&pager, total);
        return pager;
    }

    pub fn next(self: *Pager) bool {
        return pagerNext(self);
    }

    pub fn prev(self: *Pager) bool {
        return pagerPrev(self);
    }

    pub fn goto(self: *Pager, page: u16) bool {
        return pagerGoto(self, page);
    }
};

/// Initialise a pager at page zero over `total` pages.
pub fn pagerInit(pager: *Pager, total: u16) PagerError!void {
    if (total == 0) return error.EmptyTotal;
    pager.current = 0;
    pager.total = total;
}

/// Advance one page, clamping at the last. Returns whether the cursor moved.
pub fn pagerNext(pager: *Pager) bool {
    if ((pager.total > 0) and (pager.current < (pager.total - 1))) {
        pager.current += 1;
        return true;
    }
    return false;
}

/// Step back one page, clamping at zero. Returns whether the cursor moved.
pub fn pagerPrev(pager: *Pager) bool {
    if (pager.current > 0) {
        pager.current -= 1;
        return true;
    }
    return false;
}

/// Jump to `page`, clamping to `total - 1` when `total > 0`.
pub fn pagerGoto(pager: *Pager, page: u16) bool {
    var clamped = page;
    if ((pager.total > 0) and (clamped >= pager.total)) {
        clamped = pager.total - 1;
    }
    if (clamped == pager.current) return false;
    pager.current = clamped;
    return true;
}

test "Rect.contains: inclusive top-left, exclusive bottom-right, and 64-bit right edge" {
    const r = Rect{ .x = 10, .y = 20, .w = 30, .h = 40 };
    try std.testing.expect(r.contains(10, 20));
    try std.testing.expect(r.contains(39, 59));
    try std.testing.expect(!r.contains(9, 20));
    try std.testing.expect(!r.contains(40, 20));
    try std.testing.expect(!r.contains(10, 19));
    try std.testing.expect(!r.contains(10, 60));

    const wide = Rect{ .x = std.math.maxInt(i32) - 5, .y = 0, .w = 100, .h = 10 };
    try std.testing.expect(wide.contains(std.math.maxInt(i32), 5));
}

test "hitTest: first overlapping target wins, miss returns null" {
    const targets = [_]Target{
        .{ .rect = .{ .x = 0, .y = 0, .w = 20, .h = 20 }, .action_id = 10 },
        .{ .rect = .{ .x = 10, .y = 10, .w = 20, .h = 20 }, .action_id = 20 },
    };
    try std.testing.expectEqual(@as(?u16, 10), hitTest(&targets, 15, 15));
    try std.testing.expectEqual(@as(?u16, 20), hitTest(&targets, 25, 25));
    try std.testing.expectEqual(@as(?u16, null), hitTest(&targets, 35, 35));
    try std.testing.expectEqual(@as(?u16, null), hitTest(&.{}, 0, 0));
}

test "Nav lifecycle: push, pop, replace, full, and uninitialised guards" {
    var uninit: Nav = .{};
    try std.testing.expectError(error.NotInitialised, uninit.top());
    try std.testing.expectError(error.NotInitialised, uninit.push(1));
    try std.testing.expectError(error.NotInitialised, uninit.pop());
    try std.testing.expectError(error.NotInitialised, uninit.replace(1));

    var nav = Nav.init(1);
    try std.testing.expectEqual(@as(u16, 1), try nav.top());
    try std.testing.expectError(error.AtRoot, nav.pop());

    var i: u16 = 2;
    while (i <= nav_max_depth) : (i += 1) {
        try nav.push(i);
    }
    try std.testing.expectError(error.Full, nav.push(99));
    try nav.replace(42);
    try std.testing.expectEqual(@as(u16, 42), try nav.top());
    try std.testing.expectEqual(@as(u16, 7), try nav.pop());
}

test "Pager: init, next, prev, goto clamping and total == 0 edge" {
    try std.testing.expectError(error.EmptyTotal, Pager.init(0));
    var p = try Pager.init(5);
    try std.testing.expect(!p.prev());
    try std.testing.expect(p.next());
    try std.testing.expectEqual(@as(u16, 1), p.current);
    try std.testing.expect(p.goto(99));
    try std.testing.expectEqual(@as(u16, 4), p.current);
    try std.testing.expect(!p.next());
    try std.testing.expect(!p.goto(4));
    try std.testing.expect(p.prev());
    try std.testing.expectEqual(@as(u16, 3), p.current);

    var zero = Pager{ .current = 0, .total = 0 };
    try std.testing.expect(!zero.next());
    try std.testing.expect(zero.goto(5));
    try std.testing.expectEqual(@as(u16, 5), zero.current);
}
