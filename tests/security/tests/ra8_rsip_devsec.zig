// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const rsip_off = ra8_regs.rsip.offsets;
const rsip_fld = ra8_regs.rsip.fields;

const t_blob_cap: usize = 64;
const t_sig_cap: usize = 256;
const t_rsa_key_bits: usize = 4096;
const t_poison_word: u32 = 0xFF;
const t_body_fill: u32 = 0xA5A5A5A5;
const ra8_rsip_test_kv_fill: u8 = 0x7C;
const ra8_rsip_test_kv_fill_w: u32 = 0x7C7C7C7C;
const ra8_rsip_test_kv_tail_w: u32 = 0x3F3E3D3C;

fn internalPrep() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    _ = hal.abi.ra8_mstp_init();
}

fn internalPrepRunning() !void {
    internalPrep();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
}

fn internalKdfVec(op: rsip_fld.Ra8RsipKdfOp, ikm: ?*const hal.rsip.Handle, out: *hal.rsip.Handle) fw_err.Err {
    const label = [8]u8{ 'l', 'a', 'b', 'e', 'l', 0, 0, 0 };
    return hal.abi.ra8_rsip_kdf(op, ikm, &label, label.len, null, 0, 32, out);
}

test "rsip rsa sign+verify" {
    try internalPrepRunning();
    var key: hal.rsip.Handle = .{};
    key.alg = @intCast(rsip_fld.ra8_rsip_oem_cmd_rsa2048_priv);
    key.body_words = rsip_fld.ra8_rsip_handle_words_rsa2048_priv;
    const digest: [32]u8 = @splat(0);
    var sig: [t_sig_cap]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_rsa_sign(&key, rsip_fld.ra8_rsip_rsa_2048, &digest, digest.len, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_rsa_verify(&key, rsip_fld.ra8_rsip_rsa_2048, &digest, digest.len, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_sign(&key, 5, &digest, digest.len, &sig));
}

test "rsip rsa sign/encrypt/decrypt forward engine error" {
    try internalPrepRunning();
    var key: hal.rsip.Handle = .{};
    key.alg = @intCast(rsip_fld.ra8_rsip_oem_cmd_rsa2048_priv);
    key.body_words = rsip_fld.ra8_rsip_handle_words_rsa2048_priv;
    const digest: [32]u8 = @splat(0);
    var sig: [t_sig_cap]u8 = @splat(0);

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_ret).* = 1;
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), hal.abi.ra8_rsip_rsa_sign(&key, rsip_fld.ra8_rsip_rsa_2048, &digest, digest.len, &sig));

    const pt: [256]u8 = @splat(0);
    var ct: [t_sig_cap]u8 = @splat(0);
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_ret).* = 1;
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), hal.abi.ra8_rsip_rsa_encrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &pt, pt.len, &ct));

    var recovered: [t_sig_cap]u8 = @splat(0);
    var recovered_len: u32 = 0;
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_ret).* = 1;
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), hal.abi.ra8_rsip_rsa_decrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &ct, &recovered, recovered.len, &recovered_len));
}

test "rsip ecdsa + ecdh" {
    try internalPrepRunning();
    var key: hal.rsip.Handle = .{};
    key.alg = @intCast(rsip_fld.ra8_rsip_oem_cmd_ecc_secp256r1_priv);
    key.body_words = rsip_fld.ra8_rsip_handle_words_ecc256_priv;
    const digest: [32]u8 = @splat(0);
    var sig: [t_blob_cap]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_sign(&key, rsip_fld.ra8_rsip_curve_secp256r1, &digest, digest.len, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_verify(&key, rsip_fld.ra8_rsip_curve_secp256r1, &digest, digest.len, &sig));

    const peer_x: [32]u8 = @splat(0);
    const peer_y: [32]u8 = @splat(0);
    var shared: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdh_compute(&key, rsip_fld.ra8_rsip_curve_secp256r1, &peer_x, &peer_y, &shared));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_hmac_sha256), shared.alg);
}

test "rsip oem bl version" {
    try internalPrepRunning();
    var v0: u32 = t_poison_word;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_oem_bl_version_get(&v0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_oem_bl_version_increment());
    var v1: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_oem_bl_version_get(&v1));
    try testing.expectEqual(v0 + 1, v1);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_oem_bl_version_lock());
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_state), hal.abi.ra8_rsip_oem_bl_version_increment());
}

