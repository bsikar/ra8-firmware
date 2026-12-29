//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig desired-state boot-time companion firmware reconciler.
//! Zero heap allocation; persists CRC-32-protected retry/backoff state (`RA8R`)
//! via caller hooks so power loss at any point converges idempotently across boots.

const std = @import("std");
const Err = @import("err").Err;
const bundle = @import("bundle");

pub const nv_magic: u32 = 0x5241_3852; // "RA8R"
pub const nv_version: u16 = 1;
pub const max_retries_limit: u8 = 16;
pub const max_backoff_shift: u8 = 10;
pub const nv_crc_prefix_bytes: usize = 84;

/// `fw_reconcile_state_t`.
pub const OverallState = enum(u8) {
    idle = 0,
    converged = 1,
    pending_retry = 2,
    safe_halted = 3,

    pub fn fromRaw(raw: u8) ?OverallState {
        return switch (raw) {
            0 => .idle,
            1 => .converged,
            2 => .pending_retry,
            3 => .safe_halted,
            else => null,
        };
    }
};

/// `fw_reconcile_target_status_t`.
pub const TargetStatus = enum(u8) {
    idle = 0,
    converged = 1,
    retrying = 2,
    safe_halted = 3,

    pub fn fromRaw(raw: u8) ?TargetStatus {
        return switch (raw) {
            0 => .idle,
            1 => .converged,
            2 => .retrying,
            3 => .safe_halted,
            else => null,
        };
    }
};

/// `fw_reconcile_policy_t` (12 bytes).
pub const Policy = extern struct {
    base_backoff_ms: u32,
    max_backoff_ms: u32,
    max_retries: u8,
    backoff_shift: u8,
    reprobe_after_apply: bool,
    reserved0: u8,
};

/// `fw_reconcile_target_nv_t` (16 bytes).
pub const TargetNv = extern struct {
    target: u32 = 0,
    desired_version: u32 = 0,
    last_reported_version: u32 = 0,
    retries_used: u8 = 0,
    status: u8 = 0,
    reserved0: u16 = 0,
};

/// `fw_reconcile_nv_state_t` (88 bytes).
pub const NvState = extern struct {
    magic: u32 = 0,
    format_version: u16 = 0,
    flags: u16 = 0,
    bundle_version: u32 = 0,
    seq: u32 = 0,
    overall_state: u8 = 0,
    target_count: u8 = 0,
    reserved: [2]u8 = @splat(0),
    targets: [bundle.max_images]TargetNv = @splat(.{}),
    crc32: u32 = 0,
};

/// `fw_reconcile_report_t` (28 bytes).
pub const Report = extern struct {
    bundle_version: u32 = 0,
    last_backoff_ms: u32 = 0,
    applies_attempted: u32 = 0,
    applies_succeeded: u32 = 0,
    overall_state: u8 = 0,
    companions_total: u8 = 0,
    companions_converged: u8 = 0,
    companions_pending: u8 = 0,
    halted_target_count: u8 = 0,
    nv_reset_applied: bool = false,
    reserved0: [2]u8 = @splat(0),
    last_err: u16 = 0,
    reserved1: u16 = 0,
};

/// `fw_reconcile_ops_t` (7 pointer slots).
pub const Ops = extern struct {
    nv_load: ?*const fn (?*anyopaque, *NvState) u16,
    nv_save: ?*const fn (?*anyopaque, *const NvState) u16,
    query_companion: ?*const fn (?*anyopaque, u32, *u32, ?*u32) u16,
    apply_companion: ?*const fn (?*anyopaque, *const bundle.ImageDesc) u16,
    backoff_delay: ?*const fn (?*anyopaque, u32, u8, u32) u16,
    on_safe_state: ?*const fn (?*anyopaque, u32, *const NvState) void,
    ctx: ?*anyopaque,
};

comptime {
    std.debug.assert(@sizeOf(Policy) == 12);
    std.debug.assert(@alignOf(Policy) == 4);
    std.debug.assert(@sizeOf(TargetNv) == 16);
    std.debug.assert(@sizeOf(NvState) == 88);
    std.debug.assert(@alignOf(NvState) == 4);
    std.debug.assert(@offsetOf(NvState, "targets") == 20);
    std.debug.assert(@offsetOf(NvState, "crc32") == 84);
    std.debug.assert(@sizeOf(Report) == 28);
    std.debug.assert(@alignOf(Report) == 4);
    std.debug.assert(@sizeOf(Ops) == @sizeOf(?*anyopaque) * 7);
}

/// Compute standard IEEE 802.3 CRC-32 over `[0..len)`.
pub fn ieeeCrc32(bytes: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (bytes) |b| {
        crc ^= b;
        var bit: u4 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = if ((crc & 1) != 0) 0xEDB8_8320 else 0;
            crc = (crc >> 1) ^ mask;
        }
    }
    return ~crc;
}

fn stampCrc(state: *NvState) void {
    state.crc32 = ieeeCrc32(std.mem.asBytes(state)[0..nv_crc_prefix_bytes]);
}

