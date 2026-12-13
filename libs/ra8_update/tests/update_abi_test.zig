// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `libs/ra8_update/tests/src/test_update_abi.c`.
//! Exercises `ra8_update_*`, `ra8_bundle_*`, and `ra8_reconcile_*` C ABI.

const std = @import("std");
const c = @import("c");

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
    last_rollback_reason: c.ra8_err_t = c.k_ra8_ok,
    force_sig_fail: bool = false,
    hash_acc: [c.k_ra8_update_sha256_bytes]u8 = @splat(0),
    hash_pos: u32 = 0,
};

var s_env: TestEnv = .{};

fn envReset(initial_floor: u32) void {
    s_env = .{ .floor = initial_floor };
}

fn mockPrepare(ctx: ?*anyopaque, hint: u32) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    if (hint > test_buf_bytes) return c.k_ra8_err_invalid_size;
    @memset(env.storage[0..hint], 0xFF);
    env.storage_len = hint;
    env.prepare_calls += 1;
    return c.k_ra8_ok;
}

fn mockWrite(ctx: ?*anyopaque, off: u32, data: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memcpy(env.storage[off..][0..len], data[0..len]);
    return c.k_ra8_ok;
}

fn mockReadback(ctx: ?*anyopaque, off: u32, out: [*c]u8, len: u32) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memcpy(out[0..len], env.storage[off..][0..len]);
    return c.k_ra8_ok;
}

fn mockShaInit(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memset(&env.hash_acc, 0x5A);
    env.hash_pos = 0;
    return c.k_ra8_ok;
}

fn mockShaUpdate(ctx: ?*anyopaque, data: [*c]const u8, len: u32) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    var i: u32 = 0;
    while (i < len) : (i += 1) {
        const idx = env.hash_pos % c.k_ra8_update_sha256_bytes;
        env.hash_acc[idx] = (env.hash_acc[idx] *% 33) ^ data[i];
        env.hash_pos += 1;
    }
    return c.k_ra8_ok;
}

fn mockShaFinal(ctx: ?*anyopaque, out: [*c]u8) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    @memcpy(out[0..c.k_ra8_update_sha256_bytes], &env.hash_acc);
    return c.k_ra8_ok;
}

fn mockEcdsaVerify(
    ctx: ?*anyopaque,
    pubkey: u32,
    digest: [*c]const u8,
    sig: [*c]const u8,
    sig_len: u32,
) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    if (env.force_sig_fail or pubkey != test_pubkey or sig_len < c.k_ra8_update_sha256_bytes) {
        return c.k_ra8_err_validation_failed;
    }
    return if (std.mem.eql(u8, digest[0..c.k_ra8_update_sha256_bytes], sig[0..c.k_ra8_update_sha256_bytes]))
        c.k_ra8_ok
    else
        c.k_ra8_err_validation_failed;
}

fn mockReadFloor(ctx: ?*anyopaque, out_ver: ?*u32) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    out_ver.?.* = env.floor;
    return c.k_ra8_ok;
}

fn mockCommitFloor(ctx: ?*anyopaque, new_ver: u32) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.commit_floor_calls += 1;
    if (new_ver > env.floor) env.floor = new_ver;
    return c.k_ra8_ok;
}

fn mockCommit(ctx: ?*anyopaque, _: u32, _: u32, is_trial: bool, trial_budget: u8) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.last_commit_is_trial = is_trial;
    env.last_trial_budget = trial_budget;
    env.commit_calls += 1;
    return c.k_ra8_ok;
}

fn mockConfirm(ctx: ?*anyopaque) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.confirm_calls += 1;
    return c.k_ra8_ok;
}

fn mockRollback(ctx: ?*anyopaque, reason: c.ra8_err_t) callconv(.c) c.ra8_err_t {
    const env: *TestEnv = @ptrCast(@alignCast(ctx.?));
    env.rollback_calls += 1;
    env.last_rollback_reason = reason;
    return c.k_ra8_ok;
}

