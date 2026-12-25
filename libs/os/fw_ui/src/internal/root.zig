//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure interaction core for `fw_ui`: rectangle hit-testing, a fixed-depth
//! screen-id stack, and a clamped page cursor. Nothing here touches the C ABI,
//! logging, or hardware, so every branch is reachable from a Zig test.
//!
//! The three data types are `extern struct` because the caller owns them and
//! passes them straight through the C header; their layout is the ABI and the
//! comptime block at the bottom asserts it.

const std = @import("std");

/// Max screen-stack depth (`k_ra8_ui_nav_max_depth`).
pub const nav_max_depth: u8 = 8;

/// Axis-aligned rectangle, top-left inclusive and bottom-right exclusive.
pub const Rect = extern struct {
    x: i32,
    y: i32,
    w: i32,
    h: i32,

    /// Containment test: `(px >= x) && (px < x+w) && (py >= y) && (py < y+h)`.
    ///
    /// The edges are computed in 64-bit. The C added two `int32_t` values, so a
    /// rectangle whose right edge passed `INT32_MAX` was undefined there; widening
    /// keeps an enormous width meaning "everything to the right" instead.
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
pub const Target = extern struct {
    rect: Rect,
    action_id: u16,
    reserved: u16,
};

/// First target containing the point, or null when nothing is hit.
///
/// Earlier entries win on overlap, which is the documented ordering contract.
pub fn hitTest(targets: []const Target, px: i32, py: i32) ?u16 {
    for (targets) |*target| {
        if (target.rect.contains(px, py)) {
            return target.action_id;
        }
    }
    return null;
}

/// Why a navigation call refused. The ABI maps these onto `ra8_err_t`.
const NavFault = error{
    /// `depth == 0`: the stack was never initialised.
    NotInitialised,
    /// Already at `nav_max_depth`.
    Full,
    /// A pop at the root, which is never removed.
    AtRoot,
};

/// Fixed-depth screen-id stack, caller-owned.
pub const Nav = extern struct {
    stack: [nav_max_depth]u16,
    depth: u8,
    reserved: [3]u8,
};

/// Seat `root_screen` at the stack base and set the depth to one.
///
/// Only slot 0 is written; the rest keep whatever the caller's storage held,
/// exactly as the C did.
pub fn navInit(nav: *Nav, root_screen: u16) void {
    nav.stack[0] = root_screen;
    nav.depth = 1;
}

/// Push a screen, refusing an uninitialised or full stack.
pub fn navPush(nav: *Nav, screen: u16) NavFault!void {
    if (nav.depth == 0) {
        return NavFault.NotInitialised;
    }
    if (nav.depth >= nav_max_depth) {
        return NavFault.Full;
    }
    nav.stack[nav.depth] = screen;
    nav.depth += 1;
}

/// Pop the top screen and answer the one revealed beneath it.
pub fn navPop(nav: *Nav) NavFault!u16 {
    if (nav.depth == 0 or nav.depth > nav_max_depth) {
        return NavFault.NotInitialised;
    }
    if (nav.depth <= 1) {
        return NavFault.AtRoot;
    }
    nav.depth -= 1;
    return nav.stack[nav.depth - 1];
}

/// Swap the top screen in place, leaving the depth alone.
pub fn navReplace(nav: *Nav, screen: u16) NavFault!void {
    if (nav.depth == 0 or nav.depth > nav_max_depth) {
        return NavFault.NotInitialised;
    }
    nav.stack[nav.depth - 1] = screen;
}

/// Read the current top screen.
pub fn navTop(nav: *const Nav) NavFault!u16 {
    if (nav.depth == 0 or nav.depth > nav_max_depth) {
        return NavFault.NotInitialised;
    }
    return nav.stack[nav.depth - 1];
}

/// Why a pager call refused.
const PagerFault = error{
    /// `total == 0`, which leaves no page to sit on.
    EmptyTotal,
};

/// Clamped `(current, total)` page cursor.
pub const Pager = extern struct {
    current: u16,
    total: u16,
};

/// Initialise a pager at page zero over `total` pages.
pub fn pagerInit(pager: *Pager, total: u16) PagerFault!void {
    if (total == 0) {
        return PagerFault.EmptyTotal;
    }
    pager.current = 0;
    pager.total = total;
}

/// Advance one page, clamping at the last. Answers whether the cursor moved.
///
/// `total > 0` is checked first so `total - 1` never wraps, which is the
/// decision the host suite's MC/DC vectors pin down.
pub fn pagerNext(pager: *Pager) bool {
    if ((pager.total > 0) and (pager.current < (pager.total - 1))) {
        pager.current += 1;
        return true;
    }
    return false;
}

/// Step back one page, clamping at zero. Answers whether the cursor moved.
pub fn pagerPrev(pager: *Pager) bool {
    if (pager.current > 0) {
        pager.current -= 1;
        return true;
    }
    return false;
}

/// Jump to an absolute page, clamping into `[0, total-1]` when `total > 0`.
///
/// A zero total keeps the requested page verbatim: the C did the same, and the
/// goto MC/DC vectors assert exactly that arm.
pub fn pagerGoto(pager: *Pager, page: u16) bool {
    var target = page;
    if ((pager.total > 0) and (target > (pager.total - 1))) {
        target = pager.total - 1;
    }
    const changed = target != pager.current;
    pager.current = target;
    return changed;
}

comptime {
    // These layouts are the published C ABI: callers allocate the structs.
    std.debug.assert(@sizeOf(Rect) == 16);
    std.debug.assert(@offsetOf(Rect, "x") == 0);
    std.debug.assert(@offsetOf(Rect, "y") == 4);
    std.debug.assert(@offsetOf(Rect, "w") == 8);
    std.debug.assert(@offsetOf(Rect, "h") == 12);

    std.debug.assert(@sizeOf(Target) == 20);
    std.debug.assert(@offsetOf(Target, "rect") == 0);
    std.debug.assert(@offsetOf(Target, "action_id") == 16);
    std.debug.assert(@offsetOf(Target, "reserved") == 18);

    std.debug.assert(@sizeOf(Nav) == 20);
    std.debug.assert(@offsetOf(Nav, "stack") == 0);
    std.debug.assert(@offsetOf(Nav, "depth") == 16);
    std.debug.assert(@offsetOf(Nav, "reserved") == 17);

    std.debug.assert(@sizeOf(Pager) == 4);
    std.debug.assert(@offsetOf(Pager, "current") == 0);
    std.debug.assert(@offsetOf(Pager, "total") == 2);
}

const testing = std.testing;
const ui = @This();

const fixture_rect = ui.Rect{ .x = 10, .y = 20, .w = 30, .h = 40 };

test "rect: top-left corner is inside" {
    try testing.expect(fixture_rect.contains(10, 20));
}

test "rect: right edge is outside" {
    try testing.expect(!fixture_rect.contains(40, 20));
}

test "rect: bottom edge is outside" {
    try testing.expect(!fixture_rect.contains(10, 60));
}

test "rect: last contained pixel is (x+w-1, y+h-1)" {
    try testing.expect(fixture_rect.contains(39, 59));
}

test "rect: zero width contains nothing" {
    const empty = ui.Rect{ .x = 5, .y = 5, .w = 0, .h = 10 };
    try testing.expect(!empty.contains(5, 5));
}

test "rect: zero height contains nothing" {
    const empty = ui.Rect{ .x = 5, .y = 5, .w = 10, .h = 0 };
    try testing.expect(!empty.contains(5, 5));
}

test "rect: negative origin still works" {
    const negative = ui.Rect{ .x = -10, .y = -10, .w = 5, .h = 5 };
    try testing.expect(negative.contains(-10, -6));
    try testing.expect(!negative.contains(-5, -6));
}

test "rect: a width past INT32_MAX no longer wraps" {
    // The C added two int32_t here, so this rectangle's right edge was
    // undefined. Widening to 64-bit makes it mean "everything to the right".
    const huge = ui.Rect{ .x = 1000, .y = 0, .w = std.math.maxInt(i32), .h = 10 };
    try testing.expect(huge.contains(std.math.maxInt(i32), 5));
    try testing.expect(!huge.contains(999, 5));
}

test "rect MC/DC V1: all four conditions true" {
    try testing.expect(fixture_rect.contains(25, 40));
}

test "rect MC/DC V2: px >= x false" {
    try testing.expect(!fixture_rect.contains(5, 40));
}

test "rect MC/DC V3: px < x+w false" {
    try testing.expect(!fixture_rect.contains(45, 40));
}

test "rect MC/DC V4: py >= y false" {
    try testing.expect(!fixture_rect.contains(25, 10));
}

test "rect MC/DC V5: py < y+h false" {
    try testing.expect(!fixture_rect.contains(25, 70));
}

const two_targets = [_]ui.Target{
    .{ .rect = .{ .x = 0, .y = 0, .w = 50, .h = 50 }, .action_id = 100, .reserved = 0 },
    .{ .rect = .{ .x = 50, .y = 0, .w = 50, .h = 50 }, .action_id = 101, .reserved = 0 },
};

test "hitTest: empty list is always a miss" {
    try testing.expect(ui.hitTest(&.{}, 0, 0) == null);
}

test "hitTest: point in the first target" {
    try testing.expectEqual(@as(?u16, 100), ui.hitTest(&two_targets, 25, 25));
}

test "hitTest: point in the second target" {
    try testing.expectEqual(@as(?u16, 101), ui.hitTest(&two_targets, 60, 25));
}

test "hitTest: point outside every target" {
    try testing.expect(ui.hitTest(&two_targets, 200, 200) == null);
}

test "hitTest: earlier entries win on overlap" {
    const overlapping = [_]ui.Target{
        .{ .rect = .{ .x = 0, .y = 0, .w = 100, .h = 100 }, .action_id = 7, .reserved = 0 },
        .{ .rect = .{ .x = 0, .y = 0, .w = 100, .h = 100 }, .action_id = 8, .reserved = 0 },
    };
    try testing.expectEqual(@as(?u16, 7), ui.hitTest(&overlapping, 1, 1));
}

test "nav: init seats the root at depth one" {
    var nav: ui.Nav = undefined;
    ui.navInit(&nav, 1);
    try testing.expectEqual(@as(u8, 1), nav.depth);
    try testing.expectEqual(@as(u16, 1), try ui.navTop(&nav));
}

test "nav: push then top reports the new screen" {
    var nav: ui.Nav = undefined;
    ui.navInit(&nav, 1);
    try ui.navPush(&nav, 2);
    try testing.expectEqual(@as(u8, 2), nav.depth);
    try testing.expectEqual(@as(u16, 2), try ui.navTop(&nav));
}

test "nav: push fills to capacity then refuses" {
    var nav: ui.Nav = undefined;
    ui.navInit(&nav, 0);
    var screen: u16 = 1;
    while (screen < ui.nav_max_depth) : (screen += 1) {
        try ui.navPush(&nav, screen);
    }
    try testing.expectEqual(ui.nav_max_depth, nav.depth);
    try testing.expectError(error.Full, ui.navPush(&nav, 99));
    try testing.expectEqual(ui.nav_max_depth, nav.depth);
}

test "nav: push on an uninitialised stack refuses" {
    var nav = ui.Nav{ .stack = @splat(0), .depth = 0, .reserved = @splat(0) };
    try testing.expectError(error.NotInitialised, ui.navPush(&nav, 1));
}

test "nav: pop reveals the screen beneath" {
    var nav: ui.Nav = undefined;
    ui.navInit(&nav, 1);
    try ui.navPush(&nav, 2);
    try ui.navPush(&nav, 3);
    try testing.expectEqual(@as(u16, 2), try ui.navPop(&nav));
    try testing.expectEqual(@as(u8, 2), nav.depth);
}

test "nav: the root is never popped" {
    var nav: ui.Nav = undefined;
    ui.navInit(&nav, 1);
    try testing.expectError(error.AtRoot, ui.navPop(&nav));
    try testing.expectEqual(@as(u8, 1), nav.depth);
}

test "nav: replace swaps the top without changing depth" {
    var nav: ui.Nav = undefined;
    ui.navInit(&nav, 1);
    try ui.navPush(&nav, 2);
    try ui.navReplace(&nav, 3);
    try testing.expectEqual(@as(u8, 2), nav.depth);
    try testing.expectEqual(@as(u16, 3), try ui.navTop(&nav));
    try testing.expectEqual(@as(u16, 1), nav.stack[0]);
}

test "nav: replace on an uninitialised stack refuses" {
    var nav = ui.Nav{ .stack = @splat(0), .depth = 0, .reserved = @splat(0) };
    try testing.expectError(error.NotInitialised, ui.navReplace(&nav, 1));
}

test "nav: top on an uninitialised stack refuses" {
    const nav = ui.Nav{ .stack = @splat(0), .depth = 0, .reserved = @splat(0) };
    try testing.expectError(error.NotInitialised, ui.navTop(&nav));
}

test "nav: out-of-range depth refuses without out-of-bounds indexing" {
    var nav = ui.Nav{ .stack = @splat(0), .depth = ui.nav_max_depth + 1, .reserved = @splat(0) };
    try testing.expectError(error.NotInitialised, ui.navPop(&nav));
    try testing.expectError(error.NotInitialised, ui.navReplace(&nav, 7));
    try testing.expectError(error.NotInitialised, ui.navTop(&nav));
    try testing.expectEqual(@as(u8, ui.nav_max_depth + 1), nav.depth);
}

test "nav: a full drill-down unwinds in LIFO order" {
    var nav: ui.Nav = undefined;
    ui.navInit(&nav, 1);
    try ui.navPush(&nav, 2);
    try ui.navPush(&nav, 3);
    try testing.expectEqual(@as(u16, 2), try ui.navPop(&nav));
    try testing.expectEqual(@as(u16, 1), try ui.navPop(&nav));
    try testing.expectError(error.AtRoot, ui.navPop(&nav));
}

test "pager: a zero total is refused" {
    var pager: ui.Pager = undefined;
    try testing.expectError(error.EmptyTotal, ui.pagerInit(&pager, 0));
}

test "pager: init starts at page zero" {
    var pager: ui.Pager = undefined;
    try ui.pagerInit(&pager, 5);
    try testing.expectEqual(@as(u16, 0), pager.current);
    try testing.expectEqual(@as(u16, 5), pager.total);
}

test "pager: next advances then clamps at the last page" {
    var pager = ui.Pager{ .current = 0, .total = 2 };
    try testing.expect(ui.pagerNext(&pager));
    try testing.expectEqual(@as(u16, 1), pager.current);
    try testing.expect(!ui.pagerNext(&pager));
    try testing.expectEqual(@as(u16, 1), pager.current);
}

test "pager: prev clamps at page zero" {
    var pager = ui.Pager{ .current = 0, .total = 3 };
    try testing.expect(!ui.pagerPrev(&pager));
    try testing.expectEqual(@as(u16, 0), pager.current);
}

test "pager: prev steps back" {
    var pager = ui.Pager{ .current = 2, .total = 3 };
    try testing.expect(ui.pagerPrev(&pager));
    try testing.expectEqual(@as(u16, 1), pager.current);
}

test "pager: goto clamps past the end" {
    var pager = ui.Pager{ .current = 0, .total = 5 };
    try testing.expect(ui.pagerGoto(&pager, 99));
    try testing.expectEqual(@as(u16, 4), pager.current);
}

test "pager: goto to the current page reports no change" {
    var pager = ui.Pager{ .current = 2, .total = 5 };
    try testing.expect(!ui.pagerGoto(&pager, 2));
    try testing.expectEqual(@as(u16, 2), pager.current);
}

test "pager next MC/DC V1: total>0 and current<total-1" {
    var pager = ui.Pager{ .current = 0, .total = 3 };
    try testing.expect(ui.pagerNext(&pager));
    try testing.expectEqual(@as(u16, 1), pager.current);
}

test "pager next MC/DC V2: total>0 false" {
    var pager = ui.Pager{ .current = 0, .total = 0 };
    try testing.expect(!ui.pagerNext(&pager));
    try testing.expectEqual(@as(u16, 0), pager.current);
}

test "pager next MC/DC V3: current<total-1 false" {
    var pager = ui.Pager{ .current = 0, .total = 1 };
    try testing.expect(!ui.pagerNext(&pager));
    try testing.expectEqual(@as(u16, 0), pager.current);
}

test "pager goto MC/DC V1: total>0 and target>total-1 clamps" {
    var pager = ui.Pager{ .current = 0, .total = 3 };
    try testing.expect(ui.pagerGoto(&pager, 5));
    try testing.expectEqual(@as(u16, 2), pager.current);
}

test "pager goto MC/DC V2: total>0 false keeps the target verbatim" {
    var pager = ui.Pager{ .current = 0, .total = 0 };
    try testing.expect(ui.pagerGoto(&pager, 5));
    try testing.expectEqual(@as(u16, 5), pager.current);
}

test "pager goto MC/DC V3: target>total-1 false keeps the target" {
    var pager = ui.Pager{ .current = 0, .total = 3 };
    try testing.expect(ui.pagerGoto(&pager, 1));
    try testing.expectEqual(@as(u16, 1), pager.current);
}
