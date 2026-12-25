// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Exercises the `fw_update_*`, `fw_bundle_*`, and `fw_reconcile_*` pointer-style session API.

const std = @import("std");
const err_mod = @import("err");
const pl = @import("pipeline");
const sess_mod = @import("session");
const bundle_mod = @import("bundle");
const rec_mod = @import("reconcile");

const fw_update = @import("fw_update");
const fw_update_decl_canonical = fw_update.update.fw_update_decl_canonical;
const fw_update_stage_is_terminal = fw_update.update.fw_update_stage_is_terminal;
const fw_update_init = fw_update.update.fw_update_init;
const fw_update_stage_begin = fw_update.update.fw_update_stage_begin;
const fw_update_stage_write = fw_update.update.fw_update_stage_write;
const fw_update_stage_finish = fw_update.update.fw_update_stage_finish;
const fw_update_verify = fw_update.update.fw_update_verify;
const fw_update_commit = fw_update.update.fw_update_commit;
const fw_update_confirm = fw_update.update.fw_update_confirm;
const fw_update_rollback = fw_update.update.fw_update_rollback;
const fw_bundle_find_target = fw_update.bundle.fw_bundle_find_target;
const fw_bundle_verify_mem = fw_update.bundle.fw_bundle_verify_mem;
const fw_update_verify_bundle = fw_update.bundle.fw_update_verify_bundle;
const fw_reconcile_nv_init = fw_update.reconcile.fw_reconcile_nv_init;
const fw_reconcile_nv_validate = fw_update.reconcile.fw_reconcile_nv_validate;
const fw_reconcile_compute_backoff_ms = fw_update.reconcile.fw_reconcile_compute_backoff_ms;
const fw_reconcile_boot = fw_update.reconcile.fw_reconcile_boot;

const test_buf_bytes: usize = 512;
const test_scratch_size: usize = 64;
const test_pubkey: u32 = 0xCAFEBABE;

const TestEnv = struct {
    storage: [test_buf_bytes]u8 = @splat(0),
    storage_len: u32 = 0,
    floor: u32 = 0,
    prepare_calls: u32 = 0,
    commit_calls: u32 = 0,
    confirm_calls: u32 = 0,
    rollback_calls: u32 = 0,
    commit_floor_calls: u32 = 0,
    last_commit_is_trial: bool = false,
    last_trial_budget: u8 = 0,
    last_rollback_reason: u16 = err_mod.Err.ok.raw(),
    force_sig_fail: bool = false,
    hash_acc: [pl.sha256_bytes]u8 = @splat(0),
    hash_pos: u32 = 0,
};

var s_env: TestEnv = .{};

fn envReset(initial_floor: u32) void {
    s_env = .{ .floor = initial_floor };
}

fn mockPrepare(ctx: ?*anyopaque, hint: u32) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    if (hint > test_buf_bytes) return err_mod.Err.invalid_size.raw();
    @memset(env.storage[0..hint], 0xFF);
    env.storage_len = hint;
    env.prepare_calls += 1;
    return err_mod.Err.ok.raw();
}

fn mockWrite(ctx: ?*anyopaque, off: u32, data: [*]const u8, len: u32) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memcpy(env.storage[off..][0..len], data[0..len]);
    return err_mod.Err.ok.raw();
}

fn mockReadback(ctx: ?*anyopaque, off: u32, out: [*]u8, len: u32) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memcpy(out[0..len], env.storage[off..][0..len]);
    return err_mod.Err.ok.raw();
}

fn mockShaInit(ctx: ?*anyopaque) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memset(&env.hash_acc, 0x5A);
    env.hash_pos = 0;
    return err_mod.Err.ok.raw();
}

fn mockShaUpdate(ctx: ?*anyopaque, data: [*]const u8, len: u32) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        const idx = env.hash_pos % pl.sha256_bytes;
        env.hash_acc[idx] = (env.hash_acc[idx] *% 33) ^ data[i];
        env.hash_pos += 1;
    }
    return err_mod.Err.ok.raw();
}