/// Validate a persisted NV state block's checksum, header fields, and target records.
pub fn validateNv(state: *const NvState) u16 {
    const expected_crc = ieeeCrc32(std.mem.asBytes(state)[0..nv_crc_prefix_bytes]);
    if (state.crc32 != expected_crc) return Err.crc_mismatch.raw();

    if (state.magic != nv_magic) return Err.validation_failed.raw();
    if (state.format_version != nv_version) return Err.validation_failed.raw();
    if (state.flags != 0) return Err.validation_failed.raw();
    if (state.reserved[0] != 0 or state.reserved[1] != 0) return Err.validation_failed.raw();
    if (OverallState.fromRaw(state.overall_state) == null) return Err.validation_failed.raw();
    if (state.target_count > bundle.max_images) return Err.validation_failed.raw();

    var seen: u32 = 0;
    const count: usize = state.target_count;
    for (0..count) |i| {
        const t = state.targets[i];
        const tgt = bundle.Target.fromRaw(t.target) orelse return Err.validation_failed.raw();
        if (tgt == .fw_app) return Err.validation_failed.raw();
        if (TargetStatus.fromRaw(t.status) == null) return Err.validation_failed.raw();
        if (t.reserved0 != 0 or t.target >= 32) return Err.validation_failed.raw();
        const bit = @as(u32, 1) << @as(u5, @intCast(t.target));
        if ((seen & bit) != 0) return Err.validation_failed.raw();
        seen |= bit;
    }
    for (count..bundle.max_images) |i| {
        const t = state.targets[i];
        if (t.target != 0 or t.desired_version != 0 or t.last_reported_version != 0 or
            t.retries_used != 0 or t.status != 0 or t.reserved0 != 0)
        {
            return Err.validation_failed.raw();
        }
    }
    return Err.ok.raw();
}

/// Validate `"RA8U"` descriptors and extract ordered companion descriptors (`!= fw_app`).
fn collectCompanions(
    descs: []const bundle.ImageDesc,
    out_companions: *[bundle.max_images]bundle.ImageDesc,
) error{ InvalidArg, InvalidSize }!u8 {
    if (descs.len == 0 or descs.len > bundle.max_images) return error.InvalidArg;
    var seen_targets: u32 = 0;
    var comp_count: u8 = 0;

    for (descs) |d| {
        const tgt = bundle.Target.fromRaw(d.target) orelse return error.InvalidArg;
        if (bundle.PayloadFmt.fromRaw(d.format) == null) return error.InvalidArg;
        if (d.reserved0 != 0 or d.reserved1 != 0) return error.InvalidArg;
        if (d.size == 0) return error.InvalidSize;
        if (d.target >= 32) return error.InvalidArg;

        const bit = @as(u32, 1) << @as(u5, @intCast(d.target));
        if ((seen_targets & bit) != 0) return error.InvalidArg;
        seen_targets |= bit;

        if (tgt != .fw_app) {
            out_companions[comp_count] = d;
            comp_count += 1;
        }
    }
    return comp_count;
}

/// Initialize a CRC-32-stamped NV state block from `"RA8U"` bundle descriptors.
pub fn nvInit(
    bundle_version: u32,
    descs: []const bundle.ImageDesc,
    out_state: *NvState,
) u16 {
    var companions: [bundle.max_images]bundle.ImageDesc = undefined;
    const comp_count = collectCompanions(descs, &companions) catch |e| return bundle.mapParseErr(e);

    var state: NvState = .{};
    state.magic = nv_magic;
    state.format_version = nv_version;
    state.bundle_version = bundle_version;
    state.overall_state = @backingInt(if (comp_count == 0) OverallState.converged else OverallState.idle);
    state.target_count = comp_count;
    for (0..comp_count) |i| {
        state.targets[i] = .{
            .target = companions[i].target,
            .desired_version = companions[i].image_version,
            .last_reported_version = 0,
            .retries_used = 0,
            .status = @backingInt(TargetStatus.idle),
            .reserved0 = 0,
        };
    }
    stampCrc(&state);
    out_state.* = state;
    return Err.ok.raw();
}

/// Validate policy and compute exponential backoff clamped to `policy.max_backoff_ms`.
pub fn computeBackoffMs(policy: *const Policy, retries_used: u8) error{InvalidArg}!u32 {
    if (policy.max_retries == 0 or policy.max_retries > max_retries_limit) return error.InvalidArg;
    if (policy.backoff_shift > max_backoff_shift) return error.InvalidArg;
    if (policy.reserved0 != 0) return error.InvalidArg;
    if (policy.base_backoff_ms > policy.max_backoff_ms) return error.InvalidArg;

    if (retries_used == 0 or policy.base_backoff_ms == 0) return 0;
    const shift: u6 = @intCast(@min(retries_used - 1, policy.backoff_shift));
    const shifted: u64 = @as(u64, policy.base_backoff_ms) << shift;
    return @intCast(@min(shifted, @as(u64, policy.max_backoff_ms)));
}

fn validateBundleHeader(hdr: *const bundle.Header) error{InvalidArg}!void {
    if (hdr.magic != bundle.magic) return error.InvalidArg;
    if (hdr.format_version != bundle.format_version) return error.InvalidArg;
    if (hdr.header_bytes != bundle.header_bytes) return error.InvalidArg;
    if (hdr.image_count == 0 or hdr.image_count > bundle.max_images) return error.InvalidArg;
    if (hdr.flags != 0 or hdr.reserved != 0) return error.InvalidArg;
}

