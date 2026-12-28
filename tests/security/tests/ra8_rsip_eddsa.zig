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

const t_sig_cap: usize = 132;
const t_body_fill: u32 = 0xB5B50000;
const eddsa_test_msg_bytes: usize = 32;
const eddsa_test_sig_bytes: usize = 64;
const eddsa_test_sentinel: u32 = 0xEEEEEEEE;
const rsa_test_modulus_bytes: usize = 256;
const rsa_test_pt_bytes: usize = 16;
const rsa_test_bad_size: u32 = 777;
const rsa_test_bad_pad: u32 = 99;
const rsa_test_oversize_pt: u32 = 300;

fn prepRunning() !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
}

fn makeHandle(alg: rsip_fld.Ra8RsipOemCmd, words: u32) hal.rsip.Handle {
    var h: hal.rsip.Handle = .{};
    h.alg = @intCast(alg);
    h.body_words = words;
    for (0..words) |i| {
        h.body[i] = t_body_fill | @as(u32, @intCast(i));
    }
    return h;
}

test "rsip eddsa sign selects eddsa opcode" {
    try prepRunning();
    var key = makeHandle(rsip_fld.ra8_rsip_oem_cmd_ecc_ed25519_priv, rsip_fld.ra8_rsip_handle_words_ecc256_priv);
    const msg: [eddsa_test_msg_bytes]u8 = @splat(0);
    var sig: [eddsa_test_sig_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_eddsa_sign(&key, &msg, msg.len, &sig));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_eddsa_sign), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_eddsa_sign), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_op).*);
    try testing.expect(rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).* != @as(u32, rsip_fld.ra8_rsip_asym_op_ecdsa_sign));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_curve_ed25519), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_curve).*);
}

test "rsip eddsa verify selects eddsa opcode" {
    try prepRunning();
    var key = makeHandle(rsip_fld.ra8_rsip_oem_cmd_ecc_ed25519_priv, rsip_fld.ra8_rsip_handle_words_ecc256_priv);
    const msg: [eddsa_test_msg_bytes]u8 = @splat(0);
    const sig: [eddsa_test_sig_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_eddsa_verify(&key, &msg, msg.len, &sig));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_eddsa_verify), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_eddsa_verify), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_op).*);
    try testing.expect(rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).* != @as(u32, rsip_fld.ra8_rsip_asym_op_ecdsa_verify));
}

test "rsip eddsa null and alg matrix" {
    try prepRunning();
    var key = makeHandle(rsip_fld.ra8_rsip_oem_cmd_ecc_ed25519_priv, rsip_fld.ra8_rsip_handle_words_ecc256_priv);
    var wrong_alg = makeHandle(rsip_fld.ra8_rsip_oem_cmd_ecc_secp256r1_priv, rsip_fld.ra8_rsip_handle_words_ecc256_priv);
    const msg: [eddsa_test_msg_bytes]u8 = @splat(0);
    var sig: [eddsa_test_sig_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_eddsa_sign(null, &msg, msg.len, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_eddsa_sign(&key, &msg, msg.len, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_eddsa_verify(null, &msg, msg.len, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_eddsa_verify(&key, &msg, msg.len, null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_eddsa_sign(&key, null, msg.len, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_eddsa_verify(&key, null, msg.len, &sig));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_eddsa_sign(&key, null, 0, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_eddsa_verify(&key, null, 0, &sig));

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_eddsa_sign(&wrong_alg, &msg, msg.len, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_eddsa_verify(&wrong_alg, &msg, msg.len, &sig));
}

test "rsip ecdsa rejects ed25519" {
    try prepRunning();
    var ecc = makeHandle(rsip_fld.ra8_rsip_oem_cmd_ecc_secp256r1_priv, rsip_fld.ra8_rsip_handle_words_ecc256_priv);
    const digest: [eddsa_test_msg_bytes]u8 = @splat(0);
    var sig: [t_sig_cap]u8 = @splat(0);

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).* = eddsa_test_sentinel;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_ed25519, &digest, digest.len, &sig));
    try testing.expectEqual(eddsa_test_sentinel, rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).*);

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).* = eddsa_test_sentinel;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_ecdsa_verify(&ecc, rsip_fld.ra8_rsip_curve_ed25519, &digest, digest.len, &sig));
    try testing.expectEqual(eddsa_test_sentinel, rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).*);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_secp256r1, &digest, digest.len, &sig));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_ecdsa_sign), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).*);
}

test "rsip rsa encrypt reaches opcode" {
    try prepRunning();
    var key = makeHandle(rsip_fld.ra8_rsip_oem_cmd_rsa2048_priv, rsip_fld.ra8_rsip_handle_words_rsa2048_priv);
    const pt: [rsa_test_pt_bytes]u8 = @splat(0);
    var ct: [rsa_test_modulus_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_encrypt(null, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &pt, pt.len, &ct));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_encrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, null, pt.len, &ct));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_encrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &pt, pt.len, null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_encrypt(&key, rsa_test_bad_size, rsip_fld.ra8_rsip_rsa_pad_oaep, &pt, pt.len, &ct));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_encrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsa_test_bad_pad, &pt, pt.len, &ct));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_encrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &pt, 0, &ct));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_encrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &pt, rsa_test_oversize_pt, &ct));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_rsa_encrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &pt, pt.len, &ct));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_rsa_encrypt), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_rsa_encrypt), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_op).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_rsa_pad_oaep), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_arg).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_rsa_2048), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_rsa_size).*);
}

test "rsip rsa decrypt reaches opcode" {
    try prepRunning();
    var key = makeHandle(rsip_fld.ra8_rsip_oem_cmd_rsa2048_priv, rsip_fld.ra8_rsip_handle_words_rsa2048_priv);
    const ct: [rsa_test_modulus_bytes]u8 = @splat(0);
    var pt: [rsa_test_modulus_bytes]u8 = @splat(0);
    var rlen: u32 = 0;

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_decrypt(null, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_decrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, null, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_decrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &ct, null, pt.len, &rlen));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_decrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_decrypt(&key, rsa_test_bad_size, rsip_fld.ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_decrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsa_test_bad_pad, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_rsa_decrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &ct, &pt, 1, &rlen));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_rsa_decrypt(&key, rsip_fld.ra8_rsip_rsa_2048, rsip_fld.ra8_rsip_rsa_pad_oaep, &ct, &pt, pt.len, &rlen));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_rsa_decrypt), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_ctrl).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_asym_op_rsa_decrypt), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_op).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_rsa_2048), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_asym_rsa_size).*);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_rsa_pad_oaep), rlen);
}
