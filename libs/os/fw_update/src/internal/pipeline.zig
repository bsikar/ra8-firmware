//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Declarative update-pipeline state machine and stage engine shared by
//! OTA (`fw_ota`) and DFU (`ra8_dfu` / `dfu_bootloader`).
//!
//! The module is pure Zig and dependency-inverted: callers supply storage,
//! crypto, anti-rollback, and commit/confirm/rollback hooks, so both transports
//! share identical staging bounds, constant-time digest checks, default-deny
//! RoT/rollback gates, and trial-vs-confirmed activation transitions.

const std = @import("std");
const Err = @import("err").Err;

pub const sha256_bytes: usize = 32;
pub const sig_max_bytes: usize = 96;
pub const page_bytes: u32 = 32;
pub const chunk_bytes: u32 = 4096;
pub const default_max_bytes: u32 = 0x80000;
pub const max_meta_bytes: u32 = 512;
pub const default_trial_budget: u8 = 3;

/// `fw_update_transport_t`.
pub const Transport = enum(u8) {
    ota = 0,
    dfu = 1,
    mem = 2,

    pub fn fromRaw(raw: u8) ?Transport {
        return switch (raw) {
            0 => .ota,
            1 => .dfu,
            2 => .mem,
            else => null,
        };
    }
};

/// `fw_update_payload_t`.
pub const PayloadKind = enum(u8) {
    bundle = 0,
    manifest_raw = 1,
    rot1_slot = 2,

    pub fn fromRaw(raw: u8) ?PayloadKind {
        return switch (raw) {
            0 => .bundle,
            1 => .manifest_raw,
            2 => .rot1_slot,
            else => null,
        };
    }
};

/// `fw_update_apply_t`.
pub const ApplyMode = enum(u8) {
    ab_slots = 0,
    ab_banks = 1,
    staged = 2,

    pub fn fromRaw(raw: u8) ?ApplyMode {
        return switch (raw) {
            0 => .ab_slots,
            1 => .ab_banks,
            2 => .staged,
            else => null,
        };
    }
};

/// `fw_update_stage_t`.
pub const Stage = enum(u8) {
    idle = 0,
    preflight = 1,
    staging = 2,
    staged = 3,
    verifying = 4,
    verified = 5,
    committing = 6,
    trial_pending = 7,
    confirmed = 8,
    rolled_back = 9,
    failed = 10,

    pub fn fromRaw(raw: u8) ?Stage {
        return switch (raw) {
            0 => .idle,
            1 => .preflight,
            2 => .staging,
            3 => .staged,
            4 => .verifying,
            5 => .verified,
            6 => .committing,
            7 => .trial_pending,
            8 => .confirmed,
            9 => .rolled_back,
            10 => .failed,
            else => null,
        };
    }
};

/// `fw_update_pipeline_decl_t`.
pub const PipelineDecl = extern struct {
    transport: u8 = 0,
    payload: u8 = 0,
    apply_mode: u8 = 0,
    trial_budget: u8 = 0,
    enforce_rot: bool = false,
    enforce_rollback: bool = false,
    defer_floor_bump: bool = false,
    reserved0: u8 = 0,
};

comptime {
    std.debug.assert(@sizeOf(PipelineDecl) == 8);
    std.debug.assert(@offsetOf(PipelineDecl, "transport") == 0);
    std.debug.assert(@offsetOf(PipelineDecl, "payload") == 1);
    std.debug.assert(@offsetOf(PipelineDecl, "apply_mode") == 2);
    std.debug.assert(@offsetOf(PipelineDecl, "trial_budget") == 3);
    std.debug.assert(@offsetOf(PipelineDecl, "enforce_rot") == 4);
    std.debug.assert(@offsetOf(PipelineDecl, "enforce_rollback") == 5);
    std.debug.assert(@offsetOf(PipelineDecl, "defer_floor_bump") == 6);
    std.debug.assert(@offsetOf(PipelineDecl, "reserved0") == 7);
}

/// Canonical pipeline declaration for each transport family.
pub fn canonicalDecl(t: Transport) PipelineDecl {
    return switch (t) {
        .ota => .{
            .transport = @backingInt(Transport.ota),
            .payload = @backingInt(PayloadKind.bundle),
            .apply_mode = @backingInt(ApplyMode.ab_banks),
            .trial_budget = 0,
            .enforce_rot = true,
            .enforce_rollback = true,
            .defer_floor_bump = false,
            .reserved0 = 0,
        },
        .dfu => .{
            .transport = @backingInt(Transport.dfu),
            .payload = @backingInt(PayloadKind.bundle),
            .apply_mode = @backingInt(ApplyMode.ab_slots),
            .trial_budget = default_trial_budget,
            .enforce_rot = true,
            .enforce_rollback = true,
            .defer_floor_bump = true,
            .reserved0 = 0,
        },
        .mem => .{
            .transport = @backingInt(Transport.mem),
            .payload = @backingInt(PayloadKind.bundle),
            .apply_mode = @backingInt(ApplyMode.staged),
            .trial_budget = 0,
            .enforce_rot = true,
            .enforce_rollback = true,
            .defer_floor_bump = false,
            .reserved0 = 0,
        },
    };
}