fn nvMatchesCompanions(nv: *const NvState, bundle_version: u32, companions: []const bundle.ImageDesc) bool {
    if (nv.bundle_version != bundle_version) return false;
    if (nv.target_count != companions.len) return false;
    for (0..companions.len) |i| {
        if (nv.targets[i].target != companions[i].target) return false;
        if (nv.targets[i].desired_version != companions[i].image_version) return false;
    }
    return true;
}

fn buildReport(nv: *const NvState, applies_attempted: u32, applies_succeeded: u32, last_backoff_ms: u32, nv_reset: bool, last_err: u16) Report {
    var conv: u8 = 0;
    var pend: u8 = 0;
    var halted: u8 = 0;
    for (0..nv.target_count) |i| {
        const st = TargetStatus.fromRaw(nv.targets[i].status) orelse .idle;
        switch (st) {
            .converged => conv += 1,
            .safe_halted => halted += 1,
            .idle, .retrying => pend += 1,
        }
    }
    return .{
        .bundle_version = nv.bundle_version,
        .last_backoff_ms = last_backoff_ms,
        .applies_attempted = applies_attempted,
        .applies_succeeded = applies_succeeded,
        .overall_state = nv.overall_state,
        .companions_total = nv.target_count,
        .companions_converged = conv,
        .companions_pending = pend,
        .halted_target_count = halted,
        .nv_reset_applied = nv_reset,
        .reserved0 = .{ 0, 0 },
        .last_err = last_err,
        .reserved1 = 0,
    };
}

fn finalizeStateSummary(nv: *NvState) void {
    var all_conv = true;
    var any_halted = false;
    for (0..nv.target_count) |i| {
        const st = TargetStatus.fromRaw(nv.targets[i].status) orelse .idle;
        if (st != .converged) all_conv = false;
        if (st == .safe_halted) any_halted = true;
    }
    if (any_halted) {
        nv.overall_state = @backingInt(OverallState.safe_halted);
    } else if (all_conv) {
        nv.overall_state = @backingInt(OverallState.converged);
    } else {
        nv.overall_state = @backingInt(OverallState.pending_retry);
    }
}

fn persistState(ops: *const Ops, nv: *NvState) u16 {
    const save_fn = ops.nv_save orelse return Err.null_ptr.raw();
    nv.seq +%= 1;
    stampCrc(nv);
    return save_fn(ops.ctx, nv);
}

fn enterSafeState(
    ops: *const Ops,
    nv: *NvState,
    idx: usize,
    failed_target: u32,
) u16 {
    nv.targets[idx].status = @backingInt(TargetStatus.safe_halted);
    nv.overall_state = @backingInt(OverallState.safe_halted);
    const save_rc = persistState(ops, nv);
    if (save_rc != Err.ok.raw()) return save_rc;
    if (ops.on_safe_state) |cb| {
        cb(ops.ctx, failed_target, nv);
    }
    return Err.ok.raw();
}