test "rsip kv read/write/erase/count" {
    try internalPrepRunning();
    var blob: [t_blob_cap]u8 = undefined;
    for (&blob, 0..) |*b, i| {
        b.* = @truncate(i);
    }
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_kv_write(3, &blob));

    try testing.expectEqual(ra8_rsip_test_kv_tail_w, rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kv_data).*);
    try testing.expectEqual(@as(u32, 3), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kv_slot).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_kv_op_write), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kv_ctrl).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_kv_op_write), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_op).*);

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kv_data).* = ra8_rsip_test_kv_fill_w;
    var back: [t_blob_cap]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_kv_read(3, &back));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_kv_op_read), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kv_ctrl).*);
    for (back) |b| {
        try testing.expectEqual(ra8_rsip_test_kv_fill, b);
    }

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_kv_erase(3));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_kv_op_erase), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kv_ctrl).*);

    var count: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_kv_count(&count));

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_kv_read(99, &back));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_kv_write(99, &blob));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_kv_erase(99));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kv_read(3, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kv_write(3, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kv_count(null));
}

test "rsip kv engine error" {
    try internalPrepRunning();
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_ret).* = 1;
    var back: [t_blob_cap]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), hal.abi.ra8_rsip_kv_read(3, &back));
    try testing.expectEqual(@as(u8, 0x00), back[0]);
}

test "rsip key wrap/unwrap" {
    try internalPrepRunning();
    const kek_bytes: [16]u8 = @splat(0);
    var kek: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&kek_bytes, &kek));

    var src: hal.rsip.Handle = .{};
    src.alg = @intCast(rsip_fld.ra8_rsip_oem_cmd_aes128);
    src.body_words = rsip_fld.ra8_rsip_handle_words_aes128;
    for (0..src.body_words) |i| {
        src.body[i] = t_body_fill ^ @as(u32, @intCast(i));
    }

    const iv: [16]u8 = @splat(0);
    var blob: [t_blob_cap]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_wrap(&kek, &iv, &src, &blob));

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kw_handle).* = @intCast(rsip_fld.ra8_rsip_oem_cmd_aes128);
    var dest: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_unwrap(&kek, &iv, &blob, &dest));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes128), dest.alg);

    var bad_kek = src;
    bad_kek.alg = @intCast(rsip_fld.ra8_rsip_oem_cmd_chacha20);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_key_wrap(&bad_kek, &iv, &src, &blob));
}

test "rsip kdf" {
    try internalPrepRunning();
    const key: [32]u8 = @splat(0);
    var ikm: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, &key, key.len, &ikm));

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kdf_out).* = @intCast(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256);
    const label = [8]u8{ 'l', 'a', 'b', 'e', 'l', 0, 0, 0 };
    var out: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_hkdf_sha256, &ikm, &label, label.len, null, 0, 32, &out));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_hmac_sha256), out.alg);

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kdf_out).* = @intCast(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_huk_label, null, &label, label.len, null, 0, 32, &out));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_hkdf_sha256, null, &label, label.len, null, 0, 32, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_hkdf_sha256, &ikm, &label, label.len, null, 0, 0, &out));
}

test "rsip life" {
    try internalPrepRunning();
    var st: rsip_fld.Ra8RsipLifeState = rsip_fld.ra8_rsip_life_cm;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_life_get(&st));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_life_advance(rsip_fld.ra8_rsip_life_dpl));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_life_get(&st));
    try testing.expectEqual(@as(rsip_fld.Ra8RsipLifeState, rsip_fld.ra8_rsip_life_dpl), st);

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_state), hal.abi.ra8_rsip_life_advance(rsip_fld.ra8_rsip_life_cm));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_life_advance(99));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_life_get(null));
}

test "rsip debug level" {
    try internalPrepRunning();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_debug_level_set(rsip_fld.ra8_rsip_debug_al1));
    var out: rsip_fld.Ra8RsipDebugLevel = rsip_fld.ra8_rsip_debug_al0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_debug_level_get(&out));
    try testing.expectEqual(@as(rsip_fld.Ra8RsipDebugLevel, rsip_fld.ra8_rsip_debug_al1), out);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_debug_level_set(99));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_debug_level_get(null));
}

