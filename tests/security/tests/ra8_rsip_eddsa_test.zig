// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_test_compat");

const k_t_sig_cap: usize = 132;
const k_t_body_fill: u32 = 0xB5B50000;
const k_eddsa_test_msg_bytes: usize = 32;
const k_eddsa_test_sig_bytes: usize = 64;
const k_eddsa_test_sentinel: u32 = 0xEEEEEEEE;
const k_rsa_test_modulus_bytes: usize = 256;
const k_rsa_test_pt_bytes: usize = 16;
const k_rsa_test_bad_size: u32 = 777;
const k_rsa_test_bad_pad: u32 = 99;
const k_rsa_test_oversize_pt: u32 = 300;

fn prepRunning() !void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
    const cfg = c.ra8_rsip_config_t{ .run_bist = true };
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_init(&cfg));
}

fn makeHandle(alg: c.ra8_rsip_oem_cmd_t, words: u32) c.ra8_rsip_key_handle_t {
    var h = std.mem.zeroes(c.ra8_rsip_key_handle_t);
    h.alg = @intCast(alg);
    h.body_words = words;
    for (0..words) |i| {
        h.body[i] = k_t_body_fill | @as(u32, @intCast(i));
    }
    return h;
}

test "rsip eddsa sign selects eddsa opcode" {
    try prepRunning();
    var key = makeHandle(c.k_ra8_rsip_oem_cmd_ecc_ed25519_priv, c.k_ra8_rsip_handle_words_ecc256_priv);
    const msg: [k_eddsa_test_msg_bytes]u8 = @splat(0);
    var sig: [k_eddsa_test_sig_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_eddsa_sign(&key, &msg, msg.len, &sig));
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_eddsa_sign), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_eddsa_sign), c.ra8_rsip_reg32(c.k_ra8_rsip_off_mbox_op).*);
    try testing.expect(c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).* != @as(u32, c.k_ra8_rsip_asym_op_ecdsa_sign));
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_curve_ed25519), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_curve).*);
}

test "rsip eddsa verify selects eddsa opcode" {
    try prepRunning();
    var key = makeHandle(c.k_ra8_rsip_oem_cmd_ecc_ed25519_priv, c.k_ra8_rsip_handle_words_ecc256_priv);
    const msg: [k_eddsa_test_msg_bytes]u8 = @splat(0);
    const sig: [k_eddsa_test_sig_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_eddsa_verify(&key, &msg, msg.len, &sig));
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_eddsa_verify), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_eddsa_verify), c.ra8_rsip_reg32(c.k_ra8_rsip_off_mbox_op).*);
    try testing.expect(c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).* != @as(u32, c.k_ra8_rsip_asym_op_ecdsa_verify));
}

test "rsip eddsa null and alg matrix" {
    try prepRunning();
    var key = makeHandle(c.k_ra8_rsip_oem_cmd_ecc_ed25519_priv, c.k_ra8_rsip_handle_words_ecc256_priv);
    var wrong_alg = makeHandle(c.k_ra8_rsip_oem_cmd_ecc_secp256r1_priv, c.k_ra8_rsip_handle_words_ecc256_priv);
    const msg: [k_eddsa_test_msg_bytes]u8 = @splat(0);
    var sig: [k_eddsa_test_sig_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_eddsa_sign(null, &msg, msg.len, &sig));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_eddsa_sign(&key, &msg, msg.len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_eddsa_verify(null, &msg, msg.len, &sig));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_eddsa_verify(&key, &msg, msg.len, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_eddsa_sign(&key, null, msg.len, &sig));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_eddsa_verify(&key, null, msg.len, &sig));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_eddsa_sign(&key, null, 0, &sig));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_eddsa_verify(&key, null, 0, &sig));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_eddsa_sign(&wrong_alg, &msg, msg.len, &sig));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_eddsa_verify(&wrong_alg, &msg, msg.len, &sig));
}

test "rsip ecdsa rejects ed25519" {
    try prepRunning();
    var ecc = makeHandle(c.k_ra8_rsip_oem_cmd_ecc_secp256r1_priv, c.k_ra8_rsip_handle_words_ecc256_priv);
    const digest: [k_eddsa_test_msg_bytes]u8 = @splat(0);
    var sig: [k_t_sig_cap]u8 = @splat(0);

    c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).* = k_eddsa_test_sentinel;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_ecdsa_sign(&ecc, c.k_ra8_rsip_curve_ed25519, &digest, digest.len, &sig));
    try testing.expectEqual(k_eddsa_test_sentinel, c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).*);

    c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).* = k_eddsa_test_sentinel;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_ecdsa_verify(&ecc, c.k_ra8_rsip_curve_ed25519, &digest, digest.len, &sig));
    try testing.expectEqual(k_eddsa_test_sentinel, c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).*);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_ecdsa_sign(&ecc, c.k_ra8_rsip_curve_secp256r1, &digest, digest.len, &sig));
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_ecdsa_sign), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).*);
}

test "rsip rsa encrypt reaches opcode" {
    try prepRunning();
    var key = makeHandle(c.k_ra8_rsip_oem_cmd_rsa2048_priv, c.k_ra8_rsip_handle_words_rsa2048_priv);
    const pt: [k_rsa_test_pt_bytes]u8 = @splat(0);
    var ct: [k_rsa_test_modulus_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_rsa_encrypt(null, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &pt, pt.len, &ct));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_rsa_encrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, null, pt.len, &ct));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_rsa_encrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &pt, pt.len, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_rsa_encrypt(&key, k_rsa_test_bad_size, c.k_ra8_rsip_rsa_pad_oaep, &pt, pt.len, &ct));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_rsa_encrypt(&key, c.k_ra8_rsip_rsa_2048, k_rsa_test_bad_pad, &pt, pt.len, &ct));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_rsa_encrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &pt, 0, &ct));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_rsa_encrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &pt, k_rsa_test_oversize_pt, &ct));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_rsa_encrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &pt, pt.len, &ct));
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_rsa_encrypt), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_rsa_encrypt), c.ra8_rsip_reg32(c.k_ra8_rsip_off_mbox_op).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_rsa_pad_oaep), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_arg).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_rsa_2048), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_rsa_size).*);
}

test "rsip rsa decrypt reaches opcode" {
    try prepRunning();
    var key = makeHandle(c.k_ra8_rsip_oem_cmd_rsa2048_priv, c.k_ra8_rsip_handle_words_rsa2048_priv);
    const ct: [k_rsa_test_modulus_bytes]u8 = @splat(0);
    var pt: [k_rsa_test_modulus_bytes]u8 = @splat(0);
    var rlen: u32 = 0;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_rsa_decrypt(null, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_rsa_decrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, null, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_rsa_decrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &ct, null, pt.len, &rlen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rsip_rsa_decrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, null));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_rsa_decrypt(&key, k_rsa_test_bad_size, c.k_ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_rsa_decrypt(&key, c.k_ra8_rsip_rsa_2048, k_rsa_test_bad_pad, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_rsip_rsa_decrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &ct, &pt, 1, &rlen));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rsip_rsa_decrypt(&key, c.k_ra8_rsip_rsa_2048, c.k_ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_rsa_decrypt), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_asym_op_rsa_decrypt), c.ra8_rsip_reg32(c.k_ra8_rsip_off_mbox_op).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_rsa_2048), c.ra8_rsip_reg32(c.k_ra8_rsip_off_asym_rsa_size).*);
    try testing.expectEqual(@as(u32, c.k_ra8_rsip_rsa_pad_oaep), rlen);
}