/// Execute one desired-state boot-time companion reconciliation pass.
pub fn boot(
    bundle_hdr: *const bundle.Header,
    descs_buf: []const bundle.ImageDesc,
    policy: *const Policy,
    ops: *const Ops,
    out_report: *Report,
) u16 {
    const nv_load = ops.nv_load orelse return Err.null_ptr.raw();
    if (ops.nv_save == null) return Err.null_ptr.raw();
    const query_fn = ops.query_companion orelse return Err.null_ptr.raw();
    const apply_fn = ops.apply_companion orelse return Err.null_ptr.raw();

    validateBundleHeader(bundle_hdr) catch |e| return bundle.mapParseErr(e);
    _ = computeBackoffMs(policy, 0) catch return Err.invalid_arg.raw();
    if (descs_buf.len < bundle_hdr.image_count) return Err.invalid_arg.raw();
    const descs = descs_buf[0..bundle_hdr.image_count];
    var companions: [bundle.max_images]bundle.ImageDesc = undefined;
    const comp_count = collectCompanions(descs, &companions) catch |e| return bundle.mapParseErr(e);

    var nv: NvState = undefined;
    var nv_reset = false;
    var dirty = false;

    const load_rc = nv_load(ops.ctx, &nv);
    if (load_rc == Err.ok.raw()) {
        const val_rc = validateNv(&nv);
        if (val_rc != Err.ok.raw() or !nvMatchesCompanions(&nv, bundle_hdr.bundle_version, companions[0..comp_count])) {
            nv_reset = true;
        }
    } else if (load_rc == Err.not_found.raw() or load_rc == Err.crc_mismatch.raw() or load_rc == Err.validation_failed.raw()) {
        nv_reset = true;
    } else {
        return load_rc;
    }

    if (nv_reset) {
        const init_rc = nvInit(bundle_hdr.bundle_version, descs, &nv);
        if (init_rc != Err.ok.raw()) return init_rc;
        dirty = true;
    }

    if (nv.overall_state == @backingInt(OverallState.safe_halted)) {
        out_report.* = buildReport(&nv, 0, 0, 0, nv_reset, Err.ok.raw());
        return Err.ok.raw();
    }

    var applies_attempted: u32 = 0;
    var applies_succeeded: u32 = 0;
    var last_backoff_ms: u32 = 0;
    var last_err: u16 = Err.ok.raw();

    for (0..comp_count) |i| {
        const desc = companions[i];
        var rep_ver: u32 = 0;
        var rep_proto: u32 = 0;
        const q_rc = query_fn(ops.ctx, desc.target, &rep_ver, &rep_proto);
        if (q_rc == Err.ok.raw()) {
            if (nv.targets[i].last_reported_version != rep_ver) {
                nv.targets[i].last_reported_version = rep_ver;
                dirty = true;
            }
            if (rep_ver == desc.image_version and bundle.compatProtoAllowed(&desc, rep_proto)) {
                if (nv.targets[i].status != @backingInt(TargetStatus.converged) or nv.targets[i].retries_used != 0) {
                    nv.targets[i].status = @backingInt(TargetStatus.converged);
                    nv.targets[i].retries_used = 0;
                    dirty = true;
                }
                continue;
            }
        } else {
            last_err = q_rc;
        }

        if (nv.targets[i].retries_used >= policy.max_retries) {
            const halt_rc = enterSafeState(ops, &nv, i, desc.target);
            if (halt_rc != Err.ok.raw()) return halt_rc;
            out_report.* = buildReport(&nv, applies_attempted, applies_succeeded, last_backoff_ms, nv_reset, last_err);
            return Err.ok.raw();
        }

        const delay_ms = computeBackoffMs(policy, nv.targets[i].retries_used) catch return Err.invalid_arg.raw();
        last_backoff_ms = delay_ms;
        if (delay_ms > 0) {
            if (ops.backoff_delay) |delay_fn| {
                const d_rc = delay_fn(ops.ctx, desc.target, nv.targets[i].retries_used + 1, delay_ms);
                if (d_rc != Err.ok.raw()) return d_rc;
            }
        }

        // Persist retry increment prior to apply so mid-apply brownouts consume bounded budget.
        nv.targets[i].retries_used += 1;
        nv.targets[i].status = @backingInt(TargetStatus.retrying);
        nv.overall_state = @backingInt(OverallState.pending_retry);
        const pre_save_rc = persistState(ops, &nv);
        if (pre_save_rc != Err.ok.raw()) return pre_save_rc;
        dirty = false;

        applies_attempted += 1;
        const app_rc = apply_fn(ops.ctx, &desc);
        if (app_rc != Err.ok.raw()) {
            last_err = app_rc;
            if (nv.targets[i].retries_used >= policy.max_retries) {
                const halt_rc = enterSafeState(ops, &nv, i, desc.target);
                if (halt_rc != Err.ok.raw()) return halt_rc;
            }
            out_report.* = buildReport(&nv, applies_attempted, applies_succeeded, last_backoff_ms, nv_reset, last_err);
            return Err.ok.raw();
        }
        applies_succeeded += 1;

        if (policy.reprobe_after_apply) {
            var post_ver: u32 = 0;
            var post_proto: u32 = 0;
            const pq_rc = query_fn(ops.ctx, desc.target, &post_ver, &post_proto);
            if (pq_rc == Err.ok.raw()) {
                nv.targets[i].last_reported_version = post_ver;
                if (post_ver == desc.image_version and bundle.compatProtoAllowed(&desc, post_proto)) {
                    nv.targets[i].status = @backingInt(TargetStatus.converged);
                    nv.targets[i].retries_used = 0;
                    dirty = true;
                    continue;
                }
            } else {
                last_err = pq_rc;
            }
            if (nv.targets[i].retries_used >= policy.max_retries) {
                const halt_rc = enterSafeState(ops, &nv, i, desc.target);
                if (halt_rc != Err.ok.raw()) return halt_rc;
                out_report.* = buildReport(&nv, applies_attempted, applies_succeeded, last_backoff_ms, nv_reset, last_err);
                return Err.ok.raw();
            }
            dirty = true;
        }
    }

    const prev_overall = nv.overall_state;
    finalizeStateSummary(&nv);
    if (nv.overall_state != prev_overall) dirty = true;

    if (dirty) {
        const final_save_rc = persistState(ops, &nv);
        if (final_save_rc != Err.ok.raw()) return final_save_rc;
    }

    out_report.* = buildReport(&nv, applies_attempted, applies_succeeded, last_backoff_ms, nv_reset, last_err);
    return Err.ok.raw();
}