fn makeCfg(t: c.ra8_update_transport_t) !c.ra8_update_cfg_t {
    var decl: c.ra8_update_pipeline_decl_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_decl_canonical(t, &decl));
    return .{
        .decl = decl,
        .pubkey_handle = test_pubkey,
        .align_bytes = c.k_ra8_update_page_bytes,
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
    out_body: *[c.k_ra8_update_sha256_bytes]u8,
    out_sig: *[64]u8,
) void {
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, buf.ptr, @intCast(buf.len));
    _ = mockShaFinal(&s_env, out_body);

    var bound: [c.k_ra8_update_sha256_bytes]u8 = @splat(0);
    if (meta.len > 0) {
        _ = mockShaInit(&s_env);
        _ = mockShaUpdate(&s_env, meta.ptr, @intCast(meta.len));
        _ = mockShaUpdate(&s_env, out_body, c.k_ra8_update_sha256_bytes);
        _ = mockShaFinal(&s_env, &bound);
    } else {
        @memcpy(&bound, out_body);
    }
    @memset(out_sig, 0);
    @memcpy(out_sig[0..bound.len], &bound);
}

test "ota immediate flow verifies, commits, and advances floor" {
    envReset(4);
    const cfg = try makeCfg(c.k_ra8_update_transport_ota);
    var sess: c.ra8_update_session_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_init(&sess, &cfg));

    var payload: [128]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @truncate(i + 1);
    const meta = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var body_digest: [c.k_ra8_update_sha256_bytes]u8 = @splat(0);
    var sig: [64]u8 = @splat(0);
    computeExpectedDigest(&payload, &meta, &body_digest, &sig);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &payload, 64));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 64, payload[64..].ptr, 64));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));

    const req: c.ra8_update_verify_req_t = .{
        .expected_version = 6,
        .sig_len = 64,
        .meta_prefix_len = meta.len,
        .reserved0 = 0,
        .meta_prefix = &meta,
        .expected_sha256 = &body_digest,
        .sig = &sig,
    };
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(c.k_ra8_update_stage_verified, sess.stage);
    try std.testing.expectEqual(@as(u32, 0), s_env.commit_floor_calls);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_commit(&sess, 1));
    try std.testing.expectEqual(c.k_ra8_update_stage_confirmed, sess.stage);
    try std.testing.expect(!s_env.last_commit_is_trial);
    try std.testing.expectEqual(@as(u32, 6), s_env.floor);
    try std.testing.expectEqual(@as(u32, 1), s_env.commit_floor_calls);
    try std.testing.expect(c.ra8_update_stage_is_terminal(sess.stage));
}

test "dfu trial defers floor until confirm and rolls back on bad verify" {
    envReset(7);
    const cfg = try makeCfg(c.k_ra8_update_transport_dfu);
    var sess: c.ra8_update_session_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_init(&sess, &cfg));

    var payload: [128]u8 = @splat(0xA5);
    var body_digest: [c.k_ra8_update_sha256_bytes]u8 = @splat(0);
    var sig: [64]u8 = @splat(0);
    computeExpectedDigest(&payload, &.{}, &body_digest, &sig);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));

    const req: c.ra8_update_verify_req_t = .{
        .expected_version = 8,
        .sig_len = 64,
        .meta_prefix_len = 0,
        .reserved0 = 0,
        .meta_prefix = null,
        .expected_sha256 = &body_digest,
        .sig = &sig,
    };
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_commit(&sess, 2));
    try std.testing.expectEqual(c.k_ra8_update_stage_trial_pending, sess.stage);
    try std.testing.expect(s_env.last_commit_is_trial);
    try std.testing.expectEqual(@as(u8, 3), s_env.last_trial_budget);
    try std.testing.expectEqual(@as(u32, 7), s_env.floor);
    try std.testing.expectEqual(@as(u32, 0), s_env.commit_floor_calls);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_confirm(&sess));
    try std.testing.expectEqual(c.k_ra8_update_stage_confirmed, sess.stage);
    try std.testing.expectEqual(@as(u32, 8), s_env.floor);
    try std.testing.expectEqual(@as(u32, 1), s_env.confirm_calls);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_confirm(&sess));
    try std.testing.expectEqual(@as(u32, 1), s_env.confirm_calls);

    body_digest[0] ^= 0xFF;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));
    const prior_commits = s_env.commit_calls;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(c.k_ra8_update_stage_rolled_back, sess.stage);
    try std.testing.expectEqual(prior_commits, s_env.commit_calls);
    try std.testing.expectEqual(@as(u32, 1), s_env.rollback_calls);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_update_commit(&sess, 3));
}