fn mockShaFinal(ctx: ?*anyopaque, out: [*]u8) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memcpy(out[0..pl.sha256_bytes], &env.hash_acc);
    return err_mod.Err.ok.raw();
}

fn mockEcdsaVerify(
    ctx: ?*anyopaque,
    pubkey: u32,
    digest: [*]const u8,
    sig: [*]const u8,
    sig_len: u32,
) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    if (env.force_sig_fail or pubkey != test_pubkey or sig_len < pl.sha256_bytes) {
        return err_mod.Err.validation_failed.raw();
    }
    return if (std.mem.eql(u8, digest[0..pl.sha256_bytes], sig[0..pl.sha256_bytes]))
        err_mod.Err.ok.raw()
    else
        err_mod.Err.validation_failed.raw();
}

fn mockReadFloor(ctx: ?*anyopaque, out_ver: *u32) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    out_ver.* = env.floor;
    return err_mod.Err.ok.raw();
}

fn mockCommitFloor(ctx: ?*anyopaque, new_ver: u32) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.commit_floor_calls += 1;
    if (new_ver > env.floor) env.floor = new_ver;
    return err_mod.Err.ok.raw();
}

fn mockCommit(ctx: ?*anyopaque, _: u32, _: u32, is_trial: bool, trial_budget: u8) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.last_commit_is_trial = is_trial;
    env.last_trial_budget = trial_budget;
    env.commit_calls += 1;
    return err_mod.Err.ok.raw();
}

fn mockConfirm(ctx: ?*anyopaque) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.confirm_calls += 1;
    return err_mod.Err.ok.raw();
}

fn mockRollback(ctx: ?*anyopaque, reason: u16) callconv(.c) u16 {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.rollback_calls += 1;
    env.last_rollback_reason = reason;
    return err_mod.Err.ok.raw();
}

fn makeCfg(t: u8) !sess_mod.Cfg {
    var decl = std.mem.zeroes(pl.PipelineDecl);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_decl_canonical(t, &decl));
    return .{
        .decl = decl,
        .pubkey_handle = test_pubkey,
        .align_bytes = pl.page_bytes,
        .max_bytes = test_buf_bytes,
        .reserved0 = 0,
        .storage = .{ .prepare = mockPrepare, .write = mockWrite, .readback = mockReadback, .ctx = &s_env },
        .crypto = .{
            .sha256_init = mockShaInit,
            .sha256_update = mockShaUpdate,
            .sha256_final = mockShaFinal,
            .ecdsa_verify = mockEcdsaVerify,
            .ctx = &s_env,
        },
        .rollback = .{ .read_floor = mockReadFloor, .commit_floor = mockCommitFloor, .ctx = &s_env },
        .commit = .{ .commit = mockCommit, .confirm = mockConfirm, .rollback = mockRollback, .ctx = &s_env },
    };
}

fn computeExpectedDigest(
    buf: []const u8,
    meta: []const u8,
    out_body: *[pl.sha256_bytes]u8,
    out_sig: *[64]u8,
) void {
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, buf.ptr, @intCast(buf.len));
    _ = mockShaFinal(&s_env, out_body);

    var bound: [pl.sha256_bytes]u8 = @splat(0);
    if (meta.len > 0) {
        _ = mockShaInit(&s_env);
        _ = mockShaUpdate(&s_env, meta.ptr, @intCast(meta.len));
        _ = mockShaUpdate(&s_env, out_body, pl.sha256_bytes);
        _ = mockShaFinal(&s_env, &bound);
    } else {
        @memcpy(&bound, out_body);
    }
    @memset(out_sig, 0);
    @memcpy(out_sig[0..bound.len], &bound);
}

