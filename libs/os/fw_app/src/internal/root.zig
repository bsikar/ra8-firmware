//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure core of the `fw_app` framework: registry table arithmetic, the
//! derived lifecycle state, and the back-stack push rule. Nothing here knows
//! about the implementation ABI, logging, or vtable dispatch, so every decision the implementation made
//! can be driven directly from Zig tests.

const std = @import("std");

/// `k_ra8_app_none`: no active app / not found.
pub const none_index: i16 = -1;

/// Lifecycle state of one app (`fw_app_state_t`).
pub const AppState = enum(u8) {
    /// Not registered (initial, or after uninstall).
    unmounted = 0,
    /// Mounted (init ran) but not focused.
    background = 1,
    /// Mounted and focused.
    foreground = 2,
};

/// Derive an app's lifecycle state from its registry index and the focus.
///
/// The state is never stored: membership plus the focused index is the single
/// source of truth, so this can never disagree with a find or an active read.
pub fn stateFor(index: i16, active: i16) AppState {
    if (index == none_index) return .unmounted;
    return if (index == active) .foreground else .background;
}

/// Registry index bound check (`idx >= count` is out of range).
pub fn inRange(index: u16, count: u16) bool {
    return index < count;
}

/// Whether a navigation move records a trail entry, and which id it records.
pub const PushPlan = struct {
    /// True when the outgoing app must be pushed onto the back-stack.
    push: bool = false,
    /// Id of the outgoing app; meaningful only when `push` is true.
    prev_id: u16 = 0,
};

/// Decide whether a navigation to `target_id` pushes the current app.
///
/// Only a switch away from a *different* app records a trail entry: the very
/// first focus (no current app) and an idempotent re-tap push nothing.
pub fn pushPlan(current_id: ?u16, target_id: u16) PushPlan {
    const current = current_id orelse return .{};
    if (current == target_id) return .{};
    return .{ .push = true, .prev_id = current };
}

/// Whether the back-stack has no room for another entry.
pub fn stackFull(depth: u16, cap: u16) bool {
    return depth >= cap;
}

/// Fix the focused index up after the slot at `removed` left the table.
///
/// A focus sitting after the hole shifts down one place so it keeps pointing
/// at the same app; a focus before it, or no focus at all, is untouched.
pub fn adjustActive(active: i16, removed: u16) i16 {
    if (active < 0) return active;
    const removed_index = std.math.cast(i16, removed) orelse return active;
    return if (active > removed_index) active - 1 else active;
}

/// Table operations over a registry of `?*Slot`, where `Slot` carries a `u16`
/// `id` field. Generic so the core can be tested without the implementation ABI structs.
pub fn Table(comptime Slot: type) type {
    return struct {
        /// Index of the first live slot whose id matches, else `none_index`.
        ///
        /// A NULL slot is legitimate caller storage and is skipped rather than
        /// dereferenced. The index narrows exactly as the C's `(int16_t)i` did.
        pub fn find(slots: []const ?*Slot, id: u16) i16 {
            for (slots, 0..) |maybe_slot, position| {
                const slot = maybe_slot orelse continue;
                if (slot.id == id) return std.math.cast(i16, position) orelse return none_index;
            }
            return none_index;
        }

        /// Shift every slot after `index` down one place (forward sweep,
        /// bounded by the live slice, NASA Rule 2). The caller decrements the
        /// count and fixes the focus up.
        pub fn compactAt(slots: []?*Slot, index: u16) void {
            var position: usize = index;
            while (position + 1 < slots.len) : (position += 1) {
                slots[position] = slots[position + 1];
            }
        }
    };
}

test "stateFor: an unregistered index is unmounted" {
    try std.testing.expectEqual(
        implementation.AppState.unmounted,
        implementation.stateFor(implementation.none_index, 0),
    );
}

const implementation = @This();
const TestSlot = struct { id: u16 };
const TestTable = implementation.Table(TestSlot);

test "stateFor: the focused index is foreground" {
    try std.testing.expectEqual(implementation.AppState.foreground, implementation.stateFor(2, 2));
}

test "stateFor: a registered but unfocused index is background" {
    try std.testing.expectEqual(implementation.AppState.background, implementation.stateFor(2, 1));
}

test "stateFor: registered with no focus at all is background" {
    try std.testing.expectEqual(
        implementation.AppState.background,
        implementation.stateFor(0, implementation.none_index),
    );
}

test "stateFor: an unregistered index stays unmounted even when nothing is focused" {
    try std.testing.expectEqual(
        implementation.AppState.unmounted,
        implementation.stateFor(implementation.none_index, implementation.none_index),
    );
}

test "inRange: an index below the count is in range" {
    try std.testing.expect(implementation.inRange(0, 1));
    try std.testing.expect(implementation.inRange(2, 3));
}

test "inRange: the count itself and beyond are out of range" {
    try std.testing.expect(!implementation.inRange(3, 3));
    try std.testing.expect(!implementation.inRange(9, 3));
}

test "inRange: an empty table has no valid index" {
    try std.testing.expect(!implementation.inRange(0, 0));
}

test "pushPlan: the first focus pushes nothing" {
    const plan = implementation.pushPlan(null, 7);
    try std.testing.expect(!plan.push);
    try std.testing.expectEqual(@as(u16, 0), plan.prev_id);
}

test "pushPlan: an idempotent re-tap pushes nothing" {
    const plan = implementation.pushPlan(7, 7);
    try std.testing.expect(!plan.push);
}

test "pushPlan: a switch records the outgoing id" {
    const plan = implementation.pushPlan(10, 20);
    try std.testing.expect(plan.push);
    try std.testing.expectEqual(@as(u16, 10), plan.prev_id);
}