test "nvInit and validateNv build CRC-32-protected RA8R state and reject corruption" {
    const b = makeBundle(7, 20, 30, 4);
    var nv: rec.NvState = undefined;
    try std.testing.expectEqual(Err.ok.raw(), rec.nvInit(b.hdr.bundle_version, &b.descs, &nv));
    try std.testing.expectEqual(rec.nv_magic, nv.magic);
    try std.testing.expectEqual(@as(u8, 2), nv.target_count);
    try std.testing.expectEqual(@backingInt(bundle.Target.esp32_c6), nv.targets[0].target);
    try std.testing.expectEqual(@as(u32, 20), nv.targets[0].desired_version);
    try std.testing.expectEqual(@backingInt(bundle.Target.display), nv.targets[1].target);
    try std.testing.expectEqual(@as(u32, 30), nv.targets[1].desired_version);
    try std.testing.expectEqual(Err.ok.raw(), rec.validateNv(&nv));

    var bit_flip = nv;
    bit_flip.targets[0].retries_used = 1;
    try std.testing.expectEqual(Err.crc_mismatch.raw(), rec.validateNv(&bit_flip));

    var forged = nv;
    forged.magic = 0xDEAD_BEEF;
    forged.crc32 = rec.ieeeCrc32(std.mem.asBytes(&forged)[0..rec.nv_crc_prefix_bytes]);
    try std.testing.expectEqual(Err.validation_failed.raw(), rec.validateNv(&forged));
}

test "computeBackoffMs enforces bounded exponential clamping and policy guards" {
    const p = rec.Policy{
        .base_backoff_ms = 100,
        .max_backoff_ms = 350,
        .max_retries = 5,
        .backoff_shift = 2,
        .reprobe_after_apply = true,
        .reserved0 = 0,
    };
    try std.testing.expectEqual(@as(u32, 0), try rec.computeBackoffMs(&p, 0));
    try std.testing.expectEqual(@as(u32, 100), try rec.computeBackoffMs(&p, 1));
    try std.testing.expectEqual(@as(u32, 200), try rec.computeBackoffMs(&p, 2));
    try std.testing.expectEqual(@as(u32, 350), try rec.computeBackoffMs(&p, 3));
    try std.testing.expectEqual(@as(u32, 350), try rec.computeBackoffMs(&p, 4));

    var bad = p;
    bad.max_retries = 0;
    try std.testing.expectError(error.InvalidArg, rec.computeBackoffMs(&bad, 1));
    bad = p;
    bad.base_backoff_ms = 500;
    try std.testing.expectError(error.InvalidArg, rec.computeBackoffMs(&bad, 1));
    bad = p;
    bad.backoff_shift = 11;
    try std.testing.expectError(error.InvalidArg, rec.computeBackoffMs(&bad, 1));
}

test "power cuts at every step of multi-image apply still converge idempotently" {
    const b = makeBundle(10, 20, 30, 4);
    const p = rec.Policy{
        .base_backoff_ms = 50,
        .max_backoff_ms = 400,
        .max_retries = 6,
        .backoff_shift = 3,
        .reprobe_after_apply = true,
        .reserved0 = 0,
    };

    var env = SimEnv{};
    const ops = env.ops();
    var rpt: rec.Report = undefined;

    // 1. Cut during nv_load fails safely without mutating report.
    rpt.bundle_version = 0xCAFE;
    env.fault = .nv_load_hw_fail;
    try std.testing.expectEqual(Err.hw_error.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@as(u32, 0xCAFE), rpt.bundle_version);

    // 2. Cut during C6 query consumes bounded retry, leaves C6 un-flashed.
    env.fault = .query_fail_c6;
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    // Reprobe recovered on apply in same boot -> both C6 and Display converged cleanly.
    try std.testing.expectEqual(@backingInt(rec.OverallState.converged), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 1), env.c6_applies);
    try std.testing.expectEqual(@as(u32, 1), env.disp_applies);

    // 3. Dedicated step-by-step power-cut gauntlet with async reboot semantics (`reprobe_after_apply = false`).
    // Every injected power cut must fire cleanly (`fault == .none` after boot) and converge.
    const async_p = rec.Policy{
        .base_backoff_ms = 25,
        .max_backoff_ms = 200,
        .max_retries = 8,
        .backoff_shift = 3,
        .reprobe_after_apply = false,
        .reserved0 = 0,
    };
    const gauntlet = [_]FaultStage{
        .pre_apply_nv_save_cut,
        .apply_cut_before_flash_c6,
        .backoff_delay_cut,
        .apply_flashed_then_cut_c6,
        .apply_cut_before_flash_disp,
        .nv_load_corrupt,
        .final_nv_save_cut,
    };
    var g_env = SimEnv{};
    const g_ops = g_env.ops();

    for (gauntlet) |cut| {
        g_env.fault = cut;
        const rc = rec.boot(&b.hdr, &b.descs, &async_p, &g_ops, &rpt);
        try std.testing.expectEqual(FaultStage.none, g_env.fault);
        if (cut == .pre_apply_nv_save_cut or cut == .backoff_delay_cut or cut == .final_nv_save_cut) {
            try std.testing.expectEqual(Err.hw_error.raw(), rc);
        } else {
            try std.testing.expectEqual(Err.ok.raw(), rc);
        }
    }

    // One clean recovery boot finalizes `.converged` without re-applying C6 (already v20).
    const c6_before_final = g_env.c6_applies;
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &async_p, &g_ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec.OverallState.converged), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 20), g_env.c6_ver);
    try std.testing.expectEqual(@as(u32, 30), g_env.disp_ver);
    try std.testing.expectEqual(c6_before_final, g_env.c6_applies);

    // Steady-state reboot after convergence makes zero applies and zero NV flash writes.
    const saves_before = g_env.nv_save_calls;
    const c6_before = g_env.c6_applies;
    const disp_before = g_env.disp_applies;
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &async_p, &g_ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec.OverallState.converged), rpt.overall_state);
    try std.testing.expectEqual(saves_before, g_env.nv_save_calls);
    try std.testing.expectEqual(c6_before, g_env.c6_applies);
    try std.testing.expectEqual(disp_before, g_env.disp_applies);
}