test "guards, downgrade rejection, and explicit rollback" {
    envReset(9);
    var cfg = try makeCfg(c.k_ra8_update_transport_dfu);
    var sess: c.ra8_update_session_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_update_init(null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_update_init(&sess, null));
    cfg.storage.write = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_update_init(&sess, &cfg));

    cfg = try makeCfg(c.k_ra8_update_transport_dfu);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_init(&sess, &cfg));

    var payload: [64]u8 = @splat(0x3C);
    var body_digest: [c.k_ra8_update_sha256_bytes]u8 = @splat(0);
    var sig: [64]u8 = @splat(0);
    computeExpectedDigest(&payload, &.{}, &body_digest, &sig);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));
    var req: c.ra8_update_verify_req_t = .{
        .expected_version = 8,
        .sig_len = 64,
        .meta_prefix_len = 0,
        .reserved0 = 0,
        .meta_prefix = null,
        .expected_sha256 = &body_digest,
        .sig = &sig,
    };
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(c.k_ra8_update_stage_rolled_back, sess.stage);
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, s_env.last_rollback_reason);

    s_env.force_sig_fail = true;
    req.expected_version = 10;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &payload, payload.len));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_update_verify(&sess, &req, &scratch, scratch.len));
    try std.testing.expectEqual(c.k_ra8_update_stage_rolled_back, sess.stage);
    s_env.force_sig_fail = false;

    try std.testing.expectEqual(c.k_ra8_err_cancelled, c.ra8_update_rollback(&sess, c.k_ra8_err_cancelled));
    try std.testing.expectEqual(c.k_ra8_fail, c.ra8_update_rollback(&sess, c.k_ra8_ok));
}

fn signBundle(container: []u8, image_count: u16) void {
    const sig_off: usize = c.k_ra8_bundle_header_bytes + (@as(usize, image_count) * c.k_ra8_bundle_desc_bytes);
    var meta_digest: [c.k_ra8_update_sha256_bytes]u8 = @splat(0);
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, container.ptr, @intCast(sig_off));
    _ = mockShaFinal(&s_env, &meta_digest);
    @memset(container[sig_off..][0..c.k_ra8_bundle_sig_bytes], 0);
    @memcpy(container[sig_off..][0..meta_digest.len], &meta_digest);
}

