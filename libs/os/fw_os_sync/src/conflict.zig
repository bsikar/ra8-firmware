//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic Lamport-clock and `keep_local`/`keep_remote`/`merge_union`
//! conflict resolver for reading positions and user annotations.
//!
//! Safety invariants:
//! - Highlights, bookmarks, and user notes from either replica are NEVER
//!   silently dropped during merge.
//! - Ambiguous multi-device reading-position jumps are flagged for an explicit
//!   user conflict modal rather than silently overwriting the reader's place.

const std = @import("std");

pub const ConflictPolicy = enum(u8) {
    keep_local = 0,
    keep_remote = 1,
    merge_union = 2,
};

/// Monotonic Lamport logical clock with deterministic `device_id` tie-breaker.
pub const LamportClock = struct {
    counter: u64 = 0,
    device_id: u32,

    pub fn init(device_id: u32, initial_counter: u64) LamportClock {
        return .{
            .counter = initial_counter,
            .device_id = device_id,
        };
    }

    pub fn tick(self: *LamportClock) u64 {
        self.counter +|= 1;
        return self.counter;
    }

    pub fn observe(self: *LamportClock, remote_ts: u64) u64 {
        self.counter = @max(self.counter, remote_ts) +| 1;
        return self.counter;
    }

    pub fn compare(a_ts: u64, a_dev: u32, b_ts: u64, b_dev: u32) std.math.Order {
        if (a_ts < b_ts) return .lt;
        if (a_ts > b_ts) return .gt;
        if (a_dev < b_dev) return .lt;
        if (a_dev > b_dev) return .gt;
        return .eq;
    }
};

/// Reading position snapshot for KOSync-style document progress sync.
pub const ReadingPosition = struct {
    doc_id_hash: u64,
    page: u32,
    /// Progress in permille (`0..1000`, i.e., 0.0% .. 100.0%).
    progress_permille: u16,
    lamport_ts: u64,
    device_id: u32,
    updated_epoch: i64 = 0,
};

pub const PositionWinner = enum(u8) {
    local = 0,
    remote = 1,
    prompt_user = 2,
};

pub const PositionReason = enum(u8) {
    identical = 0,
    local_newer = 1,
    remote_newer = 2,
    policy_override = 3,
    ambiguous_jump_modal = 4,
};

pub const PositionResolution = struct {
    winner: PositionWinner,
    resolved: ReadingPosition,
    needs_user_modal: bool,
    delta_permille: u16,
    reason: PositionReason,
};

/// Default threshold (5.0% of book) above which cross-device jumps ask the user.
pub const default_jump_threshold_permille: u16 = 50;

fn absDiffU16(a: u16, b: u16) u16 {
    return if (a >= b) a - b else b - a;
}

/// Resolves a local vs. remote `ReadingPosition` deterministically.
/// Under `.merge_union`, cross-device jumps that exceed `jump_threshold_permille`
/// or move backward relative to the local position flag `needs_user_modal = true`
/// so the OS UI can prompt the user (Keep Local / Jump to Remote).
pub fn resolveReadingPosition(
    local: ReadingPosition,
    remote: ReadingPosition,
    policy: ConflictPolicy,
    jump_threshold_permille: u16,
) PositionResolution {
    const delta = absDiffU16(local.progress_permille, remote.progress_permille);

    if (local.page == remote.page and local.progress_permille == remote.progress_permille) {
        const ord = LamportClock.compare(local.lamport_ts, local.device_id, remote.lamport_ts, remote.device_id);
        return .{
            .winner = if (ord == .lt) .remote else .local,
            .resolved = if (ord == .lt) remote else local,
            .needs_user_modal = false,
            .delta_permille = 0,
            .reason = .identical,
        };
    }

    switch (policy) {
        .keep_local => return .{
            .winner = .local,
            .resolved = local,
            .needs_user_modal = false,
            .delta_permille = delta,
            .reason = .policy_override,
        },
        .keep_remote => return .{
            .winner = .remote,
            .resolved = remote,
            .needs_user_modal = false,
            .delta_permille = delta,
            .reason = .policy_override,
        },
        .merge_union => {},
    }

    const cross_device = local.device_id != remote.device_id;
    const ord = LamportClock.compare(local.lamport_ts, local.device_id, remote.lamport_ts, remote.device_id);
    const same_lamport = local.lamport_ts == remote.lamport_ts;

    if (cross_device) {
        // Concurrent edits at the same Lamport tick, large cross-device jump, or
        // remote trying to pull the reader backward are ambiguous -> prompt modal.
        const large_jump = delta >= jump_threshold_permille;
        const backward_remote = (ord == .lt) and (remote.progress_permille < local.progress_permille);
        if (same_lamport or large_jump or backward_remote) {
            return .{
                .winner = .prompt_user,
                .resolved = local,
                .needs_user_modal = true,
                .delta_permille = delta,
                .reason = .ambiguous_jump_modal,
            };
        }
    }

    if (ord == .lt) {
        return .{
            .winner = .remote,
            .resolved = remote,
            .needs_user_modal = false,
            .delta_permille = delta,
            .reason = .remote_newer,
        };
    }
    return .{
        .winner = .local,
        .resolved = local,
        .needs_user_modal = false,
        .delta_permille = delta,
        .reason = .local_newer,
    };
}

