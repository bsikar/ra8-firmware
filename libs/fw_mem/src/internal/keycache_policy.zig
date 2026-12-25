//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Which cell `fw_keycache` evicts, and what a re-reference does to the
//! recency order. Two policies over the same lists: plain LRU keeps one
//! list, SLRU/2Q keeps a probationary scan absorber beside a protected hot set.
//!
//! The policy decides *which* cell goes, never *how many* are resident: both
//! settings hold residency <= `cell_count`, and both skip pinned cells.
//!
//! No `extern` and no engine calls: this file is a host test root on its own.

const std = @import("std");

const list = @import("keycache_list.zig");

const Cell = list.Cell;
const Segment = list.Segment;
/// `fw_keycache_evict_t`, an `enum : uint8_t`. Zero is LRU, so a zero-filled
/// config selects it.
pub const Evict = enum(u8) {
    lru = 0,
    slru = 1,
};

/// Which SLRU segment a cell is currently in, stored in `Cell.seg`. Under LRU
/// every cell stays `probation` and the tag is never read.
pub const Seg = enum(u8) {
    probation = 0,
    protected = 1,
};

/// The SLRU split, as `pub const` rather than the C-style `k_` enum the C used.
pub const split = struct {
    /// Protected share when the caller leaves `protected_pct` at zero.
    pub const default_pct: u32 = 75;
    /// Percent denominator, and the largest split a caller may ask for.
    pub const full_pct: u32 = 100;
};

/// Capacity of the protected segment for a given cell count and requested
/// share. A zero share selects `split.default_pct`.
pub fn protectedCap(cell_count: u32, protected_pct: u8) u32 {
    const pct: u32 = if (protected_pct == 0) split.default_pct else @min(@as(u32, protected_pct), split.full_pct);
    return @intCast((@as(u64, cell_count) * pct) / split.full_pct);
}

/// The recency apparatus of one cache: both segments and the protected
/// accounting. Laid out exactly as the C state spells it
/// (`pb_head`, `pb_tail`, `pt_head`, `pt_tail`, `protected_count`,
/// `protected_cap`), so grouping it costs nothing on the wire.
pub const Sets = extern struct {
    /// Probationary segment. Under LRU this is the single recency list.
    pb: Segment = .{},
    /// Protected segment. Empty under LRU.
    pt: Segment = .{},
    /// Cells currently in the protected segment.
    protected_count: u32 = 0,
    /// Protected capacity; 0 under LRU.
    protected_cap: u32 = 0,

    /// The segment cell `f` currently belongs to.
    fn segmentOf(self: *Sets, meta: []const Cell, f: u32) *Segment {
        return if (meta[f].seg == @backingInt(Seg.protected)) &self.pt else &self.pb;
    }

    /// Re-reference cell `f` under `policy`.
    ///
    /// LRU moves it to the MRU of the single list. SLRU promotes: a protected
    /// cell moves to the protected MRU; a probationary cell moves into the
    /// protected segment, demoting the protected LRU back to probation first
    /// when the segment is full.
    pub fn access(self: *Sets, meta: []Cell, policy: Evict, f: u32) void {
        if (f >= meta.len) return;
        if (policy != .slru) {
            self.pb.unlink(meta, f);
            self.pb.pushHead(meta, f);
            return;
        }
        if (meta[f].seg == @backingInt(Seg.protected)) {
            self.pt.unlink(meta, f);
            self.pt.pushHead(meta, f);
            return;
        }
        self.pb.unlink(meta, f);
        if (self.protected_count >= self.protected_cap) self.demoteLru(meta);
        meta[f].seg = @backingInt(Seg.protected);
        self.pt.pushHead(meta, f);
        self.protected_count +|= 1;
    }

    /// Move the protected LRU back to the probationary MRU, making room for a
    /// promotion. A no-op when the protected segment is empty.
    fn demoteLru(self: *Sets, meta: []Cell) void {
        const d = self.pt.tail;
        if (d < 0) return;
        const idx: u32 = @intCast(d);
        if (idx >= meta.len) return;
        self.pt.unlink(meta, idx);
        meta[idx].seg = @backingInt(Seg.probation);
        self.pb.pushHead(meta, idx);
        self.protected_count -|= 1;
    }

    /// The cell to evict: the probationary LRU that nobody holds, else the
    /// protected LRU that nobody holds, else null because every cell is pinned.
    ///
    /// Read-only, and O(1) in the common case: the scan only walks past pinned
    /// cells.
    pub fn pickVictim(self: Sets, meta: []const Cell) ?u32 {
        if (self.pb.firstUnpinned(meta)) |v| return v;
        return self.pt.firstUnpinned(meta);
    }

    /// Take cell `f` out of whichever segment holds it, keeping the protected
    /// accounting straight. The caller re-links it once it has been refilled.
    pub fn detach(self: *Sets, meta: []Cell, f: u32) void {
        if (f >= meta.len) return;
        const protected = meta[f].seg == @backingInt(Seg.protected);
        self.segmentOf(meta, f).unlink(meta, f);
        if (protected) self.protected_count -|= 1;
    }

    /// Put every cell in the probationary list, cold and unpinned, in index
    /// order, so the victim scan from the tail hands out cell 0 first.
    pub fn seed(self: *Sets, meta: []Cell) void {
        self.pb = .{};
        self.pt = .{};
        self.protected_count = 0;
        for (meta, 0..) |*cell, i| {
            cell.valid = 0;
            cell.pin_count = 0;
            cell.seg = @backingInt(Seg.probation);
            cell.hash_next = list.none;
            self.pb.pushHead(meta, @intCast(i));
        }
    }
};

