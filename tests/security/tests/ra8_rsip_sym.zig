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

const t_sha512_len: usize = 64;
const t_shake_short: usize = 20;
const t_aead_iv_len: usize = 12;
const t_ct_too_small: usize = 5;
const t_data_out0: u32 = 0xDEADBEEF;
const t_data_out1: u32 = 0x11223344;
const t_data_out2: u32 = 0x55667788;
const t_data_out3: u32 = 0x99AABBCC;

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

fn internalCipherVec(key: *const hal.rsip.Handle, mode: rsip_fld.Ra8RsipAesMode, iv: ?[*]const u8, len: u32) fw_err.Err {
    const pt: [16]u8 = @splat(0);
    var ct: [16]u8 = @splat(0);
    return hal.abi.ra8_rsip_aes_cipher(key, mode, rsip_fld.ra8_rsip_dir_encrypt, iv, &pt, &ct, len);
}

test "rsip aes128 install plain" {
    try internalPrepRunning();
    const key = [16]u8{ 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF };
    var out: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &out));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes128), out.alg);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_aes128), out.body_words);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes128_install_plain(null, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes128_install_plain(&key, null));
}

test "rsip aes192/256 install plain" {
    try internalPrepRunning();
    const k192: [24]u8 = @splat(0);
    const k256: [32]u8 = @splat(0);
    var out: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes192_install_plain(&k192, &out));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes192), out.alg);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes256_install_plain(&k256, &out));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes256), out.alg);
}

test "rsip chacha20 + hmac install plain" {
    try internalPrepRunning();
    const key: [32]u8 = @splat(0);
    var out: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_chacha20_install_plain(&key, &out));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_chacha20), out.alg);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, &key, key.len, &out));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_hmac_sha256), out.alg);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_aes128, &key, key.len, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, &key, 0, &out));
}

test "rsip oem install" {
    try internalPrepRunning();
    const iv: [16]u8 = @splat(0);
    const blob: [32]u8 = @splat(0);
    var out: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_aes256, &iv, &blob, blob.len, &out));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes256), out.alg);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_invalid, &iv, &blob, blob.len, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_aes256, &iv, &blob, 0, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_aes256, null, &blob, blob.len, &out));
}

test "rsip aes128 ecb cipher" {
    try internalPrepRunning();
    const key: [16]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &handle));

    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_data_out0).* = t_data_out0;
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_data_out1).* = t_data_out1;
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_data_out2).* = t_data_out2;
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_data_out3).* = t_data_out3;

    const pt: [16]u8 = @splat(0);
    var ct: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_cipher(&handle, rsip_fld.ra8_rsip_aes_mode_ecb, rsip_fld.ra8_rsip_dir_encrypt, null, &pt, &ct, pt.len));
    try testing.expectEqual(@as(u8, 0xEF), ct[0]);
    try testing.expectEqual(@as(u8, 0xBE), ct[1]);

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&handle, rsip_fld.ra8_rsip_aes_mode_gcm, rsip_fld.ra8_rsip_dir_encrypt, null, &pt, &ct, pt.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&handle, rsip_fld.ra8_rsip_aes_mode_cbc, rsip_fld.ra8_rsip_dir_encrypt, null, &pt, &ct, 5));
}

test "rsip aes cipher DONE timeout" {
    try internalPrepRunning();
    const key: [16]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &handle));

    const isr = rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_isr);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), mocks.ra8_fake_mmio_fail_wait(isr));
    const pt: [16]u8 = @splat(0);
    var ct: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_timeout), hal.abi.ra8_rsip_aes_cipher(&handle, rsip_fld.ra8_rsip_aes_mode_ecb, rsip_fld.ra8_rsip_dir_encrypt, null, &pt, &ct, pt.len));
    mocks.ra8_fake_mmio_reset();
}