test "ra8u multi-image bundle pipeline verifies, commits, and detects tampering" {
    envReset(5);
    var container: [test_buf_bytes]u8 = @splat(0);
    const pay_off: u32 = c.k_ra8_bundle_header_bytes + (2 * c.k_ra8_bundle_desc_bytes) + c.k_ra8_bundle_sig_bytes;
    const total: u32 = pay_off + 96;
    const hdr: c.ra8_bundle_hdr_t = .{
        .magic = c.k_ra8_bundle_magic,
        .format_version = c.k_ra8_bundle_format_ver,
        .header_bytes = c.k_ra8_bundle_header_bytes,
        .bundle_version = 11,
        .image_count = 2,
        .flags = 0,
        .total_bytes = total,
        .payloads_offset = pay_off,
        .sig_len = c.k_ra8_bundle_sig_bytes,
        .reserved = 0,
    };
    @memcpy(container[0..@sizeOf(c.ra8_bundle_hdr_t)], std.mem.asBytes(&hdr));
    @memset(container[pay_off..][0..48], 0x11);
    @memset(container[pay_off + 64 ..][0..32], 0x22);

    var descs: [2]c.ra8_bundle_image_desc_t = @splat(.{});
    descs[0].target = c.k_ra8_bundle_target_ra8_app;
    descs[0].format = c.k_ra8_bundle_fmt_rot1_img;
    descs[0].image_version = 11;
    descs[0].compat_proto_ver = 4;
    descs[0].offset = pay_off;
    descs[0].size = 48;
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, container[descs[0].offset..].ptr, descs[0].size);
    _ = mockShaFinal(&s_env, &descs[0].sha256);

    descs[1].target = c.k_ra8_bundle_target_esp32_c6;
    descs[1].format = c.k_ra8_bundle_fmt_c6_img;
    descs[1].image_version = 11;
    descs[1].compat_proto_ver = 4;
    descs[1].offset = pay_off + 64;
    descs[1].size = 32;
    _ = mockShaInit(&s_env);
    _ = mockShaUpdate(&s_env, container[descs[1].offset..].ptr, descs[1].size);
    _ = mockShaFinal(&s_env, &descs[1].sha256);

    @memcpy(container[c.k_ra8_bundle_header_bytes..][0..@sizeOf(@TypeOf(descs))], std.mem.asBytes(&descs));
    signBundle(&container, 2);

    const crypto: c.ra8_update_crypto_iface_t = .{
        .sha256_init = mockShaInit,
        .sha256_update = mockShaUpdate,
        .sha256_final = mockShaFinal,
        .ecdsa_verify = mockEcdsaVerify,
        .ctx = &s_env,
    };
    var out_hdr: c.ra8_bundle_hdr_t = .{};
    var out_descs: [4]c.ra8_bundle_image_desc_t = @splat(.{});
    var scratch: [test_scratch_size]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_bundle_verify_mem(&container, total, test_pubkey, 5, &crypto, &scratch, scratch.len, &out_hdr, &out_descs, 4),
    );
    var ra8_hit: c.ra8_bundle_image_desc_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_bundle_find_target(&out_descs, out_hdr.image_count, c.k_ra8_bundle_target_ra8_app, &ra8_hit));
    try std.testing.expectEqual(pay_off, ra8_hit.offset);

    const cfg = try makeCfg(c.k_ra8_update_transport_dfu);
    var sess: c.ra8_update_session_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_init(&sess, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, total));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &container, total));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_verify_bundle(&sess, 4, &scratch, scratch.len, &out_hdr, &out_descs, 4));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_commit(&sess, 9));
    try std.testing.expectEqual(c.k_ra8_update_stage_trial_pending, sess.stage);
    try std.testing.expectEqual(@as(u32, 5), s_env.floor);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_confirm(&sess));
    try std.testing.expectEqual(@as(u32, 11), s_env.floor);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, total));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &container, total));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));
    try std.testing.expectEqual(c.k_ra8_err_validation_failed, c.ra8_update_verify_bundle(&sess, 99, &scratch, scratch.len, &out_hdr, &out_descs, 4));
    try std.testing.expectEqual(c.k_ra8_update_stage_rolled_back, sess.stage);

    container[pay_off] ^= 0x80;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_begin(&sess, total));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_write(&sess, 0, &container, total));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_update_stage_finish(&sess));
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_update_verify_bundle(&sess, 4, &scratch, scratch.len, &out_hdr, &out_descs, 4));
    try std.testing.expectEqual(c.k_ra8_update_stage_rolled_back, sess.stage);
}

const CReconcileCtx = struct {
    has_nv: bool = false,
    nv: c.ra8_reconcile_nv_state_t = .{},
    c6_ver: u32 = 0,
    disp_ver: u32 = 0,
    c6_applies: u32 = 0,
    disp_applies: u32 = 0,
    safe_calls: u32 = 0,
    last_delay: u32 = 0,
    cut_after_c6_flash: bool = false,
    c6_stuck: bool = false,
};

fn cRecNvLoad(ctx: ?*anyopaque, out_state: ?*c.ra8_reconcile_nv_state_t) callconv(.c) c.ra8_err_t {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    if (!r.has_nv) return c.k_ra8_err_not_found;
    out_state.?.* = r.nv;
    return c.k_ra8_ok;
}

fn cRecNvSave(ctx: ?*anyopaque, state: ?*const c.ra8_reconcile_nv_state_t) callconv(.c) c.ra8_err_t {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    r.nv = state.?.*;
    r.has_nv = true;
    return c.k_ra8_ok;
}

fn cRecQuery(ctx: ?*anyopaque, target: c.ra8_bundle_target_t, out_ver: ?*u32, out_proto: ?*u32) callconv(.c) c.ra8_err_t {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    if (out_proto) |ptr| ptr.* = 4;
    if (target == c.k_ra8_bundle_target_esp32_c6) {
        out_ver.?.* = r.c6_ver;
        return c.k_ra8_ok;
    }
    if (target == c.k_ra8_bundle_target_display) {
        out_ver.?.* = r.disp_ver;
        return c.k_ra8_ok;
    }
    return c.k_ra8_err_not_found;
}

fn cRecApply(ctx: ?*anyopaque, desc: ?*const c.ra8_bundle_image_desc_t) callconv(.c) c.ra8_err_t {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    const d = desc.?;
    if (d.target == c.k_ra8_bundle_target_esp32_c6) {
        r.c6_applies += 1;
        if (r.c6_stuck) return c.k_ra8_err_hw_error;
        r.c6_ver = d.image_version;
        if (r.cut_after_c6_flash) {
            r.cut_after_c6_flash = false;
            return c.k_ra8_err_hw_error;
        }
        return c.k_ra8_ok;
    }
    if (d.target == c.k_ra8_bundle_target_display) {
        r.disp_applies += 1;
        r.disp_ver = d.image_version;
        return c.k_ra8_ok;
    }
    return c.k_ra8_err_invalid_arg;
}

