//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_os_sync`: Standalone zero-dependency pure-Zig offline sync queue,
//! deterministic Lamport conflict resolver, battery/thermal/audio-aware sync
//! scheduler, OPDS 1.2 catalog browser, CRC-32 `'FBK1'` backup archive, strict
//! RFC 8259 KOSync JSON codec, and crash-safe CRC-32 delta WAL.

pub const sync_queue = @import("sync_queue.zig");
pub const conflict = @import("conflict.zig");
pub const sync_scheduler = @import("sync_scheduler.zig");
pub const opds_catalog = @import("opds_catalog.zig");
pub const backup_bundle = @import("backup_bundle.zig");
pub const kosync_codec = @import("kosync_codec.zig");
pub const sync_journal = @import("sync_journal.zig");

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

pub const OpdsError = opds_catalog.Error;
pub const AcquisitionFormat = opds_catalog.AcquisitionFormat;
pub const FormatMask = opds_catalog.FormatMask;
pub const CatalogEntry = opds_catalog.CatalogEntry;
pub const CatalogPage = opds_catalog.CatalogPage;
pub const CatalogBrowser = opds_catalog.CatalogBrowser;
pub const SdSpaceGuard = opds_catalog.SdSpaceGuard;
pub const DownloadState = opds_catalog.DownloadState;
pub const DownloadJob = opds_catalog.DownloadJob;
pub const DownloadQueue = opds_catalog.DownloadQueue;

pub const BackupError = backup_bundle.Error;
pub const SectionKind = backup_bundle.SectionKind;
pub const BundleHeader = backup_bundle.BundleHeader;
pub const SectionView = backup_bundle.SectionView;
pub const BundleWriter = backup_bundle.BundleWriter;
pub const BundleReader = backup_bundle.BundleReader;

pub const KosyncError = kosync_codec.Error;
pub const KosyncProgress = kosync_codec.KosyncProgress;
pub const KosyncParseOptions = kosync_codec.ParseOptions;

pub const JournalError = sync_journal.Error;
pub const RecordOp = sync_journal.RecordOp;
pub const LiveRecord = sync_journal.LiveRecord;
pub const RecoveryStats = sync_journal.RecoveryStats;
pub const CompactionStats = sync_journal.CompactionStats;
pub const SyncJournal = sync_journal.SyncJournal;

comptime {
    _ = sync_queue;
    _ = conflict;
    _ = sync_scheduler;
    _ = opds_catalog;
    _ = backup_bundle;
    _ = kosync_codec;
    _ = sync_journal;
}

const std = @import("std");

test "fw_os_sync end-to-end offline reading -> CRC persist -> Wi-Fi wake batch -> conflict modal" {
    var clock = LamportClock.init(1, 10);
    var q = SyncQueue(8).init(.{});
    var sched = SyncScheduler.init(.{});

    var p: u32 = 50;
    while (p < 62) : (p += 1) {
        const ts = clock.tick();
        const m = try Mutation.init(.kosync_progress, "book-neuromancer", 0, ts, p * 500, "p=61");
        _ = try q.enqueue(m);
    }
    const hl_ts = clock.tick();
    const hl_out = try q.enqueue(try Mutation.init(.highlight, "book-neuromancer", 77, hl_ts, 32_000, "sky was the color"));
    try std.testing.expectEqual(@as(usize, 2), q.count());

    var buf: [SyncQueue(8).max_serialized_bytes]u8 = undefined;
    const wire = try q.serialize(&buf);
    var restored = try SyncQueue(8).deserialize(wire, .{});
    try std.testing.expectEqual(@as(usize, 2), restored.count());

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
    try std.testing.expectEqual(hl_out.seq, batch[0]);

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

test "fw_os_sync Phase 2 end-to-end OPDS gated download + FBK1 secret-free backup" {
    const feed =
        \\<feed xmlns="http://www.w3.org/2005/Atom">
        \\  <title>Library</title>
        \\  <entry>
        \\    <id>b1</id>
        \\    <title>Foundation</title>
        \\    <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/books/foundation.epub" length="1048576"/>
        \\  </entry>
        \\</feed>
    ;

    const page = try opds_catalog.parseOpdsFeed(feed, FormatMask.books_only);
    try std.testing.expectEqual(@as(usize, 1), page.entry_count);

    var dq = DownloadQueue(4).init(.{});
    const job_id = try dq.enqueue(&page.entries[0], .{ .free_bytes = 256 * 1024 * 1024 });

    var sched = SyncScheduler.init(.{});
    try std.testing.expectEqual(
        GateAction.defer_job,
        sched.evaluate(.opds_bulk_download, .{ .battery_pct = 15, .wifi_connected = true }).action,
    );
    try std.testing.expectEqual(
        GateAction.run_now,
        sched.evaluate(.opds_bulk_download, .{ .battery_pct = 15, .on_external_power = true, .wifi_connected = true }).action,
    );
    try std.testing.expect(dq.markComplete(job_id));

    var raw: [512]u8 = undefined;
    var w = try BundleWriter.init(&raw, 1_798_070_400, 7);
    try w.addSection(.bookmarks, "foundation.epub", "page=1");
    try w.addSection(.eq_presets, "neutral", "0,0,0,0,0");
    const archive = try w.finish();

    var r = try BundleReader.open(archive);
    try std.testing.expectEqual(@as(u16, 2), r.header.section_count);
    const s1 = (try r.nextSection()).?;
    try std.testing.expectEqual(SectionKind.bookmarks, s1.kind);
    const s2 = (try r.nextSection()).?;
    try std.testing.expectEqual(SectionKind.eq_presets, s2.kind);
    try std.testing.expect((try r.nextSection()) == null);
}

test "fw_os_sync Phase 3 end-to-end KOSync JSON codec + crash-safe WAL recovery" {
    const md5 = "0123456789abcdef0123456789abcdef";
    const prog = try KosyncProgress.init(md5, "/body/p[42]", 612_000, "RA8-Ereader", "dev-01", 1_798_070_400);

    var json_buf: [256]u8 = undefined;
    const json = try kosync_codec.formatProgressJson(&prog, &json_buf);
    const parsed = try kosync_codec.parseProgressJson(json, .{});
    try std.testing.expectEqual(@as(u16, 612), parsed.percentagePermille());

    const Wal = SyncJournal(1024, 8);
    var wal = Wal.init(100);
    try wal.appendPut(.kosync_progress, parsed.documentSlice(), 0, 101, 5_000, parsed.progressSlice());
    const recovered = try Wal.recover(wal.bytes());
    try std.testing.expect(!recovered.stats.recovered_from_torn_write);
    try std.testing.expectEqual(@as(u32, 1), recovered.stats.valid_records);
    try std.testing.expectEqual(@as(u64, 101), recovered.stats.high_water_lamport);
}