test "ota immediate flow verifies, commits, and advances floor" {
    envReset(4);
    const cfg = try makeCfg(@backingInt(pl.Transport.ota));
    var sess = std.mem.zeroes(sess_mod.Session);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_init(&sess, &cfg));

    var payload: [128]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @truncate(i + 1);
    const meta = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var body_digest: [pl.sha256_bytes]u8 = @splat(0);
    var sig: [64]u8 = @splat(0);
    computeExpectedDigest(&payload, &meta, &body_digest, &sig);

    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &payload, 64));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 64, payload[64..].ptr, 64));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));

    const req: sess_mod.VerifyReq = .{
        .expected_version = 6,
        .sig_len = 64,
        .meta_prefix_len = meta.len,
        .reserved0 = 0,
        .meta_prefix = &meta,
        .expected_sha256 = &body_digest,
        .sig = &sig,
    };
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(@backingInt(pl.Stage.verified), sess.stage);
    try std.testing.expectEqual(@as(u32, 0), s_env.commit_floor_calls);

    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_commit(&sess, 1));
    try std.testing.expectEqual(@backingInt(pl.Stage.confirmed), sess.stage);
    try std.testing.expect(!s_env.last_commit_is_trial);
    try std.testing.expectEqual(@as(u32, 6), s_env.floor);
    try std.testing.expectEqual(@as(u32, 1), s_env.commit_floor_calls);
    try std.testing.expect(fw_update_stage_is_terminal(sess.stage));
}

test "dfu trial defers floor until confirm and rolls back on bad verify" {
    envReset(7);
    const cfg = try makeCfg(@backingInt(pl.Transport.dfu));
    var sess = std.mem.zeroes(sess_mod.Session);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_init(&sess, &cfg));

    var payload: [128]u8 = @splat(0xA5);
    var body_digest: [pl.sha256_bytes]u8 = @splat(0);
    var sig: [64]u8 = @splat(0);
    computeExpectedDigest(&payload, &.{}, &body_digest, &sig);

    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));

    const req: sess_mod.VerifyReq = .{
        .expected_version = 8,
        .sig_len = 64,
        .meta_prefix_len = 0,
        .reserved0 = 0,
        .meta_prefix = null,
        .expected_sha256 = &body_digest,
        .sig = &sig,
    };
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_commit(&sess, 2));
    try std.testing.expectEqual(@backingInt(pl.Stage.trial_pending), sess.stage);
    try std.testing.expect(s_env.last_commit_is_trial);
    try std.testing.expectEqual(@as(u8, 3), s_env.last_trial_budget);
    try std.testing.expectEqual(@as(u32, 7), s_env.floor);
    try std.testing.expectEqual(@as(u32, 0), s_env.commit_floor_calls);

    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_confirm(&sess));
    try std.testing.expectEqual(@backingInt(pl.Stage.confirmed), sess.stage);
    try std.testing.expectEqual(@as(u32, 8), s_env.floor);
    try std.testing.expectEqual(@as(u32, 1), s_env.confirm_calls);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_confirm(&sess));
    try std.testing.expectEqual(@as(u32, 1), s_env.confirm_calls);

    body_digest[0] ^= 0xFF;
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));
    const prior_commits = s_env.commit_calls;
    try std.testing.expectEqual(err_mod.Err.crc_mismatch.raw(), fw_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(@backingInt(pl.Stage.rolled_back), sess.stage);
    try std.testing.expectEqual(prior_commits, s_env.commit_calls);
    try std.testing.expectEqual(@as(u32, 1), s_env.rollback_calls);
    try std.testing.expectEqual(err_mod.Err.invalid_state.raw(), fw_update_commit(&sess, 3));
}