fn cRecDelay(ctx: ?*anyopaque, _: c.ra8_bundle_target_t, _: u8, delay_ms: u32) callconv(.c) c.ra8_err_t {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    r.last_delay = delay_ms;
    return c.k_ra8_ok;
}

fn cRecSafe(ctx: ?*anyopaque, _: c.ra8_bundle_target_t, _: ?*const c.ra8_reconcile_nv_state_t) callconv(.c) void {
    const r: *CReconcileCtx = @ptrCast(@alignCast(ctx.?));
    r.safe_calls += 1;
}

test "reconcile desired state convergence and safe-halt retry budget" {
    const pay_off: u32 = c.k_ra8_bundle_header_bytes + 3 * c.k_ra8_bundle_desc_bytes + 64;
    var hdr: c.ra8_bundle_hdr_t = .{
        .magic = c.k_ra8_bundle_magic,
        .format_version = c.k_ra8_bundle_format_ver,
        .header_bytes = c.k_ra8_bundle_header_bytes,
        .bundle_version = 40,
        .image_count = 3,
        .flags = 0,
        .total_bytes = pay_off + 192,
        .payloads_offset = pay_off,
        .sig_len = 64,
        .reserved = 0,
    };
    var descs = [_]c.ra8_bundle_image_desc_t{
        .{ .target = c.k_ra8_bundle_target_ra8_app, .format = c.k_ra8_bundle_fmt_rot1_img, .image_version = 100, .offset = pay_off, .size = 64 },
        .{ .target = c.k_ra8_bundle_target_esp32_c6, .format = c.k_ra8_bundle_fmt_c6_img, .image_version = 200, .compat_proto_ver = 4, .offset = pay_off + 64, .size = 64 },
        .{ .target = c.k_ra8_bundle_target_display, .format = c.k_ra8_bundle_fmt_raw, .image_version = 300, .offset = pay_off + 128, .size = 64 },
    };
    var nv_check: c.ra8_reconcile_nv_state_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reconcile_nv_init(40, &descs, 3, &nv_check));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reconcile_nv_validate(&nv_check));
    nv_check.bundle_version ^= 1;
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, c.ra8_reconcile_nv_validate(&nv_check));

    const pol: c.ra8_reconcile_policy_t = .{
        .base_backoff_ms = 50,
        .max_backoff_ms = 200,
        .max_retries = 2,
        .backoff_shift = 2,
        .reprobe_after_apply = true,
    };
    var delay: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reconcile_compute_backoff_ms(&pol, 2, &delay));
    try std.testing.expectEqual(@as(u32, 100), delay);

    var ctx: CReconcileCtx = .{ .c6_ver = 10, .disp_ver = 15, .cut_after_c6_flash = true };
    const ops: c.ra8_reconcile_ops_t = .{
        .nv_load = cRecNvLoad,
        .nv_save = cRecNvSave,
        .query_companion = cRecQuery,
        .apply_companion = cRecApply,
        .backoff_delay = cRecDelay,
        .on_safe_state = cRecSafe,
        .ctx = &ctx,
    };
    var rpt: c.ra8_reconcile_report_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(c.k_ra8_reconcile_state_pending_retry, rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 1), ctx.c6_applies);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(c.k_ra8_reconcile_state_converged, rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 1), ctx.c6_applies);
    try std.testing.expectEqual(@as(u32, 1), ctx.disp_applies);

    hdr.bundle_version = 41;
    descs[1].image_version = 201;
    ctx.c6_stuck = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(c.k_ra8_reconcile_state_pending_retry, rpt.overall_state);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_reconcile_boot(&hdr, &descs, &pol, &ops, &rpt));
    try std.testing.expectEqual(c.k_ra8_reconcile_state_safe_halted, rpt.overall_state);
    try std.testing.expectEqual(@as(u32, 50), ctx.last_delay);
    try std.testing.expectEqual(@as(u32, 1), ctx.safe_calls);
    try std.testing.expectEqual(@as(u32, 3), ctx.c6_applies);
}