test "rsip aes128 ctr cipher" {
    try internalPrepRunning();
    const key: [16]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &handle));

    const pt = [5]u8{ 'h', 'e', 'l', 'l', 'o' };
    const iv: [16]u8 = @splat(0);
    var ct: [t_ct_too_small]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_cipher(&handle, rsip_fld.ra8_rsip_aes_mode_ctr, rsip_fld.ra8_rsip_dir_encrypt, &iv, &pt, &ct, pt.len));
}

test "rsip aes gcm" {
    try internalPrepRunning();
    const key: [16]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &handle));

    const iv: [t_aead_iv_len]u8 = @splat(0);
    const aad = [8]u8{ 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h' };
    const pt: [16]u8 = @splat(0);
    var ct: [16]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_sym_iv3).* = t_data_out3;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_gcm(&handle, rsip_fld.ra8_rsip_dir_encrypt, &iv, &aad, aad.len, &pt, &ct, pt.len, &tag));
    try testing.expectEqual(@as(u32, 0), rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_sym_iv3).*);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_gcm(null, rsip_fld.ra8_rsip_dir_encrypt, &iv, &aad, aad.len, &pt, &ct, pt.len, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_gcm(&handle, rsip_fld.ra8_rsip_dir_encrypt, null, &aad, aad.len, &pt, &ct, pt.len, &tag));
}

test "rsip aes ccm" {
    try internalPrepRunning();
    const key: [16]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &handle));

    const iv: [12]u8 = @splat(0);
    const pt: [16]u8 = @splat(0);
    var ct: [16]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_ccm(&handle, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &pt, &ct, pt.len, &tag));
}

test "rsip chacha20 stream" {
    try internalPrepRunning();
    const key: [32]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_chacha20_install_plain(&key, &handle));

    const nonce: [12]u8 = @splat(0);
    const pt = [8]u8{ 'a', 'b', 'c', 'd', 'e', 'f', 'g', 'h' };
    var ct: [8]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_chacha20(&handle, rsip_fld.ra8_rsip_dir_encrypt, &nonce, 0, &pt, &ct, pt.len));

    var bad = handle;
    bad.alg = @intCast(rsip_fld.ra8_rsip_oem_cmd_aes128);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_chacha20(&bad, rsip_fld.ra8_rsip_dir_encrypt, &nonce, 0, &pt, &ct, pt.len));
}

test "rsip chacha20-poly1305 + poly1305" {
    try internalPrepRunning();
    const key: [32]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_chacha20_install_plain(&key, &handle));

    const nonce: [12]u8 = @splat(0);
    const aad = [4]u8{ 0xDE, 0xAD, 0xBE, 0xEF };
    const pt: [8]u8 = @splat(0);
    var ct: [8]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_chacha20_poly1305(&handle, rsip_fld.ra8_rsip_dir_encrypt, &nonce, &aad, aad.len, &pt, &ct, pt.len, &tag));

    const one_time: [32]u8 = @splat(0);
    var mac: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_poly1305(&one_time, &pt, pt.len, &mac));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_poly1305(null, &pt, pt.len, &mac));
}

test "rsip hash family" {
    try internalPrepRunning();
    const msg = [3]u8{ 'a', 'b', 'c' };
    var d_512: [t_sha512_len]u8 = @splat(0);
    var d_3_256: [32]u8 = @splat(0);
    var d_shake: [t_shake_short]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha512, &msg, msg.len, &d_512, d_512.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha3_256, &msg, msg.len, &d_3_256, d_3_256.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_shake128, &msg, msg.len, &d_shake, d_shake.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha512, &msg, msg.len, &d_3_256, d_3_256.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, &msg, msg.len, null, 32));
}

test "rsip hash done timeout" {
    try internalPrepRunning();
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), mocks.ra8_fake_mmio_fail_wait(rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_hash_status)));
    const msg = [3]u8{ 'a', 'b', 'c' };
    var d: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_timeout), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, &msg, msg.len, &d, d.len));
    try testing.expectEqual(@as(u8, 0x00), d[0]);
}