test "guards, downgrade rejection, and explicit rollback" {
    envReset(9);
    var cfg = try makeCfg(@backingInt(pl.Transport.dfu));
    var sess = std.mem.zeroes(sess_mod.Session);
    try std.testing.expectEqual(err_mod.Err.null_ptr.raw(), fw_update_init(null, &cfg));
    try std.testing.expectEqual(err_mod.Err.null_ptr.raw(), fw_update_init(&sess, null));
    cfg.storage.write = null;
    try std.testing.expectEqual(err_mod.Err.null_ptr.raw(), fw_update_init(&sess, &cfg));

    cfg = try makeCfg(@backingInt(pl.Transport.dfu));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_init(&sess, &cfg));

    var payload: [64]u8 = @splat(0x3C);
    var body_digest: [pl.sha256_bytes]u8 = @splat(0);
    var sig: [64]u8 = @splat(0);
    computeExpectedDigest(&payload, &.{}, &body_digest, &sig);

    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));
    var req: sess_mod.VerifyReq = .{
        .expected_version = 8,
        .sig_len = 64,
        .meta_prefix_len = 0,
        .reserved0 = 0,
        .meta_prefix = null,
        .expected_sha256 = &body_digest,
        .sig = &sig,
    };
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(err_mod.Err.validation_failed.raw(), fw_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(@backingInt(pl.Stage.rolled_back), sess.stage);
    try std.testing.expectEqual(err_mod.Err.validation_failed.raw(), s_env.last_rollback_reason);

    s_env.force_sig_fail = true;
    req.expected_version = 10;
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));
    try std.testing.expectEqual(err_mod.Err.validation_failed.raw(), fw_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(@backingInt(pl.Stage.rolled_back), sess.stage);
    s_env.force_sig_fail = false;

    try std.testing.expectEqual(@as(u16, 0x010E), fw_update_rollback(&sess, @as(u16, 0x010E)));
    try std.testing.expectEqual(err_mod.Err.fail.raw(), fw_update_rollback(&sess, err_mod.Err.ok.raw()));
}

fn signBundle(container: []u8, image_count: u16) void {
    const sig_off: usize = bundle_mod.header_bytes + (@as(usize, image_count) * bundle_mod.desc_bytes);
    var meta_digest: [pl.sha256_bytes]u8 = @splat(0);
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, container.ptr, @intCast(sig_off));
    _ = mockShaFinal(&s_env, &meta_digest);
    @memset(container[sig_off..][0..bundle_mod.sig_slot_bytes], 0);
    @memcpy(container[sig_off..][0..meta_digest.len], &meta_digest);
}

