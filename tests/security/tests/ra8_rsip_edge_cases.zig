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

const t_ct_under_block: usize = 15;
const t_out_over_block: usize = 17;
const t_out_block_cap: usize = 64;
const t_sig_over_cap: usize = 132;
const t_body_fill: u32 = 0xA5A50000;
const rsip_edge_trng_chunk: usize = 64;
const rsip_edge_trng_total: usize = 4096;
const rsip_edge_blob_bytes: usize = 64;

fn prepRunning() !void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
    const cfg = hal.rsip.Config{ .run_bist = true };
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_init(&cfg));
}

fn clearMboxError() void {
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_ret).* = 0;
}

fn armMboxError() void {
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_mbox_ret).* = 1;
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

test "rsip back-to-back key installs leave handle consistent" {
    try prepRunning();
    var k128: [16]u8 = @splat(0);
    k128[0] = 0x11;
    var k192: [24]u8 = @splat(0);
    k192[0] = 0x22;
    var k256: [32]u8 = @splat(0);
    k256[0] = 0x33;
    var h: hal.rsip.Handle = .{};

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&k128, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes128), h.alg);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_aes128), h.body_words);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes256_install_plain(&k256, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes256), h.alg);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_aes256), h.body_words);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes192_install_plain(&k192, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_oem_cmd_aes192), h.alg);
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_aes192), h.body_words);
}

test "rsip HMAC install rejects zero-length key" {
    try prepRunning();
    const key: [32]u8 = @splat(0);
    var h: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, &key, 0, &h));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_aes128, &key, key.len, &h));
}

test "rsip AES ECB/CBC reject non-block-multiple lengths" {
    try prepRunning();
    const key: [16]u8 = @splat(0);
    var h: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &h));

    const pt: [15]u8 = @splat(0);
    var ct: [t_ct_under_block]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&h, rsip_fld.ra8_rsip_aes_mode_ecb, rsip_fld.ra8_rsip_dir_encrypt, null, &pt, &ct, pt.len));
    const iv: [16]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&h, rsip_fld.ra8_rsip_aes_mode_cbc, rsip_fld.ra8_rsip_dir_encrypt, &iv, &pt, &ct, pt.len));
}

test "rsip AES-GCM null-arg matrix" {
    try prepRunning();
    const key: [16]u8 = @splat(0);
    var h: hal.rsip.Handle = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes128_install_plain(&key, &h));

    const iv: [12]u8 = @splat(0);
    const aad: [8]u8 = @splat(0);
    const pt: [16]u8 = @splat(0);
    var ct: [16]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_gcm(null, rsip_fld.ra8_rsip_dir_encrypt, &iv, &aad, aad.len, &pt, &ct, pt.len, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_gcm(&h, rsip_fld.ra8_rsip_dir_encrypt, null, &aad, aad.len, &pt, &ct, pt.len, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_gcm(&h, rsip_fld.ra8_rsip_dir_encrypt, &iv, &aad, aad.len, &pt, &ct, pt.len, null));
}

test "rsip clear_status rejects mask with bits outside ISR field" {
    try prepRunning();
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_clear_status(0x40000000));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_clear_status(0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_clear_status(rsip_fld.ra8_rsip_mask_isr_done));
}

test "rsip TRNG bulk read fails closed (no fake entropy)" {
    try prepRunning();
    var buf: [rsip_edge_trng_total]u8 = @splat(0);
    var off: usize = 0;
    while (off < rsip_edge_trng_total) : (off += rsip_edge_trng_chunk) {
        try testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), hal.abi.ra8_rsip_trng_read(@ptrCast(&buf[off]), rsip_edge_trng_chunk));
    }
    var nz: u32 = 0;
    for (buf) |b| {
        if (b != 0) nz += 1;
    }
    try testing.expectEqual(@as(u32, 0), nz);
}