test "apply succeeded on C6 before power cut skips C6 re-apply on next boot" {
    const b = makeBundle(12, 25, 35, 4);
    const p = rec.Policy{
        .base_backoff_ms = 10,
        .max_backoff_ms = 100,
        .max_retries = 3,
        .backoff_shift = 2,
        .reprobe_after_apply = true,
        .reserved0 = 0,
    };

    var env = SimEnv{ .fault = .apply_flashed_then_cut_c6 };
    const ops = env.ops();
    var rpt: rec.Report = undefined;

    // C6 finishes flashing v25, then power drops before Display applies.
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@as(u32, 1), env.c6_applies);
    try std.testing.expectEqual(@as(u32, 0), env.disp_applies);
    try std.testing.expectEqual(@backingInt(rec.OverallState.pending_retry), rpt.overall_state);

    // Next boot observes C6 == 25 idempotently (no C6 apply!), then applies Display.
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@as(u32, 1), env.c6_applies);
    try std.testing.expectEqual(@as(u32, 1), env.disp_applies);
    try std.testing.expectEqual(@backingInt(rec.OverallState.converged), rpt.overall_state);
}

test "exhausted retries latch safe_halted with exponential backoff and zero further applies" {
    const b = makeBundle(15, 99, 30, 4);
    const p = rec.Policy{
        .base_backoff_ms = 50,
        .max_backoff_ms = 150,
        .max_retries = 3,
        .backoff_shift = 2,
        .reprobe_after_apply = false,
        .reserved0 = 0,
    };

    var env = SimEnv{ .c6_never_converge = true };
    const ops = env.ops();
    var rpt: rec.Report = undefined;

    // Boot 1..3: 3 applies (retries_used reaches 3; backoffs on retries 2 & 3 = 50, 100).
    for (0..3) |_| {
        try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
        try std.testing.expectEqual(@backingInt(rec.OverallState.pending_retry), rpt.overall_state);
    }
    // Boot 4 checks C6, still stale v10, retries_used == 3 -> enters safe_halted without a 4th apply!
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec.OverallState.safe_halted), rpt.overall_state);
    try std.testing.expectEqual(@as(u8, 1), rpt.halted_target_count);
    try std.testing.expectEqual(@as(u32, 3), env.c6_applies);
    try std.testing.expectEqual(@as(u32, 1), env.safe_calls);
    try std.testing.expectEqual(@backingInt(bundle.Target.esp32_c6), env.last_safe_target);
    try std.testing.expectEqualSlices(u32, &[_]u32{ 50, 100 }, env.backoff_log[0..env.backoff_calls]);

    // Subsequent boot stays halted with zero applies and zero NV writes.
    const saves_at_halt = env.nv_save_calls;
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec.OverallState.safe_halted), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 3), env.c6_applies);
    try std.testing.expectEqual(saves_at_halt, env.nv_save_calls);
}

test "new committed bundle_version resets latched safe_halted budget and converges" {
    const b_bad = makeBundle(20, 99, 30, 4);
    const p = rec.Policy{
        .base_backoff_ms = 20,
        .max_backoff_ms = 80,
        .max_retries = 2,
        .backoff_shift = 2,
        .reprobe_after_apply = true,
        .reserved0 = 0,
    };

    var env = SimEnv{ .apply_always_fail_c6 = true };
    const ops = env.ops();
    var rpt: rec.Report = undefined;

    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b_bad.hdr, &b_bad.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b_bad.hdr, &b_bad.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec.OverallState.safe_halted), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 2), env.c6_applies);

    // Ship recovery bundle_version 21 with working apply -> resets budget cleanly.
    env.apply_always_fail_c6 = false;
    const b_ok = makeBundle(21, 42, 43, 5);
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b_ok.hdr, &b_ok.descs, &p, &ops, &rpt));
    try std.testing.expect(rpt.nv_reset_applied);
    try std.testing.expectEqual(@backingInt(rec.OverallState.converged), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 42), env.c6_ver);
    try std.testing.expectEqual(@as(u32, 43), env.disp_ver);
}

