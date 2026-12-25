//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os_audio.queue`: gapless next-track lookahead,
//! queue wrap/repeat/shuffle invariants, CUE span bounds, and CRC-32
//! protected audiobook bookmark persistence.

const std = @import("std");
const audio = @import("fw_os_audio");
const qmod = audio.queue;

fn makeTrack(id: u32, duration_ms: u32) qmod.QueueTrack {
    var t: qmod.QueueTrack = .{
        .track_id = id,
        .duration_ms = duration_ms,
        .sample_rate_hz = 48_000,
        .bit_depth = 24,
        .codec = .flac,
    };
    t.setTitle("Track");
    t.setArtist("Artist");
    return t;
}

test "queue repeat modes: off, all, and one" {
    var q: qmod.PlaybackQueue = .{};
    const items = [_]qmod.QueueTrack{
        makeTrack(1, 10_000),
        makeTrack(2, 10_000),
        makeTrack(3, 10_000),
    };

    // repeat = .off stops at end of queue
    try q.replace(&items, 0, .off, false, 0);
    try std.testing.expectEqual(@as(u32, 1), q.current().?.track_id);
    try std.testing.expectEqual(@as(u32, 2), q.peekGaplessNext().?.track_id);
    try std.testing.expectEqual(@as(u32, 2), q.advanceGapless().?.track_id);
    try std.testing.expectEqual(@as(u32, 3), q.advanceGapless().?.track_id);
    try std.testing.expect(q.peekGaplessNext() == null);
    try std.testing.expect(q.advanceGapless() == null);

    // repeat = .all wraps seamlessly back to track 1
    q.repeat = .all;
    try std.testing.expectEqual(@as(u32, 1), q.peekGaplessNext().?.track_id);
    try std.testing.expectEqual(@as(u32, 1), q.advanceGapless().?.track_id);

    // repeat = .one repeats current track on gapless advance, but manual next advances
    q.repeat = .one;
    try std.testing.expectEqual(@as(u32, 1), q.peekGaplessNext().?.track_id);
    try std.testing.expectEqual(@as(u32, 1), q.advanceGapless().?.track_id);
    try std.testing.expectEqual(@as(u32, 2), q.advanceManualNext().?.track_id);
}

test "prev respects 3s restart threshold, force_previous, and repeat-all wrap" {
    var q: qmod.PlaybackQueue = .{};
    const items = [_]qmod.QueueTrack{
        makeTrack(10, 60_000),
        makeTrack(20, 60_000),
        makeTrack(30, 60_000),
    };
    try q.replace(&items, 1, .off, false, 0);

    // >= 3s elapsed restarts current track unless forced
    try std.testing.expectEqual(qmod.PrevOutcome.restarted, q.stepPrev(5_000, false));
    try std.testing.expectEqual(@as(u32, 20), q.current().?.track_id);

    // forced previous jumps back even past 3s
    try std.testing.expectEqual(qmod.PrevOutcome.moved, q.stepPrev(5_000, true));
    try std.testing.expectEqual(@as(u32, 10), q.current().?.track_id);

    // at index 0 with repeat=off stays at start
    try std.testing.expectEqual(qmod.PrevOutcome.restarted, q.stepPrev(500, false));
    try std.testing.expectEqual(@as(u32, 10), q.current().?.track_id);

    // at index 0 with repeat=all wraps to last track
    q.repeat = .all;
    try std.testing.expectEqual(qmod.PrevOutcome.moved, q.stepPrev(500, false));
    try std.testing.expectEqual(@as(u32, 30), q.current().?.track_id);
}

test "deterministic shuffle anchors current track and visits every track once" {
    var q: qmod.PlaybackQueue = .{};
    var items: [8]qmod.QueueTrack = undefined;
    for (&items, 0..) |*slot, i| {
        slot.* = makeTrack(@intCast(100 + i), 30_000);
    }
    try q.replace(&items, 3, .off, false, 0);
    try std.testing.expectEqual(@as(u32, 103), q.current().?.track_id);

    // Turning shuffle on anchors active track (103) at order[0], cursor=0
    q.setShuffle(true, 0xCAFE_BABE);
    try std.testing.expectEqual(@as(u16, 0), q.cursor);
    try std.testing.expectEqual(@as(u32, 103), q.current().?.track_id);

    // Walk entire queue and verify every track ID 100..107 appears exactly once
    var seen: [8]bool = @splat(false);
    var visited: usize = 0;
    while (true) {
        const cur = q.current().?;
        const idx = cur.track_id - 100;
        try std.testing.expect(!seen[idx]);
        seen[idx] = true;
        visited += 1;
        if (q.advanceGapless() == null) break;
    }
    try std.testing.expectEqual(@as(usize, 8), visited);

    // Disabling shuffle preserves current track without jumping
    const active_id = q.current().?.track_id;
    q.setShuffle(false, 0);
    try std.testing.expectEqual(active_id, q.current().?.track_id);
    try std.testing.expectEqual(@as(u16, @intCast(active_id - 100)), q.cursor);
}

test "CUE track span calculations" {
    const cue_track: qmod.QueueTrack = .{
        .track_id = 7,
        .duration_ms = 600_000,
        .cue_start_ms = 120_000,
        .cue_end_ms = 305_000,
    };
    try std.testing.expect(cue_track.isCueSpan());
    try std.testing.expectEqual(@as(u32, 120_000), cue_track.effectiveStartMs());
    try std.testing.expectEqual(@as(u32, 305_000), cue_track.effectiveEndMs());
    try std.testing.expectEqual(@as(u32, 185_000), cue_track.effectiveDurationMs());
}

test "BookmarkStore save, smart rewind, LRU eviction, and CRC-32 serialization" {
    var store: qmod.BookmarkStore = .{};
    store.save(1001, 45_000, 2, 125, 1_000);
    store.save(1002, 1_200, 0, 100, 2_000);

    // Smart 2-second rewind saturates at 0
    try std.testing.expectEqual(@as(u32, 43_000), store.resumePositionMs(1001).?);
    try std.testing.expectEqual(@as(u32, 0), store.resumePositionMs(1002).?);

    // Round-trip CRC-32 serialization
    var raw: [qmod.BookmarkStore.max_serialized_bytes]u8 = undefined;
    const encoded = try store.serialize(&raw);

    var restored: qmod.BookmarkStore = .{};
    try restored.deserialize(encoded);
    try std.testing.expectEqual(@as(usize, 2), restored.count());
    try std.testing.expectEqual(@as(u32, 45_000), restored.lookup(1001).?.position_ms);
    try std.testing.expectEqual(@as(u16, 125), restored.lookup(1001).?.speed_x100);

    // Single bit flip invalidates CRC-32 and leaves target store untouched
    var corrupted: [qmod.BookmarkStore.max_serialized_bytes]u8 = undefined;
    @memcpy(corrupted[0..encoded.len], encoded);
    corrupted[10] ^= 0x01;
    try std.testing.expectError(error.CorruptData, restored.deserialize(corrupted[0..encoded.len]));

    // LRU eviction when exceeding max_bookmarks (32)
    store.clear();
    for (0..qmod.max_bookmarks + 2) |i| {
        store.save(@intCast(500 + i), @intCast(i * 1000), 0, 100, @intCast(100 + i));
    }
    try std.testing.expectEqual(qmod.max_bookmarks, store.count());
    try std.testing.expect(store.lookup(500) == null);
    try std.testing.expect(store.lookup(501) == null);
    try std.testing.expect(store.lookup(502) != null);
    try std.testing.expect(store.lookup(@intCast(500 + qmod.max_bookmarks + 1)) != null);
}