test "rsip tamper + dpa" {
    try internalPrepRunning();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_tamper_enable(@as(u32, rsip_fld.ra8_rsip_tamper_src_ext0) | @as(u32, rsip_fld.ra8_rsip_tamper_src_volt)));
    var flags: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_tamper_status(&flags));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_tamper_ack(rsip_fld.ra8_rsip_tamper_src_ext0));

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_tamper_enable(0xFFFFFFFF));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_tamper_ack(0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_tamper_ack(0xFFFFFFFF));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_tamper_status(null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_dpa_arm(true));
    try testing.expect((rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_ctrl).* & @as(u32, rsip_fld.ra8_rsip_mask_ctrl_dpa_arm)) != 0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_dpa_arm(false));
    try testing.expect((rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_ctrl).* & @as(u32, rsip_fld.ra8_rsip_mask_ctrl_dpa_arm)) == 0);
}

test "rsip dotf route" {
    try internalPrepRunning();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_dotf_route(0, 5, true));
    try testing.expect((rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_dotf0_ctrl).* & @as(u32, rsip_fld.ra8_rsip_dotf_on)) != 0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_dotf_route(1, 0, false));
    try testing.expectEqual(@as(u32, 0), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_dotf1_ctrl).*);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_dotf_route(2, 0, true));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_dotf_route(0, 99, true));
}

test "rsip rsa_sign MC/DC: 4-cond size selector" {
    try internalPrepRunning();
    var key: hal.rsip.Handle = .{};
    key.alg = @intCast(rsip_fld.ra8_rsip_sym_alg_aes128);
    const digest: [64]u8 = @splat(0);
    var sig: [t_rsa_key_bits / 8]u8 = @splat(0);
    _ = hal.abi.ra8_rsip_rsa_sign(&key, rsip_fld.ra8_rsip_rsa_1024, &digest, digest.len, &sig);
    _ = hal.abi.ra8_rsip_rsa_sign(&key, rsip_fld.ra8_rsip_rsa_2048, &digest, digest.len, &sig);
    _ = hal.abi.ra8_rsip_rsa_sign(&key, rsip_fld.ra8_rsip_rsa_3072, &digest, digest.len, &sig);
    _ = hal.abi.ra8_rsip_rsa_sign(&key, rsip_fld.ra8_rsip_rsa_4096, &digest, digest.len, &sig);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_sign(&key, 999, &digest, digest.len, &sig));
}

test "rsip rsa_verify MC/DC: 4-cond size selector" {
    try internalPrepRunning();
    var key: hal.rsip.Handle = .{};
    key.alg = @intCast(rsip_fld.ra8_rsip_sym_alg_aes128);
    const digest: [64]u8 = @splat(0);
    var sig: [t_rsa_key_bits / 8]u8 = @splat(0);
    _ = hal.abi.ra8_rsip_rsa_verify(&key, rsip_fld.ra8_rsip_rsa_1024, &digest, digest.len, &sig);
    _ = hal.abi.ra8_rsip_rsa_verify(&key, rsip_fld.ra8_rsip_rsa_2048, &digest, digest.len, &sig);
    _ = hal.abi.ra8_rsip_rsa_verify(&key, rsip_fld.ra8_rsip_rsa_3072, &digest, digest.len, &sig);
    _ = hal.abi.ra8_rsip_rsa_verify(&key, rsip_fld.ra8_rsip_rsa_4096, &digest, digest.len, &sig);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_verify(&key, 999, &digest, digest.len, &sig));
}

test "rsip kdf MC/DC: (HKDF256||HKDF384||HKDF512) && ikm==NULL" {
    try internalPrepRunning();
    const hmac_key: [32]u8 = @splat(0);
    var ikm: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, &hmac_key, hmac_key.len, &ikm));

    var out: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), internalKdfVec(rsip_fld.ra8_rsip_kdf_op_hkdf_sha256, null, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), internalKdfVec(rsip_fld.ra8_rsip_kdf_op_hkdf_sha384, null, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), internalKdfVec(rsip_fld.ra8_rsip_kdf_op_hkdf_sha512, null, &out));

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kdf_out).* = @intCast(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), internalKdfVec(rsip_fld.ra8_rsip_kdf_op_huk_label, null, &out));

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kdf_out).* = @intCast(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), internalKdfVec(rsip_fld.ra8_rsip_kdf_op_hkdf_sha256, &ikm, &out));
}