test "compat_proto_ver mismatch forces re-apply and RA8-only bundle converges cleanly" {
    const b = makeBundle(30, 10, 15, 9);
    const p = rec.Policy{
        .base_backoff_ms = 0,
        .max_backoff_ms = 0,
        .max_retries = 2,
        .backoff_shift = 0,
        .reprobe_after_apply = true,
        .reserved0 = 0,
    };
    var env = SimEnv{ .c6_ver = 10, .c6_proto = 4 };
    const ops = env.ops();
    var rpt: rec.Report = undefined;

    // Same image_version (10) but mismatched proto (4 != 9) must reconcile C6.
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@as(u32, 1), env.c6_applies);
    try std.testing.expectEqual(@as(u32, 9), env.c6_proto);
    try std.testing.expectEqual(@backingInt(rec.OverallState.converged), rpt.overall_state);

    // Single-image RA8-only bundle converges with zero companion queries/applies.
    var ra8_env = SimEnv{};
    const ra8_ops = ra8_env.ops();
    var ra8_hdr = b.hdr;
    ra8_hdr.image_count = 1;
    ra8_hdr.bundle_version = 31;
    try std.testing.expectEqual(Err.ok.raw(), rec.boot(&ra8_hdr, &b.descs, &p, &ra8_ops, &rpt));
    try std.testing.expectEqual(@as(u8, 0), rpt.companions_total);
    try std.testing.expectEqual(@backingInt(rec.OverallState.converged), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 0), ra8_env.c6_applies);
}

