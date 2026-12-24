//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The calls a client has sent and not yet had answered.

/// A fixed table from request id to whoever is waiting on it.
///
/// The waiter is a number of the caller's choosing: an index, a handle, a
/// pointer as an integer. The table only keeps it and hands it back.
pub fn Pending(comptime capacity: usize) type {
    return struct {
        const Self = @This();
        const Slot = struct { id: u32, waiter: usize };

        slots: [capacity]?Slot = @splat(null),
        next_id: u32 = 1,

        /// Reserve an id for `waiter`, or `TableFull` if every slot is taken.
        pub fn add(self: *Self, waiter: usize) error{TableFull}!u32 {
            const slot = for (&self.slots) |*slot| {
                if (slot.* == null) break slot;
            } else return error.TableFull;

            // After 2^32 calls the counter comes round to ids that may still
            // be waiting. At most `capacity` are, so this ends.
            var id = self.next_id;
            for (0..capacity) |_| {
                if (self.find(id) == null) break;
                id +%= 1;
            }
            self.next_id = id +% 1;
            slot.* = .{ .id = id, .waiter = waiter };
            return id;
        }

        /// Release `id` and return its waiter, or `UnknownId`.
        pub fn take(self: *Self, id: u32) error{UnknownId}!usize {
            const slot = self.find(id) orelse return error.UnknownId;
            defer slot.* = null;
            return slot.*.?.waiter;
        }

        /// Release `id` if present without failing when already cleared.
        pub fn remove(self: *Self, id: u32) bool {
            const slot = self.find(id) orelse return false;
            slot.* = null;
            return true;
        }

        pub fn count(self: *const Self) usize {
            var total: usize = 0;
            for (self.slots) |slot| total += @intFromBool(slot != null);
            return total;
        }

        fn find(self: *Self, id: u32) ?*?Slot {
            for (&self.slots) |*slot| {
                if (slot.*) |held| if (held.id == id) return slot;
            }
            return null;
        }
    };
}

const std = @import("std");
const testing = std.testing;

test "each call gets its own id and gets its waiter back" {
    var table: Pending(3) = .{};
    const first = try table.add(100);
    const second = try table.add(200);
    try testing.expect(first != second);
    try testing.expectEqual(@as(usize, 2), table.count());

    try testing.expectEqual(@as(usize, 200), try table.take(second));
    try testing.expectEqual(@as(usize, 100), try table.take(first));
    try testing.expectEqual(@as(usize, 0), table.count());
}

test "a full table refuses the next call and keeps the ones it has" {
    var table: Pending(2) = .{};
    const first = try table.add(1);
    _ = try table.add(2);
    try testing.expectError(error.TableFull, table.add(3));
    try testing.expectEqual(@as(usize, 2), table.count());

    _ = try table.take(first);
    _ = try table.add(3);
}

test "an id that was never issued, or was already answered, is unknown" {
    var table: Pending(2) = .{};
    try testing.expectError(error.UnknownId, table.take(1));
    const id = try table.add(7);
    _ = try table.take(id);
    try testing.expectError(error.UnknownId, table.take(id));
}

test "remove releases an active id and safely returns false if already absent" {
    var table: Pending(2) = .{};
    try testing.expect(!table.remove(99));
    const id = try table.add(42);
    try testing.expect(table.remove(id));
    try testing.expectEqual(@as(usize, 0), table.count());
    try testing.expect(!table.remove(id));
}

test "when the counter wraps it steps over ids still in flight" {
    var table: Pending(3) = .{};
    table.next_id = std.math.maxInt(u32);
    const last = try table.add(1);
    const zero = try table.add(2);
    try testing.expectEqual(@as(u32, std.math.maxInt(u32)), last);
    try testing.expectEqual(@as(u32, 0), zero);

    table.next_id = last;
    const fresh = try table.add(3);
    try testing.expectEqual(@as(u32, 1), fresh);
    try testing.expectEqual(@as(usize, 3), try table.take(fresh));
}