/// Validate declarative pipeline invariants before any stage opens.
pub fn validateDecl(decl: *const PipelineDecl) u16 {
    if (Transport.fromRaw(decl.transport) == null) return Err.invalid_arg.raw();
    if (PayloadKind.fromRaw(decl.payload) == null) return Err.invalid_arg.raw();
    if (ApplyMode.fromRaw(decl.apply_mode) == null) return Err.invalid_arg.raw();
    if (decl.reserved0 != 0) return Err.invalid_arg.raw();
    // Deferring floor bump requires rollback tracking to stay enabled, and
    // non-zero trial budgets always defer floor advancement until confirm.
    if (decl.defer_floor_bump and !decl.enforce_rollback) return Err.invalid_arg.raw();
    if (decl.trial_budget > 0 and decl.enforce_rollback and !decl.defer_floor_bump) {
        return Err.invalid_arg.raw();
    }
    return Err.ok.raw();
}

/// Whether `s` represents a resting end state for the current update cycle.
pub fn stageIsTerminal(s: Stage) bool {
    return s == .confirmed or s == .rolled_back or s == .failed;
}

/// Constant-time comparison over two equal-length byte slices.
pub fn equalConstantTime(a: []const u8, b: []const u8) bool {
    if (a.len == 0 or a.len != b.len) return false;
    var diff: u8 = 0;
    for (a, b) |lhs, rhs| {
        diff |= lhs ^ rhs;
    }
    std.mem.doNotOptimizeAway(&diff);
    return diff == 0;
}

/// Validate a staging write span against total image length and alignment.
pub fn stageWriteValid(
    offset: u32,
    len: u32,
    bytes_written: u32,
    total_bytes: u32,
    align_bytes: u32,
) u16 {
    if (len == 0) return Err.invalid_size.raw();
    if (offset != bytes_written) return Err.invalid_arg.raw();
    const end: u64 = @as(u64, offset) + @as(u64, len);
    if (end > @as(u64, total_bytes)) return Err.invalid_size.raw();
    if (align_bytes > 1) {
        if ((offset % align_bytes) != 0) return Err.invalid_arg.raw();
        const is_final = end == @as(u64, total_bytes);
        if (!is_final and (len % align_bytes) != 0) return Err.invalid_size.raw();
    }
    return Err.ok.raw();
}

/// Validate total payload size before opening staging.
pub fn beginSizeValid(total_bytes: u32, max_bytes: u32, align_bytes: u32) u16 {
    if (total_bytes == 0) return Err.invalid_size.raw();
    if (max_bytes > 0 and total_bytes > max_bytes) return Err.invalid_size.raw();
    if (align_bytes > 1 and (total_bytes % align_bytes) != 0) return Err.invalid_size.raw();
    return Err.ok.raw();
}

/// Determine whether rollback floor commits during activation or waits for confirm.
pub fn shouldCommitFloorAtCommit(decl: *const PipelineDecl) bool {
    return decl.enforce_rollback and !decl.defer_floor_bump and decl.trial_budget == 0;
}

test "unknown external error codes map safely without panic" {
    try std.testing.expectEqual(Err.ok, Err.from(0));
    try std.testing.expectEqual(Err.crc_mismatch, Err.from(0x0405));
    try std.testing.expectEqual(Err.fail, Err.from(0xFFFF));
    try std.testing.expectEqual(Err.fail, Err.from(0xBEEF));
}

test "canonical declarations pick distinct transport/trial policies" {
    const ota = pl.canonicalDecl(.ota);
    const dfu = pl.canonicalDecl(.dfu);
    const mem = pl.canonicalDecl(.mem);

    try std.testing.expectEqual(@as(u16, Err.ok.raw()), pl.validateDecl(&ota));
    try std.testing.expectEqual(@as(u16, Err.ok.raw()), pl.validateDecl(&dfu));
    try std.testing.expectEqual(@as(u16, Err.ok.raw()), pl.validateDecl(&mem));

    try std.testing.expectEqual(@as(u8, 0), ota.trial_budget);
    try std.testing.expect(!ota.defer_floor_bump);
    try std.testing.expect(pl.shouldCommitFloorAtCommit(&ota));

    try std.testing.expectEqual(@as(u8, 3), dfu.trial_budget);
    try std.testing.expect(dfu.defer_floor_bump);
    try std.testing.expect(!pl.shouldCommitFloorAtCommit(&dfu));
}