test "ra8u multi-image bundle pipeline verifies, commits, and detects tampering" {
    envReset(5);
    var container: [test_buf_bytes]u8 = @splat(0);
    const pay_off: u32 = bundle_mod.header_bytes + (2 * bundle_mod.desc_bytes) + bundle_mod.sig_slot_bytes;
    const total: u32 = pay_off + 96;
    const hdr: bundle_mod.Header = .{
        .magic = bundle_mod.magic,
        .format_version = bundle_mod.format_version,
        .header_bytes = bundle_mod.header_bytes,
        .bundle_version = 11,
        .image_count = 2,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = bundle_mod.sig_slot_bytes,
        .reserved = 0,
    };
    @memcpy(container[0..@sizeOf(bundle_mod.Header)], std.mem.asBytes(&hdr));
    @memset(container[pay_off..][0..48], 0x11);
    @memset(container[pay_off + 64 ..][0..32], 0x22);

    var descs: [2]bundle_mod.ImageDesc = @splat(std.mem.zeroes(bundle_mod.ImageDesc));
    descs[0].target = @backingInt(bundle_mod.Target.fw_app);
    descs[0].format = @backingInt(bundle_mod.PayloadFmt.rot1_img);
    descs[0].image_version = 11;
    descs[0].compat_proto_ver = 4;
    descs[0].offset = pay_off;
    descs[0].size = 48;
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, container[descs[0].offset..].ptr, descs[0].size);
    _ = mockShaFinal(&s_env, &descs[0].sha256);

    descs[1].target = @backingInt(bundle_mod.Target.esp32_c6);
    descs[1].format = @backingInt(bundle_mod.PayloadFmt.c6_img);
    descs[1].image_version = 11;
    descs[1].compat_proto_ver = 4;
    descs[1].offset = pay_off + 64;
    descs[1].size = 32;
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, container[descs[1].offset..].ptr, descs[1].size);
    _ = mockShaFinal(&s_env, &descs[1].sha256);

    @memcpy(container[bundle_mod.header_bytes..][0..@sizeOf(@TypeOf(descs))], std.mem.asBytes(&descs));
    signBundle(&container, 2);

    const crypto: sess_mod.CryptoIface = .{
        .sha256_init = mockShaInit,
        .sha256_update = mockShaUpdate,
        .sha256_final = mockShaFinal,
        .ecdsa_verify = mockEcdsaVerify,
        .ctx = &s_env,
    };
    var out_hdr = std.mem.zeroes(bundle_mod.Header);
    var out_descs: [4]bundle_mod.ImageDesc = @splat(std.mem.zeroes(bundle_mod.ImageDesc));
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(
        err_mod.Err.ok.raw(),
        fw_bundle_verify_mem(&container, total, test_pubkey, 5, &crypto, &scratch, scratch.len, &out_hdr, &out_descs, 4),
    );
    var ra8_hit = std.mem.zeroes(bundle_mod.ImageDesc);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_bundle_find_target(&out_descs, out_hdr.image_count, @backingInt(bundle_mod.Target.fw_app), &ra8_hit));
    try std.testing.expectEqual(pay_off, ra8_hit.offset);

    const cfg = try makeCfg(@backingInt(pl.Transport.dfu));
    var sess = std.mem.zeroes(sess_mod.Session);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_init(&sess, &cfg));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &container, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_verify_bundle(&sess, 4, &scratch, scratch.len, &out_hdr, &out_descs, 4));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_commit(&sess, 9));
    try std.testing.expectEqual(@backingInt(pl.Stage.trial_pending), sess.stage);
    try std.testing.expectEqual(@as(u32, 5), s_env.floor);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_confirm(&sess));
    try std.testing.expectEqual(@as(u32, 11), s_env.floor);

    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &container, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));
    try std.testing.expectEqual(err_mod.Err.validation_failed.raw(), fw_update_verify_bundle(&sess, 99, &scratch, scratch.len, &out_hdr, &out_descs, 4));
    try std.testing.expectEqual(@backingInt(pl.Stage.rolled_back), sess.stage);

    container[pay_off] ^= 0x80;
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess, 0, &container, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess));
    try std.testing.expectEqual(err_mod.Err.crc_mismatch.raw(), fw_update_verify_bundle(&sess, 4, &scratch, scratch.len, &out_hdr, &out_descs, 4));
    try std.testing.expectEqual(@backingInt(pl.Stage.rolled_back), sess.stage);
}

const CReconcileCtx = struct {
    has_nv: bool = false,
    nv: rec_mod.NvState = std.mem.zeroes(rec_mod.NvState),
    c6_ver: u32 = 0,
    disp_ver: u32 = 0,
    c6_applies: u32 = 0,
    disp_applies: u32 = 0,
    safe_calls: u32 = 0,
    last_delay: u32 = 0,
    cut_after_c6_flash: bool = false,
    c6_stuck: bool = false,
};

fn cRecNvLoad(ctx: ?*anyopaque, out_state: *rec_mod.NvState) callconv(.c) u16 {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    if (!r.has_nv) return err_mod.Err.not_found.raw();
    out_state.* = r.nv;
    return err_mod.Err.ok.raw();
}

fn cRecNvSave(ctx: ?*anyopaque, state: *const rec_mod.NvState) callconv(.c) u16 {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    r.nv = state.*;
    r.has_nv = true;
    return err_mod.Err.ok.raw();
}