test "reconcile guards null hooks, bad headers, and duplicate targets without mutating report" {
    const b = makeBundle(1, 2, 3, 1);
    const p = rec.Policy{
        .base_backoff_ms = 10,
        .max_backoff_ms = 100,
        .max_retries = 3,
        .backoff_shift = 2,
        .reprobe_after_apply = true,
        .reserved0 = 0,
    };
    var env = SimEnv{};
    var ops = env.ops();
    var rpt: rec.Report = .{};
    rpt.bundle_version = 0xBEEF_CAFE;

    ops.nv_save = null;
    try std.testing.expectEqual(Err.null_ptr.raw(), rec.boot(&b.hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@as(u32, 0xBEEF_CAFE), rpt.bundle_version);

    ops = env.ops();
    var bad_hdr = b.hdr;
    bad_hdr.magic = 0;
    try std.testing.expectEqual(Err.invalid_arg.raw(), rec.boot(&bad_hdr, &b.descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@as(u32, 0xBEEF_CAFE), rpt.bundle_version);

    var dup_descs = b.descs;
    dup_descs[2].target = dup_descs[1].target;
    try std.testing.expectEqual(Err.invalid_arg.raw(), rec.boot(&b.hdr, &dup_descs, &p, &ops, &rpt));
    try std.testing.expectEqual(@as(u32, 0xBEEF_CAFE), rpt.bundle_version);
}

const rec = @This();

const FaultStage = enum {
    none,
    nv_load_hw_fail,
    nv_load_corrupt,
    query_fail_c6,
    pre_apply_nv_save_cut,
    apply_cut_before_flash_c6,
    apply_flashed_then_cut_c6,
    backoff_delay_cut,
    apply_cut_before_flash_disp,
    final_nv_save_cut,
};

const SimEnv = struct {
    has_nv: bool = false,
    nv: rec.NvState = .{},
    nv_save_calls: u32 = 0,
    c6_ver: u32 = 10,
    c6_proto: u32 = 4,
    disp_ver: u32 = 15,
    disp_proto: u32 = 1,
    c6_applies: u32 = 0,
    disp_applies: u32 = 0,
    backoff_calls: u32 = 0,
    backoff_log: [16]u32 = @splat(0),
    safe_calls: u32 = 0,
    last_safe_target: u32 = 0,
    c6_never_converge: bool = false,
    apply_always_fail_c6: bool = false,
    fault: FaultStage = .none,
    commit_ver_on_apply: bool = true,
    save_calls_this_boot: u32 = 0,

    fn asCtx(self: *SimEnv) *anyopaque {
        return @ptrCast(self);
    }

    fn fromCtx(ctx_opt: ?*anyopaque) *SimEnv {
        return @ptrCast(@alignCast(ctx_opt.?));
    }

    fn hookNvLoad(ctx_opt: ?*anyopaque, out_state: *rec.NvState) u16 {
        const self = fromCtx(ctx_opt);
        if (self.fault == .nv_load_hw_fail) {
            self.fault = .none;
            return Err.hw_error.raw();
        }
        if (self.fault == .nv_load_corrupt) {
            self.fault = .none;
            var corrupt = self.nv;
            corrupt.seq ^= 0x1;
            out_state.* = corrupt;
            return Err.ok.raw();
        }
        if (!self.has_nv) return Err.not_found.raw();
        out_state.* = self.nv;
        return Err.ok.raw();
    }

    fn hookNvSave(ctx_opt: ?*anyopaque, state: *const rec.NvState) u16 {
        const self = fromCtx(ctx_opt);
        self.save_calls_this_boot += 1;
        if (self.fault == .pre_apply_nv_save_cut and state.overall_state == @backingInt(rec.OverallState.pending_retry)) {
            self.fault = .none;
            return Err.hw_error.raw();
        }
        if (self.fault == .final_nv_save_cut and state.overall_state == @backingInt(rec.OverallState.converged)) {
            self.fault = .none;
            return Err.hw_error.raw();
        }
        self.nv = state.*;
        self.has_nv = true;
        self.nv_save_calls += 1;
        return Err.ok.raw();
    }

    fn hookQuery(ctx_opt: ?*anyopaque, target_raw: u32, out_ver: *u32, out_proto_opt: ?*u32) u16 {
        const self = fromCtx(ctx_opt);
        if (target_raw == @backingInt(bundle.Target.esp32_c6)) {
            if (self.fault == .query_fail_c6) {
                self.fault = .none;
                return Err.hw_error.raw();
            }
            out_ver.* = self.c6_ver;
            if (out_proto_opt) |p| p.* = self.c6_proto;
            return Err.ok.raw();
        }
        if (target_raw == @backingInt(bundle.Target.display)) {
            out_ver.* = self.disp_ver;
            if (out_proto_opt) |p| p.* = self.disp_proto;
            return Err.ok.raw();
        }
        return Err.not_found.raw();
    }

    fn hookApply(ctx_opt: ?*anyopaque, desc: *const bundle.ImageDesc) u16 {
        const self = fromCtx(ctx_opt);
        if (desc.target == @backingInt(bundle.Target.esp32_c6)) {
            self.c6_applies += 1;
            if (self.apply_always_fail_c6) return Err.hw_error.raw();
            if (self.fault == .apply_cut_before_flash_c6) {
                self.fault = .none;
                return Err.hw_error.raw();
            }
            if (!self.c6_never_converge and self.commit_ver_on_apply) {
                self.c6_ver = desc.image_version;
                if (desc.compat_proto_ver != 0) self.c6_proto = desc.compat_proto_ver;
            }
            if (self.fault == .apply_flashed_then_cut_c6) {
                self.fault = .none;
                return Err.hw_error.raw();
            }
            return Err.ok.raw();
        }
        if (desc.target == @backingInt(bundle.Target.display)) {
            self.disp_applies += 1;
            if (self.fault == .apply_cut_before_flash_disp) {
                self.fault = .none;
                return Err.hw_error.raw();
            }
            if (self.commit_ver_on_apply) {
                self.disp_ver = desc.image_version;
                if (desc.compat_proto_ver != 0) self.disp_proto = desc.compat_proto_ver;
            }
            return Err.ok.raw();
        }
        return Err.invalid_arg.raw();
    }

    fn hookBackoff(ctx_opt: ?*anyopaque, target_raw: u32, attempt: u8, delay_ms: u32) u16 {
        _ = target_raw;
        _ = attempt;
        const self = fromCtx(ctx_opt);
        if (self.backoff_calls < self.backoff_log.len) {
            self.backoff_log[self.backoff_calls] = delay_ms;
        }
        self.backoff_calls += 1;
        if (self.fault == .backoff_delay_cut) {
            self.fault = .none;
            return Err.hw_error.raw();
        }
        return Err.ok.raw();
    }

    fn hookSafeState(ctx_opt: ?*anyopaque, target_raw: u32, state: *const rec.NvState) void {
        _ = state;
        const self = fromCtx(ctx_opt);
        self.safe_calls += 1;
        self.last_safe_target = target_raw;
    }

    fn ops(self: *SimEnv) rec.Ops {
        return .{
            .nv_load = hookNvLoad,
            .nv_save = hookNvSave,
            .query_companion = hookQuery,
            .apply_companion = hookApply,
            .backoff_delay = hookBackoff,
            .on_safe_state = hookSafeState,
            .ctx = self.asCtx(),
        };
    }
};

fn makeBundle(bundle_ver: u32, c6_ver: u32, disp_ver: u32, c6_proto: u32) struct {
    hdr: bundle.Header,
    descs: [3]bundle.ImageDesc,
} {
    const pay_off = bundle.expectedPayloadsOffset(3);
    const descs = [3]bundle.ImageDesc{
        .{
            .target = @backingInt(bundle.Target.fw_app),
            .format = @backingInt(bundle.PayloadFmt.rot1_img),
            .flags = 0,
            .image_version = 50,
            .compat_proto_ver = c6_proto,
            .offset = pay_off,
            .size = 64,
            .reserved0 = 0,
            .reserved1 = 0,
            .sha256 = @splat(0x11),
        },
        .{
            .target = @backingInt(bundle.Target.esp32_c6),
            .format = @backingInt(bundle.PayloadFmt.c6_img),
            .flags = 0,
            .image_version = c6_ver,
            .compat_proto_ver = c6_proto,
            .offset = pay_off + 64,
            .size = 64,
            .reserved0 = 0,
            .reserved1 = 0,
            .sha256 = @splat(0x22),
        },
        .{
            .target = @backingInt(bundle.Target.display),
            .format = @backingInt(bundle.PayloadFmt.raw),
            .flags = 0,
            .image_version = disp_ver,
            .compat_proto_ver = 0,
            .offset = pay_off + 128,
            .size = 64,
            .reserved0 = 0,
            .reserved1 = 0,
            .sha256 = @splat(0x33),
        },
    };
    const hdr = bundle.Header{
        .magic = bundle.magic,
        .format_version = bundle.format_version,
        .header_bytes = bundle.header_bytes,
        .bundle_version = bundle_ver,
        .image_count = 3,
        .flags = 0,
        .total_bytes = pay_off + 192,
        .payloads_offset = pay_off,
        .sig_len = bundle.sig_slot_bytes,
        .reserved = 0,
    };
    return .{ .hdr = hdr, .descs = descs };
}