pub const AnnotationKind = enum(u8) {
    bookmark = 0,
    highlight = 1,
    user_note = 2,
};

/// Immutable-ID user annotation record (bookmark, highlight, or margin note).
pub const Annotation = struct {
    id: u64,
    kind: AnnotationKind,
    page: u32,
    start_offset: u32 = 0,
    end_offset: u32 = 0,
    lamport_ts: u64,
    device_id: u32,
    deleted: bool = false,
    text_hash: u64 = 0,
};

pub const MergeSummary = struct {
    merged_len: usize = 0,
    kept_local_only: usize = 0,
    added_from_remote: usize = 0,
    resolved_collisions: usize = 0,
    diverged_note_conflicts: usize = 0,
    truncated: bool = false,
};

fn resolveAnnotationCollision(
    local: Annotation,
    remote: Annotation,
    policy: ConflictPolicy,
    diverged_note: *bool,
) Annotation {
    // If one side deleted and the other side edited with a newer Lamport tick,
    // edit-wins prevents accidental note/highlight loss.
    if (local.deleted != remote.deleted) {
        if (!local.deleted and local.lamport_ts >= remote.lamport_ts) return local;
        if (!remote.deleted and remote.lamport_ts >= local.lamport_ts) return remote;
    }

    if (local.text_hash != remote.text_hash or local.page != remote.page) {
        diverged_note.* = true;
    }

    return switch (policy) {
        .keep_local => local,
        .keep_remote => remote,
        .merge_union => blk: {
            const ord = LamportClock.compare(
                local.lamport_ts,
                local.device_id,
                remote.lamport_ts,
                remote.device_id,
            );
            break :blk if (ord == .lt) remote else local;
        },
    };
}

/// Performs a zero-heap set union of `local` and `remote` annotations into `out`.
/// Unique annotations on BOTH sides are ALWAYS retained regardless of `policy`;
/// `policy` only resolves collisions sharing the same `Annotation.id`.
pub fn mergeAnnotations(
    local: []const Annotation,
    remote: []const Annotation,
    policy: ConflictPolicy,
    out: []Annotation,
) MergeSummary {
    var summary = MergeSummary{};

    // 1. Walk local items; collide against any matching remote id.
    for (local) |loc| {
        var matched_remote: ?Annotation = null;
        for (remote) |rem| {
            if (rem.id == loc.id) {
                matched_remote = rem;
                break;
            }
        }

        const chosen = if (matched_remote) |rem| blk: {
            var diverged = false;
            const winner = resolveAnnotationCollision(loc, rem, policy, &diverged);
            summary.resolved_collisions += 1;
            if (diverged) summary.diverged_note_conflicts += 1;
            break :blk winner;
        } else blk: {
            summary.kept_local_only += 1;
            break :blk loc;
        };

        if (summary.merged_len < out.len) {
            out[summary.merged_len] = chosen;
            summary.merged_len += 1;
        } else {
            summary.truncated = true;
        }
    }

    // 2. Append every remote-only annotation so highlights/notes are never dropped.
    for (remote) |rem| {
        var seen_in_local = false;
        for (local) |loc| {
            if (loc.id == rem.id) {
                seen_in_local = true;
                break;
            }
        }
        if (seen_in_local) continue;

        if (summary.merged_len < out.len) {
            out[summary.merged_len] = rem;
            summary.merged_len += 1;
            summary.added_from_remote += 1;
        } else {
            summary.truncated = true;
        }
    }

    return summary;
}

test "conflict LamportClock enforces monotonic causality and deterministic tie-break" {
    var a = LamportClock.init(10, 0);
    var b = LamportClock.init(20, 0);

    try std.testing.expectEqual(@as(u64, 1), a.tick());
    try std.testing.expectEqual(@as(u64, 2), a.tick());
    try std.testing.expectEqual(@as(u64, 3), b.observe(a.counter));
    try std.testing.expectEqual(std.math.Order.lt, LamportClock.compare(2, 10, 3, 20));
    try std.testing.expectEqual(std.math.Order.lt, LamportClock.compare(5, 10, 5, 20));
    try std.testing.expectEqual(std.math.Order.gt, LamportClock.compare(5, 20, 5, 10));
}