test "rsip key install nulls and HMAC variants" {
    try prepRunning();
    const key32: [32]u8 = @splat(0);
    var h: hal.rsip.Handle = .{};

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes192_install_plain(null, &h));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes192_install_plain(&key32, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes256_install_plain(null, &h));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes256_install_plain(&key32, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20_install_plain(null, &h));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20_install_plain(&key32, null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, null, key32.len, &h));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, &key32, key32.len, null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha224, &key32, key32.len, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_hmac_sha224), h.body_words);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha384, &key32, key32.len, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_hmac_sha384), h.body_words);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha512, &key32, key32.len, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_hmac_sha512), h.body_words);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha512_224, &key32, key32.len, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_hmac_sha512), h.body_words);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac_install_plain(rsip_fld.ra8_rsip_oem_cmd_hmac_sha512_256, &key32, key32.len, &h));
    try testing.expectEqual(@as(u32, rsip_fld.ra8_rsip_handle_words_hmac_sha512), h.body_words);
}

test "rsip OEM install variants and HW error" {
    try prepRunning();
    const iv: [16]u8 = @splat(0);
    const blob: [64]u8 = @splat(0);
    var h: hal.rsip.Handle = .{};

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_aes128, &iv, &blob, blob.len, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_aes128, &iv, null, blob.len, &h));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_aes128_xts, &iv, &blob, blob.len, &h));

    armMboxError();
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), hal.abi.ra8_rsip_oem_install(rsip_fld.ra8_rsip_oem_cmd_aes128, &iv, &blob, blob.len, &h));
    clearMboxError();
}

test "rsip AES public error paths" {
    try prepRunning();
    var aes192 = makeHandle(rsip_fld.ra8_rsip_oem_cmd_aes192, rsip_fld.ra8_rsip_handle_words_aes192);
    var aes256 = makeHandle(rsip_fld.ra8_rsip_oem_cmd_aes256, rsip_fld.ra8_rsip_handle_words_aes256);
    var bad = makeHandle(rsip_fld.ra8_rsip_oem_cmd_chacha20, rsip_fld.ra8_rsip_handle_words_chacha20);
    const iv: [16]u8 = @splat(0);
    const in: [17]u8 = @splat(0);
    var out: [t_out_over_block]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_cipher(null, rsip_fld.ra8_rsip_aes_mode_ecb, rsip_fld.ra8_rsip_dir_encrypt, null, &in, &out, 16));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_cipher(&aes192, rsip_fld.ra8_rsip_aes_mode_ecb, rsip_fld.ra8_rsip_dir_encrypt, null, null, &out, 16));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_cipher(&aes192, rsip_fld.ra8_rsip_aes_mode_ecb, rsip_fld.ra8_rsip_dir_encrypt, null, &in, null, 16));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&bad, rsip_fld.ra8_rsip_aes_mode_ctr, rsip_fld.ra8_rsip_dir_encrypt, &iv, &in, &out, 5));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_cipher(&aes192, rsip_fld.ra8_rsip_aes_mode_cmac, rsip_fld.ra8_rsip_dir_encrypt, null, &in, &out, 5));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_cipher(&aes192, rsip_fld.ra8_rsip_aes_mode_ctr, rsip_fld.ra8_rsip_dir_decrypt, &iv, &in, &out, 17));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_cipher(&aes256, rsip_fld.ra8_rsip_aes_mode_gmac, rsip_fld.ra8_rsip_dir_encrypt, &iv, &in, &out, 5));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_gcm(&aes192, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, null, &out, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_gcm(&aes192, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &in, null, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_gcm(&bad, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &in, &out, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_gcm(&aes192, rsip_fld.ra8_rsip_dir_decrypt, &iv, null, 0, &in, &out, 16, &tag));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_ccm(null, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &in, &out, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_ccm(&aes192, rsip_fld.ra8_rsip_dir_encrypt, null, null, 0, &in, &out, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_ccm(&aes192, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, null, &out, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_ccm(&aes192, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &in, null, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_aes_ccm(&aes192, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &in, &out, 16, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_aes_ccm(&bad, rsip_fld.ra8_rsip_dir_encrypt, &iv, null, 0, &in, &out, 16, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_aes_ccm(&aes256, rsip_fld.ra8_rsip_dir_decrypt, &iv, &in, 5, &in, &out, 16, &tag));

    armMboxError();
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), hal.abi.ra8_rsip_aes_cipher(&aes192, rsip_fld.ra8_rsip_aes_mode_ctr, rsip_fld.ra8_rsip_dir_encrypt, &iv, &in, &out, 5));
    clearMboxError();
}

test "rsip ChaCha Poly hash HMAC error paths" {
    try prepRunning();
    var chacha = makeHandle(rsip_fld.ra8_rsip_oem_cmd_chacha20, rsip_fld.ra8_rsip_handle_words_chacha20);
    var aes = makeHandle(rsip_fld.ra8_rsip_oem_cmd_aes128, rsip_fld.ra8_rsip_handle_words_aes128);
    const nonce: [12]u8 = @splat(0);
    const msg = [5]u8{ 'h', 'e', 'l', 'l', 'o' };
    var out: [t_out_block_cap]u8 = @splat(0);
    var tag: [16]u8 = @splat(0);
    const otk: [32]u8 = @splat(0);
    const ptr_size: u32 = @sizeOf(*const u8);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20(null, rsip_fld.ra8_rsip_dir_encrypt, &nonce, 0, &msg, &out, ptr_size));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20(&chacha, rsip_fld.ra8_rsip_dir_encrypt, null, 0, &msg, &out, ptr_size));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20(&chacha, rsip_fld.ra8_rsip_dir_encrypt, &nonce, 0, null, &out, ptr_size));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20(&chacha, rsip_fld.ra8_rsip_dir_encrypt, &nonce, 0, &msg, null, ptr_size));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20_poly1305(null, rsip_fld.ra8_rsip_dir_encrypt, &nonce, null, 0, &msg, &out, 5, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20_poly1305(&chacha, rsip_fld.ra8_rsip_dir_encrypt, null, null, 0, &msg, &out, 5, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20_poly1305(&chacha, rsip_fld.ra8_rsip_dir_encrypt, &nonce, null, 0, null, &out, 5, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20_poly1305(&chacha, rsip_fld.ra8_rsip_dir_encrypt, &nonce, null, 0, &msg, null, 5, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_chacha20_poly1305(&chacha, rsip_fld.ra8_rsip_dir_encrypt, &nonce, null, 0, &msg, &out, 5, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_chacha20_poly1305(&aes, rsip_fld.ra8_rsip_dir_encrypt, &nonce, null, 0, &msg, &out, 5, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_chacha20_poly1305(&chacha, rsip_fld.ra8_rsip_dir_decrypt, &nonce, null, 0, &msg, &out, 5, &tag));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_poly1305(&otk, &msg, 5, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_poly1305(&otk, null, 1, &tag));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_poly1305(&otk, null, 0, &tag));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha256, null, 1, &out, 32));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_hash(0xFFFF, &msg, 5, &out, 32));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha224, null, 0, &out, 28));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha384, &msg, 5, &out, 48));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha512_224, &msg, 5, &out, 28));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha512_256, &msg, 5, &out, 32));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha3_224, &msg, 5, &out, 28));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha3_384, &msg, 5, &out, 48));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_sha3_512, &msg, 5, &out, 64));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hash(rsip_fld.ra8_rsip_hash_shake256, &msg, 5, &out, 5));
}