comptime {
    // These six words replace six loose fields on `fw_keycache_t`, in the
    // order the header declares them.
    std.debug.assert(@offsetOf(Sets, "pb") == 0);
    std.debug.assert(@offsetOf(Sets, "pt") == 8);
    std.debug.assert(@offsetOf(Sets, "protected_count") == 16);
    std.debug.assert(@offsetOf(Sets, "protected_cap") == 20);
    std.debug.assert(@sizeOf(Sets) == 24);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const policy = @import("keycache_policy.zig");

    fn cells(comptime n: usize) [n]Cell {
        return @as([n]Cell, @splat(.{}));
    }

    /// One segment's cells from MRU to LRU.
    fn order(seg: Segment, meta: []const Cell, buf: []u32) []u32 {
        var cur = seg.head;
        var i: usize = 0;
        while (cur != -1 and i < buf.len) : (i += 1) {
            buf[i] = @intCast(cur);
            cur = meta[@intCast(cur)].next;
        }
        return buf[0..i];
    }

    test "protected cap takes the default share when the caller asks for none" {
        try std.testing.expectEqual(@as(u32, 3), policy.protectedCap(4, 0));
        try std.testing.expectEqual(@as(u32, 75), policy.protectedCap(100, 0));
    }

    test "protected cap honours an explicit share" {
        try std.testing.expectEqual(@as(u32, 5), policy.protectedCap(10, 50));
        try std.testing.expectEqual(@as(u32, 10), policy.protectedCap(10, 100));
    }

    test "a small cache can round its protected segment down to nothing" {
        try std.testing.expectEqual(@as(u32, 0), policy.protectedCap(1, 50));
    }

    test "seed puts every cell cold in probation, tail first by index" {
        var meta = cells(3);
        var sets: Sets = .{};

        sets.seed(&meta);

        try std.testing.expectEqual(@as(i32, 0), sets.pb.tail);
        try std.testing.expectEqual(@as(i32, 2), sets.pb.head);
        try std.testing.expectEqual(@as(i32, -1), sets.pt.head);
        for (meta) |c| {
            try std.testing.expectEqual(@as(u8, 0), c.valid);
            try std.testing.expectEqual(@as(u16, 0), c.pin_count);
            try std.testing.expectEqual(@backingInt(Seg.probation), c.seg);
        }
    }

    test "the first victim of a fresh cache is cell 0" {
        var meta = cells(4);
        var sets: Sets = .{};
        sets.seed(&meta);

        try std.testing.expectEqual(@as(?u32, 0), sets.pickVictim(&meta));
    }

    test "LRU access moves the cell to the MRU and touches no segment tag" {
        var meta = cells(3);
        var sets: Sets = .{};
        sets.seed(&meta);

        sets.access(&meta, .lru, 0);

        var buf: [3]u32 = undefined;
        try std.testing.expectEqualSlices(u32, &.{ 0, 2, 1 }, order(sets.pb, &meta, &buf));
        try std.testing.expectEqual(@backingInt(Seg.probation), meta[0].seg);
        try std.testing.expectEqual(@as(u32, 0), sets.protected_count);
    }

    test "LRU never moves a cell into the protected segment" {
        var meta = cells(3);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;

        for (0..3) |_| sets.access(&meta, .lru, 1);

        try std.testing.expectEqual(@as(i32, -1), sets.pt.head);
        try std.testing.expectEqual(@as(u32, 0), sets.protected_count);
    }

    test "SLRU promotes a probationary cell into the protected segment" {
        var meta = cells(4);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;

        sets.access(&meta, .slru, 1);

        try std.testing.expectEqual(@backingInt(Seg.protected), meta[1].seg);
        try std.testing.expectEqual(@as(i32, 1), sets.pt.head);
        try std.testing.expectEqual(@as(u32, 1), sets.protected_count);
    }

    test "SLRU re-touching a protected cell keeps it protected at the MRU" {
        var meta = cells(4);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;

        sets.access(&meta, .slru, 1);
        sets.access(&meta, .slru, 2);
        sets.access(&meta, .slru, 1);

        var buf: [4]u32 = undefined;
        try std.testing.expectEqualSlices(u32, &.{ 1, 2 }, order(sets.pt, &meta, &buf));
        try std.testing.expectEqual(@as(u32, 2), sets.protected_count);
    }

    test "a full protected segment demotes its LRU back to probation" {
        var meta = cells(4);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;

        sets.access(&meta, .slru, 0);
        sets.access(&meta, .slru, 1);
        sets.access(&meta, .slru, 2);

        // 0 was the protected LRU, so it is the one that went back.
        try std.testing.expectEqual(@backingInt(Seg.probation), meta[0].seg);
        try std.testing.expectEqual(@as(u32, 2), sets.protected_count);
        var buf: [4]u32 = undefined;
        try std.testing.expectEqualSlices(u32, &.{ 2, 1 }, order(sets.pt, &meta, &buf));
        try std.testing.expectEqual(@as(i32, 0), sets.pb.head);
    }

    test "a zero-capacity protected segment promotes without demoting anything" {
        var meta = cells(2);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 0;

        sets.access(&meta, .slru, 0);

        try std.testing.expectEqual(@backingInt(Seg.protected), meta[0].seg);
        try std.testing.expectEqual(@as(u32, 1), sets.protected_count);
    }

    test "the victim comes from probation before protected" {
        var meta = cells(3);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;
        sets.access(&meta, .slru, 0);

        // 0 is protected now; 1 is the probationary LRU.
        try std.testing.expectEqual(@as(?u32, 1), sets.pickVictim(&meta));
    }

    test "a pinned probationary cell is skipped, not evicted" {
        var meta = cells(3);
        var sets: Sets = .{};
        sets.seed(&meta);
        meta[0].pin_count = 1;

        try std.testing.expectEqual(@as(?u32, 1), sets.pickVictim(&meta));
    }

    test "the protected LRU is the victim once probation is empty or pinned" {
        var meta = cells(2);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;
        sets.access(&meta, .slru, 0);
        sets.access(&meta, .slru, 1);

        try std.testing.expectEqual(@as(?u32, 0), sets.pickVictim(&meta));
    }

    test "no victim when every cell is pinned" {
        var meta = cells(3);
        var sets: Sets = .{};
        sets.seed(&meta);
        for (&meta) |*c| c.pin_count = 1;

        try std.testing.expectEqual(@as(?u32, null), sets.pickVictim(&meta));
    }

    test "detaching a protected cell decrements the protected count" {
        var meta = cells(3);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;
        sets.access(&meta, .slru, 0);

        sets.detach(&meta, 0);

        try std.testing.expectEqual(@as(u32, 0), sets.protected_count);
        try std.testing.expectEqual(@as(i32, -1), sets.pt.head);
    }

    test "detaching a probationary cell leaves the protected count alone" {
        var meta = cells(3);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;
        sets.access(&meta, .slru, 0);

        sets.detach(&meta, 1);

        try std.testing.expectEqual(@as(u32, 1), sets.protected_count);
    }

    test "a scan of cold keys cannot displace the protected set" {
        var meta = cells(4);
        var sets: Sets = .{};
        sets.seed(&meta);
        sets.protected_cap = 2;
        // Two cells earn protection.
        sets.access(&meta, .slru, 0);
        sets.access(&meta, .slru, 1);

        // A flood of one-shot inserts recycles only the probationary pair.
        for (0..8) |_| {
            const v = sets.pickVictim(&meta) orelse return error.TestUnexpectedResult;
            try std.testing.expect(v == 2 or v == 3);
            sets.detach(&meta, v);
            meta[v].seg = @backingInt(Seg.probation);
            sets.pb.pushHead(&meta, v);
        }

        try std.testing.expectEqual(@backingInt(Seg.protected), meta[0].seg);
        try std.testing.expectEqual(@backingInt(Seg.protected), meta[1].seg);
    }

    test "the grouped recency words are the six the C state spelled loose" {
        try std.testing.expectEqual(@as(usize, 24), @sizeOf(Sets));
        try std.testing.expectEqual(@as(usize, 16), @offsetOf(Sets, "protected_count"));
    }

    test "protectedCap clamps shares over 100 and detach saturates at zero" {
        try std.testing.expectEqual(std.math.maxInt(u32), policy.protectedCap(std.math.maxInt(u32), 255));
        var meta = cells(2);
        var sets: Sets = .{};
        sets.seed(&meta);
        meta[0].seg = @backingInt(Seg.protected);
        sets.protected_count = 0;
        sets.detach(&meta, 0);
        try std.testing.expectEqual(@as(u32, 0), sets.protected_count);
    }
};