fn cRecQuery(ctx: ?*anyopaque, target: u32, out_ver: *u32, out_proto: ?*u32) callconv(.c) u16 {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    if (out_proto) |ptr| ptr.* = 4;
    if (target == @backingInt(bundle_mod.Target.esp32_c6)) {
        out_ver.* = r.c6_ver;
        return err_mod.Err.ok.raw();
    }
    if (target == @backingInt(bundle_mod.Target.display)) {
        out_ver.* = r.disp_ver;
        return err_mod.Err.ok.raw();
    }
    return err_mod.Err.not_found.raw();
}

fn cRecApply(ctx: ?*anyopaque, desc: *const bundle_mod.ImageDesc) callconv(.c) u16 {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    const d = desc;
    if (d.target == @backingInt(bundle_mod.Target.esp32_c6)) {
        r.c6_applies += 1;
        if (r.c6_stuck) return err_mod.Err.hw_error.raw();
        r.c6_ver = d.image_version;
        if (r.cut_after_c6_flash) {
            r.cut_after_c6_flash = false;
            return err_mod.Err.hw_error.raw();
        }
        return err_mod.Err.ok.raw();
    }
    if (d.target == @backingInt(bundle_mod.Target.display)) {
        r.disp_applies += 1;
        r.disp_ver = d.image_version;
        return err_mod.Err.ok.raw();
    }
    return err_mod.Err.invalid_arg.raw();
}

fn cRecDelay(ctx: ?*anyopaque, _: u32, _: u8, delay_ms: u32) callconv(.c) u16 {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    r.last_delay = delay_ms;
    return err_mod.Err.ok.raw();
}

fn cRecSafe(ctx: ?*anyopaque, _: u32, _: ?*const rec_mod.NvState) callconv(.c) void {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    r.safe_calls += 1;
}

fn zeroDesc(target: u32, format: u16, image_version: u32, compat_proto_ver: u32, offset: u32, size: u32) bundle_mod.ImageDesc {
    var d = std.mem.zeroes(bundle_mod.ImageDesc);
    d.target = target;
    d.format = format;
    d.image_version = image_version;
    d.compat_proto_ver = compat_proto_ver;
    d.offset = offset;
    d.size = size;
    return d;
}

test "reconcile desired state convergence and safe-halt retry budget" {
    const pay_off: u32 = bundle_mod.header_bytes + 3 * bundle_mod.desc_bytes + 64;
    var hdr: bundle_mod.Header = .{
        .magic = bundle_mod.magic,
        .format_version = bundle_mod.format_version,
        .header_bytes = bundle_mod.header_bytes,
        .bundle_version = 40,
        .image_count = 3,
        .flags = 0,
        .total_bytes = pay_off + 192,
        .payloads_offset = pay_off,
        .sig_len = 64,
        .reserved = 0,
    };
    var descs = [_]bundle_mod.ImageDesc{
        zeroDesc(@backingInt(bundle_mod.Target.fw_app), @backingInt(bundle_mod.PayloadFmt.rot1_img), 100, 0, pay_off, 64),
        zeroDesc(@backingInt(bundle_mod.Target.esp32_c6), @backingInt(bundle_mod.PayloadFmt.c6_img), 200, 4, pay_off + 64, 64),
        zeroDesc(@backingInt(bundle_mod.Target.display), @backingInt(bundle_mod.PayloadFmt.raw), 300, 0, pay_off + 128, 64),
    };
    var nv_check = std.mem.zeroes(rec_mod.NvState);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_reconcile_nv_init(40, &descs, 3, &nv_check));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_reconcile_nv_validate(&nv_check));
    nv_check.bundle_version ^= 1;
    try std.testing.expectEqual(err_mod.Err.crc_mismatch.raw(), fw_reconcile_nv_validate(&nv_check));

    const pol: rec_mod.Policy = .{
        .base_backoff_ms = 50,
        .max_backoff_ms = 200,
        .max_retries = 2,
        .backoff_shift = 2,
        .reprobe_after_apply = true,
        .reserved0 = 0,
    };
    var delay: u32 = 0;
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_reconcile_compute_backoff_ms(&pol, 2, &delay));
    try std.testing.expectEqual(@as(u32, 100), delay);

    var ctx: CReconcileCtx = .{ .c6_ver = 10, .disp_ver = 15, .cut_after_c6_flash = true };
    const ops: rec_mod.Ops = .{
        .nv_load = cRecNvLoad,
        .nv_save = cRecNvSave,
        .query_companion = cRecQuery,
        .apply_companion = cRecApply,
        .backoff_delay = cRecDelay,
        .on_safe_state = cRecSafe,
        .ctx = &ctx,
    };
    var rpt = std.mem.zeroes(rec_mod.Report);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec_mod.OverallState.pending_retry), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 1), ctx.c6_applies);

    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec_mod.OverallState.converged), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 1), ctx.c6_applies);
    try std.testing.expectEqual(@as(u32, 1), ctx.disp_applies);

    hdr.bundle_version = 41;
    descs[1].image_version = 201;
    ctx.c6_stuck = true;
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec_mod.OverallState.pending_retry), rpt.overall_state);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(@backingInt(rec_mod.OverallState.safe_halted), rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 50), ctx.last_delay);
    try std.testing.expectEqual(@as(u32, 1), ctx.safe_calls);
    try std.testing.expectEqual(@as(u32, 3), ctx.c6_applies);
}