test "rsip HMAC public variants" {
    try prepRunning();
    const msg = [4]u8{ 't', 'e', 's', 't' };
    var mac: [t_out_block_cap]u8 = @splat(0);
    var h224 = makeHandle(rsip_fld.ra8_rsip_oem_cmd_hmac_sha224, rsip_fld.ra8_rsip_handle_words_hmac_sha224);
    var h384 = makeHandle(rsip_fld.ra8_rsip_oem_cmd_hmac_sha384, rsip_fld.ra8_rsip_handle_words_hmac_sha384);
    var h512 = makeHandle(rsip_fld.ra8_rsip_oem_cmd_hmac_sha512, rsip_fld.ra8_rsip_handle_words_hmac_sha512);
    var h512_224 = makeHandle(rsip_fld.ra8_rsip_oem_cmd_hmac_sha512_224, rsip_fld.ra8_rsip_handle_words_hmac_sha512);
    var h512_256 = makeHandle(rsip_fld.ra8_rsip_oem_cmd_hmac_sha512_256, rsip_fld.ra8_rsip_handle_words_hmac_sha512);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac(null, &msg, msg.len, &mac, mac.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac(&h224, &msg, msg.len, null, mac.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_hmac(&h224, null, 1, &mac, mac.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac(&h224, null, 0, &mac, mac.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac(&h384, &msg, msg.len, &mac, mac.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac(&h512, &msg, msg.len, &mac, mac.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac(&h512_224, &msg, msg.len, &mac, mac.len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_hmac(&h512_256, &msg, msg.len, &mac, mac.len));
}

test "rsip asymmetric and KDF error paths" {
    try prepRunning();
    var rsa = makeHandle(rsip_fld.ra8_rsip_oem_cmd_rsa2048_priv, rsip_fld.ra8_rsip_handle_words_rsa2048_priv);
    var ecc = makeHandle(rsip_fld.ra8_rsip_oem_cmd_ecc_secp256r1_priv, rsip_fld.ra8_rsip_handle_words_ecc256_priv);
    var ikm = makeHandle(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256, rsip_fld.ra8_rsip_handle_words_hmac_sha256);
    const digest: [33]u8 = @splat(0);
    var sig: [t_sig_over_cap]u8 = @splat(0);
    const point: [66]u8 = @splat(0);
    var blob: [rsip_edge_blob_bytes]u8 = @splat(0);
    const iv: [16]u8 = @splat(0);
    var out: hal.rsip.Handle = .{};

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_sign(null, rsip_fld.ra8_rsip_rsa_2048, &digest, 32, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_sign(&rsa, rsip_fld.ra8_rsip_rsa_2048, null, 32, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_sign(&rsa, rsip_fld.ra8_rsip_rsa_2048, &digest, 32, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_verify(null, rsip_fld.ra8_rsip_rsa_2048, &digest, 32, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_verify(&rsa, rsip_fld.ra8_rsip_rsa_2048, null, 32, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_rsa_verify(&rsa, rsip_fld.ra8_rsip_rsa_2048, &digest, 32, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_rsa_sign(&rsa, rsip_fld.ra8_rsip_rsa_1024, &digest, 5, &sig));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdsa_sign(null, rsip_fld.ra8_rsip_curve_secp192r1, &digest, 5, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_secp192r1, null, 5, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_secp192r1, &digest, 5, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_ecdsa_sign(&ecc, 99, &digest, 5, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_secp192r1, &digest, 5, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_secp224r1, &digest, 5, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_brain384r1, &digest, 5, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_brain512r1, &digest, 5, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdsa_sign(&ecc, rsip_fld.ra8_rsip_curve_secp521r1, &digest, 5, &sig));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdsa_verify(null, rsip_fld.ra8_rsip_curve_secp256r1, &digest, 32, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdsa_verify(&ecc, rsip_fld.ra8_rsip_curve_secp256r1, null, 32, &sig));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdsa_verify(&ecc, rsip_fld.ra8_rsip_curve_secp256r1, &digest, 32, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_ecdsa_verify(&ecc, 99, &digest, 32, &sig));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdh_compute(null, rsip_fld.ra8_rsip_curve_secp256r1, &point, &point, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdh_compute(&ecc, rsip_fld.ra8_rsip_curve_secp256r1, null, &point, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdh_compute(&ecc, rsip_fld.ra8_rsip_curve_secp256r1, &point, null, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_ecdh_compute(&ecc, rsip_fld.ra8_rsip_curve_secp256r1, &point, &point, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_ecdh_compute(&ecc, 99, &point, &point, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_ecdh_compute(&ecc, rsip_fld.ra8_rsip_curve_secp256k1, &point, &point, &out));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_wrap(null, &iv, &ecc, &blob));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_wrap(&ikm, null, &ecc, &blob));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_wrap(&ikm, &iv, null, &blob));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_wrap(&ikm, &iv, &ecc, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_unwrap(null, &iv, &blob, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_unwrap(&ikm, null, &blob, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_unwrap(&ikm, &iv, null, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_unwrap(&ikm, &iv, &blob, null));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_huk_label, null, null, 1, null, 0, 32, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_huk_label, null, null, 0, null, 1, 32, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_hkdf_sha384, null, null, 0, null, 0, 32, &out));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_uid_label, null, null, 0, null, 0, 32, null));

    const label = [5]u8{ 'l', 'a', 'b', 'e', 'l' };
    const salt = [3]u8{ 's', 'a', 'l' };
    rsip_fld.ra8_rsip_reg32(rsip_off.ra8_rsip_off_kdf_out).* = @intCast(rsip_fld.ra8_rsip_oem_cmd_hmac_sha256);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_kdf(rsip_fld.ra8_rsip_kdf_op_hkdf_sha512, &ikm, &label, label.len, &salt, salt.len, 32, &out));
}