test "validateDecl rejects inconsistent rollback or unknown enum tags" {
    var bad = pl.canonicalDecl(.dfu);
    bad.enforce_rollback = false;
    try std.testing.expectEqual(Err.invalid_arg.raw(), pl.validateDecl(&bad));

    bad = pl.canonicalDecl(.dfu);
    bad.defer_floor_bump = false; // trial_budget > 0 must defer floor bump
    try std.testing.expectEqual(Err.invalid_arg.raw(), pl.validateDecl(&bad));

    bad = pl.canonicalDecl(.ota);
    bad.transport = 99;
    try std.testing.expectEqual(Err.invalid_arg.raw(), pl.validateDecl(&bad));

    bad = pl.canonicalDecl(.ota);
    bad.reserved0 = 1;
    try std.testing.expectEqual(Err.invalid_arg.raw(), pl.validateDecl(&bad));
}

test "staging bounds enforce sequential offsets and 32B MRAM page alignment" {
    try std.testing.expectEqual(Err.invalid_size.raw(), pl.beginSizeValid(0, 4096, 32));
    try std.testing.expectEqual(Err.invalid_size.raw(), pl.beginSizeValid(4097, 4096, 32));
    try std.testing.expectEqual(Err.invalid_size.raw(), pl.beginSizeValid(33, 4096, 32));
    try std.testing.expectEqual(Err.ok.raw(), pl.beginSizeValid(128, 4096, 32));

    // Sequential 64-byte chunks succeed; skipped offset or unaligned mid chunk fail.
    try std.testing.expectEqual(Err.ok.raw(), pl.stageWriteValid(0, 64, 0, 128, 32));
    try std.testing.expectEqual(Err.invalid_arg.raw(), pl.stageWriteValid(64, 64, 0, 128, 32));
    try std.testing.expectEqual(Err.invalid_size.raw(), pl.stageWriteValid(0, 31, 0, 128, 32));
    try std.testing.expectEqual(Err.invalid_size.raw(), pl.stageWriteValid(64, 65, 64, 128, 32));
}

test "constant-time compare and terminal stage classification" {
    const a = [_]u8{ 1, 2, 3, 4 };
    var b = [_]u8{ 1, 2, 3, 4 };
    try std.testing.expect(pl.equalConstantTime(&a, &b));
    b[3] ^= 1;
    try std.testing.expect(!pl.equalConstantTime(&a, &b));
    try std.testing.expect(!pl.equalConstantTime(&a, a[0..3]));
    try std.testing.expect(!pl.equalConstantTime(&.{}, &.{}));

    try std.testing.expect(!pl.stageIsTerminal(.staging));
    try std.testing.expect(!pl.stageIsTerminal(.trial_pending));
    try std.testing.expect(pl.stageIsTerminal(.confirmed));
    try std.testing.expect(pl.stageIsTerminal(.rolled_back));
    try std.testing.expect(pl.stageIsTerminal(.failed));
}

test "stageWriteValid rejects zero-length, overflow, and final-chunk unaligned edge cases" {
    try std.testing.expectEqual(Err.invalid_size.raw(), pl.stageWriteValid(0, 0, 0, 128, 32));
    try std.testing.expectEqual(
        Err.invalid_size.raw(),
        pl.stageWriteValid(std.math.maxInt(u32) - 4, 16, std.math.maxInt(u32) - 4, std.math.maxInt(u32), 1),
    );
    try std.testing.expectEqual(Err.ok.raw(), pl.stageWriteValid(32, 13, 32, 45, 32));
    try std.testing.expectEqual(Err.invalid_size.raw(), pl.stageWriteValid(32, 12, 32, 45, 32));
    try std.testing.expectEqual(Err.invalid_arg.raw(), pl.stageWriteValid(16, 16, 16, 64, 32));
}

test "fromRaw enum helpers reject every out-of-range discriminant" {
    try std.testing.expectEqual(@as(?pl.Transport, null), pl.Transport.fromRaw(3));
    try std.testing.expectEqual(@as(?pl.Transport, null), pl.Transport.fromRaw(255));
    try std.testing.expectEqual(@as(?pl.PayloadKind, null), pl.PayloadKind.fromRaw(3));
    try std.testing.expectEqual(@as(?pl.ApplyMode, null), pl.ApplyMode.fromRaw(3));
    try std.testing.expectEqual(@as(?pl.Stage, null), pl.Stage.fromRaw(11));
    try std.testing.expectEqual(@as(?pl.Stage, null), pl.Stage.fromRaw(255));
}

const pl = @This();