test "rehashSpan rejects start_offset + span_bytes u32 overflow without panicking" {
    envReset(0);
    var sess_obj = std.mem.zeroes(sess_mod.Session);
    const cfg = try makeCfg(@backingInt(pl.Transport.ota));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_init(&sess_obj, &cfg));

    var scratch: [16]u8 = @splat(0);
    var digest: [pl.sha256_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        err_mod.Err.invalid_size.raw(),
        sess_mod.rehashSpan(&sess_obj, std.math.maxInt(u32) - 8, 16, &scratch, &digest),
    );
    try std.testing.expectEqual(
        err_mod.Err.invalid_size.raw(),
        sess_mod.rehashSpan(&sess_obj, 0, 16, scratch[0..0], &digest),
    );
}

test "verifyBundleSession detects TOCTOU header mutation between header and metadata reads" {
    const ToctouCtx = struct {
        buf: [512]u8 = @splat(0),
        read_calls: u32 = 0,
        hash_acc: [pl.sha256_bytes]u8 = @splat(0),
        hash_pos: u32 = 0,
        rollback_calls: u32 = 0,

        fn prep(_: ?*anyopaque, _: u32) callconv(.c) u16 {
            return err_mod.Err.ok.raw();
        }
        fn wr(ctx: ?*anyopaque, off: u32, data: [*]const u8, len: u32) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            @memcpy(self.buf[off .. off + len], data[0..len]);
            return err_mod.Err.ok.raw();
        }
        fn rb(ctx: ?*anyopaque, off: u32, out: [*]u8, len: u32) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.read_calls += 1;
            @memcpy(out[0..len], self.buf[off .. off + len]);
            if (self.read_calls == 2 and off == 0 and len >= 12) {
                out[8] ^= 0x01;
            }
            return err_mod.Err.ok.raw();
        }
        fn hInit(ctx: ?*anyopaque) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            @memset(&self.hash_acc, 0);
            self.hash_pos = 0;
            return err_mod.Err.ok.raw();
        }
        fn hUpd(ctx: ?*anyopaque, data: [*]const u8, len: u32) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            for (0..len) |i| {
                self.hash_acc[self.hash_pos % pl.sha256_bytes] ^= data[i];
                self.hash_pos += 1;
            }
            return err_mod.Err.ok.raw();
        }
        fn hFin(ctx: ?*anyopaque, out: [*]u8) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            @memcpy(out[0..pl.sha256_bytes], &self.hash_acc);
            return err_mod.Err.ok.raw();
        }
        fn ecdsa(_: ?*anyopaque, _: u32, _: [*]const u8, _: [*]const u8, _: u32) callconv(.c) u16 {
            return err_mod.Err.ok.raw();
        }
        fn rFloor(_: ?*anyopaque, out: *u32) callconv(.c) u16 {
            out.* = 0;
            return err_mod.Err.ok.raw();
        }
        fn cFloor(_: ?*anyopaque, _: u32) callconv(.c) u16 {
            return err_mod.Err.ok.raw();
        }
        fn cmt(_: ?*anyopaque, _: u32, _: u32, _: bool, _: u8) callconv(.c) u16 {
            return err_mod.Err.ok.raw();
        }
        fn rbCb(ctx: ?*anyopaque, _: u16) callconv(.c) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.rollback_calls += 1;
            return err_mod.Err.ok.raw();
        }
    };

    var tctx = ToctouCtx{};
    const pay_off = bundle_mod.expectedPayloadsOffset(1);
    const total = pay_off + 64;
    var raw: [512]u8 = @splat(0);
    std.mem.writeInt(u32, raw[0..4], bundle_mod.magic, .little);
    std.mem.writeInt(u16, raw[4..6], bundle_mod.format_version, .little);
    std.mem.writeInt(u16, raw[6..8], bundle_mod.header_bytes, .little);
    std.mem.writeInt(u32, raw[8..12], 50, .little);
    std.mem.writeInt(u16, raw[12..14], 1, .little);
    std.mem.writeInt(u32, raw[16..20], total, .little);
    std.mem.writeInt(u32, raw[20..24], pay_off, .little);
    std.mem.writeInt(u32, raw[24..28], bundle_mod.sig_slot_bytes, .little);

    const cfg: sess_mod.Cfg = .{
        .decl = pl.canonicalDecl(.ota),
        .pubkey_handle = test_pubkey,
        .align_bytes = 32,
        .max_bytes = 512,
        .reserved0 = 0,
        .storage = .{ .prepare = ToctouCtx.prep, .write = ToctouCtx.wr, .readback = ToctouCtx.rb, .ctx = &tctx },
        .crypto = .{
            .sha256_init = ToctouCtx.hInit,
            .sha256_update = ToctouCtx.hUpd,
            .sha256_final = ToctouCtx.hFin,
            .ecdsa_verify = ToctouCtx.ecdsa,
            .ctx = &tctx,
        },
        .rollback = .{ .read_floor = ToctouCtx.rFloor, .commit_floor = ToctouCtx.cFloor, .ctx = &tctx },
        .commit = .{ .commit = ToctouCtx.cmt, .confirm = null, .rollback = ToctouCtx.rbCb, .ctx = &tctx },
    };

    var sess_obj = std.mem.zeroes(sess_mod.Session);
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_init(&sess_obj, &cfg));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_begin(&sess_obj, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_write(&sess_obj, 0, &raw, total));
    try std.testing.expectEqual(err_mod.Err.ok.raw(), fw_update_stage_finish(&sess_obj));

    var scratch: [64]u8 = @splat(0);
    var out_hdr = std.mem.zeroes(bundle_mod.Header);
    var out_descs: [bundle_mod.max_images]bundle_mod.ImageDesc = undefined;
    try std.testing.expectEqual(
        err_mod.Err.validation_failed.raw(),
        bundle_mod.verifyBundleSession(&sess_obj, 0, &scratch, &out_hdr, &out_descs),
    );
    try std.testing.expectEqual(@as(u32, 1), tctx.rollback_calls);
    try std.testing.expectEqual(@backingInt(pl.Stage.rolled_back), sess_obj.stage);
}