test "rsip hmac" {
    try internalPrepRunning();
    const key: [32]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, &key, key.len, &handle));

    const msg = [5]u8{ 'h', 'e', 'l', 'l', 'o' };
    var mac: [32]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac(&handle, &msg, msg.len, &mac, mac.len));

    var too_small: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hmac(&handle, &msg, msg.len, &too_small, too_small.len));

    handle.alg = @intCast(rsip_fld.ra8_rsip_oem_cmd_aes128);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hmac(&handle, &msg, msg.len, &mac, mac.len));
}

test "rsip aes_cipher MC/DC: mode==GCM || mode==CCM" {
    try internalPrepRunning();
    var key: hal.rsip.Handle = .{};
    key.alg = @intCast(rsip_fld.ra8_rsip_sym_alg_aes128);
    key.body_words = 4;
    const in: [16]u8 = @splat(0);
    var out: [16]u8 = @splat(0);
    const iv: [16]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&key, rsip_fld.ra8_rsip_aes_mode_gcm, rsip_fld.ra8_rsip_dir_encrypt, &iv, &in, &out, 16));
    _ = hal.abi.ra8_rsip_aes_cipher(&key, rsip_fld.ra8_rsip_aes_mode_ecb, rsip_fld.ra8_rsip_dir_encrypt, &iv, &in, &out, 16);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&key, rsip_fld.ra8_rsip_aes_mode_ccm, rsip_fld.ra8_rsip_dir_encrypt, &iv, &in, &out, 16));
}

test "rsip poly1305 MC/DC: msg==null && msg_len!=0" {
    try internalPrepRunning();
    const otk: [32]u8 = @splat(0);
    const msg: [8]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);
    _ = hal.abi.ra8_rsip_poly1305(&otk, &msg, 8, &tag);
    _ = hal.abi.ra8_rsip_poly1305(&otk, null, 0, &tag);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_poly1305(&otk, null, 8, &tag));
}

test "rsip hash_validate MC/DC: shake bypass + short digest" {
    try internalPrepRunning();
    const msg: [8]u8 = @splat(0);
    var d_full: [t_sha512_len]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, &msg, msg.len, &d_full, 32));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_shake128, &msg, msg.len, &d_full, 16));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_shake256, &msg, msg.len, &d_full, 16));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, &msg, msg.len, &d_full, 8));
}

test "rsip hash_validate MC/DC: msg==NULL && msg_len!=0" {
    try internalPrepRunning();
    var digest: [32]u8 = @splat(0);
    const msg: [8]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, &msg, msg.len, &digest, 32));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, null, 0, &digest, 32));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, null, 8, &digest, 32));
}

test "rsip aead_pull_tag MC/DC: aad!=NULL && aad_len>0" {
    try internalPrepRunning();
    const kbytes: [16]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&kbytes, &handle));

    const pt: [16]u8 = @splat(0);
    const iv: [12]u8 = @splat(0);
    const aad = [8]u8{ 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00, 0x11 };
    var ct: [16]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_gcm(&handle, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &pt, &ct, pt.len, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_gcm(&handle, rsip_fld.ra8_rsip_dir_encrypt, &iv, &aad, 0, &pt, &ct, pt.len, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_gcm(&handle, rsip_fld.ra8_rsip_dir_encrypt, &iv, &aad, aad.len, &pt, &ct, pt.len, &tag));
}

test "rsip aes_cipher MC/DC: (ECB||CBC||CMAC) && len%16!=0" {
    try internalPrepRunning();
    const kbytes: [16]u8 = @splat(0);
    var handle: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&kbytes, &handle));

    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), internalCipherVec(&handle, rsip_fld.ra8_rsip_aes_mode_ecb, null, 5));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), internalCipherVec(&handle, rsip_fld.ra8_rsip_aes_mode_cbc, null, 5));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), internalCipherVec(&handle, rsip_fld.ra8_rsip_aes_mode_cmac, null, 5));

    const iv: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), internalCipherVec(&handle, rsip_fld.ra8_rsip_aes_mode_ctr, &iv, 5));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), internalCipherVec(&handle, rsip_fld.ra8_rsip_aes_mode_ecb, null, 16));
}
