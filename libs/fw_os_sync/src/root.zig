//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_os_sync`: Standalone zero-dependency pure-Zig offline sync queue,
//! deterministic Lamport conflict resolver, and battery/thermal/audio-aware
//! sync scheduler.

pub const sync_queue = @import("sync_queue.zig");
pub const conflict = @import("conflict.zig");
pub const sync_scheduler = @import("sync_scheduler.zig");

pub const QueueError = sync_queue.Error;
pub const MutationKind = sync_queue.MutationKind;
pub const Mutation = sync_queue.Mutation;
pub const QueueEntry = sync_queue.QueueEntry;
pub const BackoffConfig = sync_queue.BackoffConfig;
pub const EnqueueOutcome = sync_queue.EnqueueOutcome;
pub const RetryOutcome = sync_queue.RetryOutcome;
pub const SyncQueue = sync_queue.SyncQueue;
pub const DefaultSyncQueue = sync_queue.DefaultSyncQueue;

pub const ConflictPolicy = conflict.ConflictPolicy;
pub const LamportClock = conflict.LamportClock;
pub const ReadingPosition = conflict.ReadingPosition;
pub const PositionWinner = conflict.PositionWinner;
pub const PositionReason = conflict.PositionReason;
pub const PositionResolution = conflict.PositionResolution;
pub const AnnotationKind = conflict.AnnotationKind;
pub const Annotation = conflict.Annotation;
pub const MergeSummary = conflict.MergeSummary;

pub const ThermalTier = sync_scheduler.ThermalTier;
pub const AudioWorkload = sync_scheduler.AudioWorkload;
pub const SyncJobKind = sync_scheduler.SyncJobKind;
pub const SystemState = sync_scheduler.SystemState;
pub const SchedulerConfig = sync_scheduler.SchedulerConfig;
pub const GateAction = sync_scheduler.GateAction;
pub const GateReason = sync_scheduler.GateReason;
pub const GateDecision = sync_scheduler.GateDecision;
pub const SyncScheduler = sync_scheduler.SyncScheduler;

comptime {
    _ = sync_queue;
    _ = conflict;
    _ = sync_scheduler;
}

const std = @import("std");

test "fw_os_sync end-to-end offline reading -> CRC persist -> Wi-Fi wake batch -> conflict modal" {
    var clock = LamportClock.init(1, 10);
    var q = SyncQueue(8).init(.{});
    var sched = SyncScheduler.init(.{});

    // Offline session: 12 page turns coalesce into 1 progress delta + 1 protected highlight.
    var p: u32 = 50;
    while (p < 62) : (p += 1) {
        const ts = clock.tick();
        const m = try Mutation.init(.kosync_progress, "book-neuromancer", 0, ts, p * 500, "p=61");
        _ = try q.enqueue(m);
    }
    const hl_ts = clock.tick();
    const hl_out = try q.enqueue(try Mutation.init(.highlight, "book-neuromancer", 77, hl_ts, 32_000, "sky was the color"));
    try std.testing.expectEqual(@as(usize, 2), q.count());

    // Persist across deep sleep with CRC-32 and restore.
    var buf: [SyncQueue(8).max_serialized_bytes]u8 = undefined;
    const wire = try q.serialize(&buf);
    var restored = try SyncQueue(8).deserialize(wire, .{});
    try std.testing.expectEqual(@as(usize, 2), restored.count());

    // Wi-Fi wakes while battery=65%, thermal=normal, audio=idle -> batch both items.
    const gate = sched.evaluate(.kosync_delta, .{
        .battery_pct = 65,
        .wifi_connected = true,
        .wifi_just_woke = true,
        .pending_kosync_deltas = @intCast(restored.count()),
        .now_ms = 40_000,
    });
    try std.testing.expectEqual(GateAction.run_batched, gate.action);
    try std.testing.expectEqual(@as(u8, 2), gate.recommended_batch_limit);

    var batch: [4]u64 = undefined;
    const n_ready = restored.collectReadyBatch(40_000, batch[0..gate.recommended_batch_limit]);
    try std.testing.expectEqual(@as(usize, 2), n_ready);
    // Highlight dispatches before progress delta.
    try std.testing.expectEqual(hl_out.seq, batch[0]);

    // Server reports a large cross-device jump -> modal required; highlight union preserves both.
    const pos_res = conflict.resolveReadingPosition(
        .{ .doc_id_hash = 0x99, .page = 61, .progress_permille = 305, .lamport_ts = hl_ts, .device_id = 1 },
        .{ .doc_id_hash = 0x99, .page = 140, .progress_permille = 700, .lamport_ts = hl_ts + 2, .device_id = 2 },
        .merge_union,
        conflict.default_jump_threshold_permille,
    );
    try std.testing.expect(pos_res.needs_user_modal);
    try std.testing.expectEqual(PositionWinner.prompt_user, pos_res.winner);

    for (batch[0..n_ready]) |seq| {
        try std.testing.expect(restored.ackSuccess(seq));
    }
    sched.recordFlush(40_000, true);
    try std.testing.expectEqual(@as(usize, 0), restored.count());
}