test "pushPlan: id zero is a real id, not an absent focus" {
    const plan = implementation.pushPlan(0, 5);
    try std.testing.expect(plan.push);
    try std.testing.expectEqual(@as(u16, 0), plan.prev_id);
}

test "stackFull: room below the capacity" {
    try std.testing.expect(!implementation.stackFull(0, 1));
    try std.testing.expect(!implementation.stackFull(3, 4));
}

test "stackFull: at and past the capacity" {
    try std.testing.expect(implementation.stackFull(4, 4));
    try std.testing.expect(implementation.stackFull(5, 4));
}

test "stackFull: a zero capacity is always full" {
    try std.testing.expect(implementation.stackFull(0, 0));
}

test "adjustActive: a focus after the hole shifts down" {
    try std.testing.expectEqual(@as(i16, 2), implementation.adjustActive(3, 1));
}

test "adjustActive: a focus before the hole is untouched" {
    try std.testing.expectEqual(@as(i16, 1), implementation.adjustActive(1, 3));
}

test "adjustActive: a focus at the removed index is untouched" {
    try std.testing.expectEqual(@as(i16, 2), implementation.adjustActive(2, 2));
}

test "adjustActive: no focus stays none" {
    try std.testing.expectEqual(
        implementation.none_index,
        implementation.adjustActive(implementation.none_index, 0),
    );
}

test "TestTable.find: an empty table finds nothing" {
    try std.testing.expectEqual(implementation.none_index, TestTable.find(&[_]?*TestSlot{}, 1));
}

test "TestTable.find: a matching id reports its index" {
    var a = TestSlot{ .id = 10 };
    var b = TestSlot{ .id = 20 };
    const slots = [_]?*TestSlot{ &a, &b };
    try std.testing.expectEqual(@as(i16, 1), TestTable.find(&slots, 20));
}

test "TestTable.find: an absent id reports none" {
    var a = TestSlot{ .id = 10 };
    const slots = [_]?*TestSlot{&a};
    try std.testing.expectEqual(implementation.none_index, TestTable.find(&slots, 99));
}

test "TestTable.find: a NULL slot is skipped, not dereferenced" {
    var a = TestSlot{ .id = 1 };
    const slots = [_]?*TestSlot{ null, &a };
    try std.testing.expectEqual(@as(i16, 1), TestTable.find(&slots, 1));
    try std.testing.expectEqual(implementation.none_index, TestTable.find(&slots, 7));
}

test "TestTable.find: every slot NULL reports none" {
    const slots = [_]?*TestSlot{ null, null };
    try std.testing.expectEqual(implementation.none_index, TestTable.find(&slots, 0));
}

test "TestTable.find: the first match wins" {
    var a = TestSlot{ .id = 5 };
    var b = TestSlot{ .id = 5 };
    const slots = [_]?*TestSlot{ &a, &b };
    try std.testing.expectEqual(@as(i16, 0), TestTable.find(&slots, 5));
}

test "TestTable.find: id zero is searchable" {
    var a = TestSlot{ .id = 0 };
    const slots = [_]?*TestSlot{&a};
    try std.testing.expectEqual(@as(i16, 0), TestTable.find(&slots, 0));
}

test "TestTable.compactAt: removing the middle shifts the tail down" {
    var a = TestSlot{ .id = 1 };
    var b = TestSlot{ .id = 2 };
    var c = TestSlot{ .id = 3 };
    var slots = [_]?*TestSlot{ &a, &b, &c };
    TestTable.compactAt(&slots, 1);
    try std.testing.expectEqual(@as(u16, 1), slots[0].?.id);
    try std.testing.expectEqual(@as(u16, 3), slots[1].?.id);
}

test "TestTable.compactAt: removing the head shifts everything down" {
    var a = TestSlot{ .id = 1 };
    var b = TestSlot{ .id = 2 };
    var c = TestSlot{ .id = 3 };
    var slots = [_]?*TestSlot{ &a, &b, &c };
    TestTable.compactAt(&slots, 0);
    try std.testing.expectEqual(@as(u16, 2), slots[0].?.id);
    try std.testing.expectEqual(@as(u16, 3), slots[1].?.id);
}

test "TestTable.compactAt: removing the tail leaves the earlier slots alone" {
    var a = TestSlot{ .id = 1 };
    var b = TestSlot{ .id = 2 };
    var slots = [_]?*TestSlot{ &a, &b };
    TestTable.compactAt(&slots, 1);
    try std.testing.expectEqual(@as(u16, 1), slots[0].?.id);
    try std.testing.expectEqual(@as(u16, 2), slots[1].?.id);
}

test "TestTable.compactAt: a single-slot table needs no shifting" {
    var a = TestSlot{ .id = 1 };
    var slots = [_]?*TestSlot{&a};
    TestTable.compactAt(&slots, 0);
    try std.testing.expectEqual(@as(u16, 1), slots[0].?.id);
}

test "TestTable.compactAt: a NULL slot compacts like any other" {
    var a = TestSlot{ .id = 1 };
    var slots = [_]?*TestSlot{ &a, null, &a };
    TestTable.compactAt(&slots, 0);
    try std.testing.expect(slots[0] == null);
    try std.testing.expectEqual(@as(u16, 1), slots[1].?.id);
}

test "compact then fix up: the focus keeps pointing at the same app" {
    var a = TestSlot{ .id = 1 };
    var b = TestSlot{ .id = 2 };
    var c = TestSlot{ .id = 3 };
    var slots = [_]?*TestSlot{ &a, &b, &c };
    var active: i16 = 2; // focused on c
    TestTable.compactAt(&slots, 1); // remove b
    active = implementation.adjustActive(active, 1);
    try std.testing.expectEqual(@as(i16, 1), active);
    try std.testing.expectEqual(@as(u16, 3), slots[@intCast(active)].?.id);
}