test "conflict flags ambiguous cross-device reading jumps for modal and resolves small advances" {
    const local = ReadingPosition{
        .doc_id_hash = 0xABCD,
        .page = 120,
        .progress_permille = 400,
        .lamport_ts = 10,
        .device_id = 1,
    };

    // Small forward advance (+2.0% < 5.0% threshold) from remote with higher Lamport -> auto-accept remote.
    const small_fwd = ReadingPosition{
        .doc_id_hash = 0xABCD,
        .page = 126,
        .progress_permille = 420,
        .lamport_ts = 12,
        .device_id = 2,
    };
    const r_small = resolveReadingPosition(local, small_fwd, .merge_union, default_jump_threshold_permille);
    try std.testing.expect(!r_small.needs_user_modal);
    try std.testing.expectEqual(PositionWinner.remote, r_small.winner);
    try std.testing.expectEqual(@as(u32, 126), r_small.resolved.page);

    // Large cross-device jump (+18.0% >= 5.0%) -> prompt user modal!
    const big_jump = ReadingPosition{
        .doc_id_hash = 0xABCD,
        .page = 175,
        .progress_permille = 580,
        .lamport_ts = 15,
        .device_id = 2,
    };
    const r_big = resolveReadingPosition(local, big_jump, .merge_union, default_jump_threshold_permille);
    try std.testing.expect(r_big.needs_user_modal);
    try std.testing.expectEqual(PositionWinner.prompt_user, r_big.winner);
    try std.testing.expectEqual(PositionReason.ambiguous_jump_modal, r_big.reason);

    // Backward remote jump (remote behind local despite newer Lamport) -> prompt user modal!
    const back_jump = ReadingPosition{
        .doc_id_hash = 0xABCD,
        .page = 115,
        .progress_permille = 385,
        .lamport_ts = 15,
        .device_id = 2,
    };
    const r_back = resolveReadingPosition(local, back_jump, .merge_union, default_jump_threshold_permille);
    try std.testing.expect(r_back.needs_user_modal);
    try std.testing.expectEqual(PositionWinner.prompt_user, r_back.winner);

    // Explicit user choice `keep_remote` overrides modal cleanly.
    const r_force = resolveReadingPosition(local, big_jump, .keep_remote, default_jump_threshold_permille);
    try std.testing.expect(!r_force.needs_user_modal);
    try std.testing.expectEqual(PositionWinner.remote, r_force.winner);
    try std.testing.expectEqual(@as(u32, 175), r_force.resolved.page);
}

test "conflict mergeAnnotations never silently drops unique highlights or notes" {
    const local = [_]Annotation{
        .{ .id = 1, .kind = .highlight, .page = 10, .lamport_ts = 5, .device_id = 1, .text_hash = 0x1111 },
        .{ .id = 2, .kind = .user_note, .page = 22, .lamport_ts = 8, .device_id = 1, .text_hash = 0x2222 },
    };
    const remote = [_]Annotation{
        .{ .id = 2, .kind = .user_note, .page = 22, .lamport_ts = 9, .device_id = 2, .text_hash = 0x2299 },
        .{ .id = 3, .kind = .highlight, .page = 45, .lamport_ts = 7, .device_id = 2, .text_hash = 0x3333 },
    };

    var merged: [8]Annotation = undefined;
    const sum = mergeAnnotations(&local, &remote, .merge_union, &merged);
    try std.testing.expect(!sum.truncated);
    try std.testing.expectEqual(@as(usize, 3), sum.merged_len);
    try std.testing.expectEqual(@as(usize, 1), sum.kept_local_only);
    try std.testing.expectEqual(@as(usize, 1), sum.added_from_remote);
    try std.testing.expectEqual(@as(usize, 1), sum.resolved_collisions);
    try std.testing.expectEqual(@as(usize, 1), sum.diverged_note_conflicts);

    // Collided id=2 picks higher Lamport (remote ts=9); unique id=1 & id=3 both kept.
    try std.testing.expectEqual(@as(u64, 1), merged[0].id);
    try std.testing.expectEqual(@as(u64, 0x2299), merged[1].text_hash);
    try std.testing.expectEqual(@as(u64, 3), merged[2].id);

    // Even under `keep_local`, remote-only highlight id=3 is NOT dropped.
    const sum_loc = mergeAnnotations(&local, &remote, .keep_local, &merged);
    try std.testing.expectEqual(@as(usize, 3), sum_loc.merged_len);
    try std.testing.expectEqual(@as(u64, 0x2222), merged[1].text_hash);
    try std.testing.expectEqual(@as(u64, 3), merged[2].id);
}

test "conflict LamportClock saturates cleanly at maxInt(u64) and handles truncated annotation merge" {
    var clk = LamportClock.init(7, std.math.maxInt(u64));
    try std.testing.expectEqual(std.math.maxInt(u64), clk.tick());
    try std.testing.expectEqual(std.math.maxInt(u64), clk.observe(std.math.maxInt(u64)));
    const loc = [_]Annotation{
        .{ .id = 1, .kind = .highlight, .page = 10, .lamport_ts = 5, .device_id = 1, .text_hash = 0xAA },
        .{ .id = 2, .kind = .user_note, .page = 20, .lamport_ts = 6, .device_id = 1, .text_hash = 0xBB },
    };
    const rem = [_]Annotation{
        .{ .id = 3, .kind = .bookmark, .page = 30, .lamport_ts = 7, .device_id = 2, .text_hash = 0xCC },
    };
    var small_out: [2]Annotation = undefined;
    const sum = mergeAnnotations(&loc, &rem, .merge_union, &small_out);
    try std.testing.expect(sum.truncated);
    try std.testing.expectEqual(@as(usize, 2), sum.merged_len);
}
