// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_api");

const k_t_golden_body_len: usize = 64;
const k_t_multi_body_len: usize = 256;
const k_t_img_version: u32 = 11;
const k_t_key_id: u32 = 7;
const k_t_bad_magic: u32 = 0xDEADBEEF;
const k_t_bad_version: u32 = 2;
const k_t_unknown_flags: u32 = 0x00000003;
const k_t_tamper_body_idx: usize = 17;
const k_t_half_body_len: u32 = 32;

const k_t_zero: u8 = 0x00;
const k_t_bit_flip: u8 = 0x01;
const k_t_sentinel: u8 = 0xA5;
const k_t_octet_bits: u5 = 8;
const k_t_bad_point_tag: u8 = 0x02;
const k_t_last_scalar_idx: usize = 31;
const k_t_last_pubkey_idx: usize = 64;
const k_t_last_iv_idx: usize = 15;
const k_t_last_mac_idx: usize = 31;
const k_t_multi_stride: usize = 41;
const k_t_multi_bias: usize = 9;
const k_t_plain_stride: usize = 13;
const k_t_plain_bias: usize = 5;
const k_t_unaligned_off: usize = 1;
const k_t_overlap_off: usize = 16;

const k_golden_d_dev = [c.k_ra8_dfu_enc_privkey_bytes]u8{
    0x3B, 0x11, 0x42, 0x55, 0x7A, 0x89, 0x01, 0xCE, 0x44, 0x22, 0x99,
    0x10, 0xAB, 0xCD, 0xEF, 0x01, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC,
    0xDE, 0xF0, 0xFE, 0xDC, 0xBA, 0x98, 0x76, 0x54, 0x32, 0x10,
};

const k_golden_fp = [c.k_ra8_dfu_enc_fingerprint_bytes]u8{
    0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB,
};

const k_golden_envelope = [c.k_ra8_dfu_enc_envelope_bytes]u8{
    0x4E, 0x45, 0x38, 0x52, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00,
    0x04, 0x60, 0xFE, 0xD4, 0xBA, 0x25, 0x5A, 0x9D, 0x31, 0xC9, 0x61, 0xEB, 0x74, 0xC6, 0x35, 0x6D,
    0x68, 0xC0, 0x49, 0xB8, 0x92, 0x3B, 0x61, 0xFA, 0x6C, 0xE6, 0x69, 0x62, 0x2E, 0x60, 0xF2, 0x9F,
    0xB6, 0x79, 0x03, 0xFE, 0x10, 0x08, 0xB8, 0xBC, 0x99, 0xA4, 0x1A, 0xE9, 0xE9, 0x56, 0x28, 0xBC,
    0x64, 0xF2, 0xF1, 0xB2, 0x0C, 0x2D, 0x7E, 0x9F, 0x51, 0x77, 0xA3, 0xC2, 0x94, 0xD4, 0x46, 0x22,
    0x99, 0x00, 0x00, 0x00, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0xA6, 0xA7, 0xA8, 0xA9, 0xAA, 0xAB,
    0x00, 0x00, 0x00, 0x00, 0xA6, 0x20, 0x81, 0x34, 0x89, 0x6B, 0x18, 0x29, 0x31, 0x78, 0xFE, 0x3B,
    0x63, 0x5D, 0xF4, 0x00, 0x67, 0x05, 0xD1, 0x24, 0x05, 0xB3, 0x1A, 0x7C, 0x8D, 0x5D, 0x3F, 0x7D,
    0x9D, 0xC9, 0x61, 0x89, 0xC1, 0x89, 0xE9, 0x3B, 0x0C, 0xF4, 0x3F, 0x13, 0xE0, 0xD3, 0x4F, 0xE6,
    0x37, 0xDB, 0xFE, 0xF8,
};

const k_golden_plaintext = [k_t_golden_body_len]u8{
    0x05, 0x10, 0x1B, 0x26, 0x31, 0x3C, 0x47, 0x52, 0x5D, 0x68, 0x73, 0x7E, 0x89,
    0x94, 0x9F, 0xAA, 0xB5, 0xC0, 0xCB, 0xD6, 0xE1, 0xEC, 0xF7, 0x02, 0x0D, 0x18,
    0x23, 0x2E, 0x39, 0x44, 0x4F, 0x5A, 0x65, 0x70, 0x7B, 0x86, 0x91, 0x9C, 0xA7,
    0xB2, 0xBD, 0xC8, 0xD3, 0xDE, 0xE9, 0xF4, 0xFF, 0x0A, 0x15, 0x20, 0x2B, 0x36,
    0x41, 0x4C, 0x57, 0x62, 0x6D, 0x78, 0x83, 0x8E, 0x99, 0xA4, 0xAF, 0xBA,
};

const k_golden_ciphertext = [k_t_golden_body_len]u8{
    0x9D, 0xF8, 0xEA, 0x74, 0x23, 0x1A, 0x7F, 0x6E, 0x3C, 0x3A, 0x62, 0x58, 0xA0,
    0x01, 0x25, 0x02, 0xF7, 0xCE, 0x43, 0x57, 0x15, 0x93, 0xA8, 0x42, 0xEB, 0x71,
    0x78, 0x95, 0x01, 0x68, 0x97, 0x24, 0x66, 0x7C, 0xFE, 0x71, 0x1E, 0xF3, 0x70,
    0x62, 0xB6, 0xA4, 0x1B, 0xC1, 0x7E, 0x97, 0xC9, 0xB4, 0xC4, 0x13, 0x61, 0xC7,
    0x4F, 0xB8, 0x04, 0x53, 0x32, 0x5E, 0xA7, 0xB1, 0x37, 0x18, 0xB2, 0x34,
};

const k_py256_envelope = [c.k_ra8_dfu_enc_envelope_bytes]u8{
    0x4E, 0x45, 0x38, 0x52, 0x01, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x01,
    0x00, 0x00, 0x04, 0x3F, 0x2D, 0x6D, 0x0A, 0x38, 0x22, 0x57, 0x9F, 0x76, 0x20, 0xA0,
    0xA9, 0xCC, 0x89, 0x15, 0x7E, 0x44, 0x51, 0x25, 0x60, 0xE5, 0xEA, 0x2D, 0x51, 0xC8,
    0xDC, 0xCF, 0xA2, 0x26, 0xA7, 0x87, 0x64, 0xD9, 0x4B, 0xA7, 0xEC, 0x0F, 0xFE, 0x6D,
    0xB7, 0x99, 0x61, 0x77, 0x04, 0xD3, 0x8B, 0x56, 0xEC, 0xA6, 0x1A, 0xE7, 0xCD, 0xFF,
    0x17, 0x2E, 0x22, 0x65, 0x2B, 0xC1, 0x82, 0xFD, 0x19, 0x3E, 0x6F, 0x00, 0x00, 0x00,
    0x30, 0x02, 0xD2, 0x14, 0x5C, 0x5D, 0x4C, 0x2C, 0x0E, 0xA0, 0x9D, 0xFD, 0x00, 0x00,
    0x00, 0x00, 0xD6, 0xC2, 0x2B, 0xD9, 0x2B, 0xF6, 0xEF, 0x58, 0xB3, 0xD1, 0x20, 0x9A,
    0x28, 0x96, 0xAD, 0xF6, 0x29, 0x92, 0x6A, 0x3A, 0xDC, 0xAC, 0xCC, 0xC4, 0xAD, 0xA4,
    0xE9, 0x41, 0x2D, 0xEF, 0xB8, 0x33, 0x1C, 0xE0, 0xBA, 0x63, 0xBE, 0x10, 0xB8, 0x54,
    0x06, 0x0E, 0xE6, 0xE9, 0x79, 0xA4, 0x11, 0xE7,
};

const k_py256_ciphertext = [k_t_multi_body_len]u8{
    0x4B, 0x0C, 0xC6, 0xF2, 0x11, 0x6D, 0x53, 0x6C, 0xCD, 0xA7, 0x64, 0x1A, 0x12, 0x5A,
    0x5B, 0x9A, 0x1B, 0x6D, 0xE7, 0x37, 0x64, 0x25, 0xC5, 0x85, 0xAE, 0x19, 0x17, 0x3F,
    0xE1, 0x85, 0xB5, 0x95, 0xE5, 0x4A, 0x11, 0xBF, 0xA6, 0x3A, 0x33, 0x67, 0xA9, 0xAE,
    0xA4, 0xAC, 0xF3, 0xEF, 0x48, 0xA7, 0x5A, 0xE5, 0x41, 0x3D, 0xC8, 0xB2, 0x97, 0x83,
    0xFC, 0x40, 0x8E, 0xB6, 0x96, 0x1A, 0x18, 0x6B, 0x41, 0x97, 0x38, 0xBE, 0x0C, 0xC9,
    0x92, 0x08, 0x85, 0x9C, 0x22, 0x23, 0x8C, 0x01, 0x8A, 0xFD, 0x0E, 0xC4, 0xD0, 0x25,
    0x6F, 0x77, 0x24, 0x41, 0xDC, 0xFA, 0x47, 0xBC, 0x85, 0x8F, 0x73, 0x23, 0x07, 0x7D,
    0x6A, 0x86, 0x45, 0x2D, 0xA8, 0x36, 0xB5, 0x81, 0xD2, 0x1F, 0xF4, 0x6A, 0x7C, 0x59,
    0x4E, 0xD1, 0xD9, 0xFC, 0x54, 0xB9, 0x75, 0x95, 0xA4, 0xC8, 0xF1, 0x37, 0xAC, 0xF6,
    0x75, 0x19, 0x2A, 0xC6, 0xD9, 0x72, 0x90, 0x7A, 0xD0, 0xCF, 0xB3, 0xDF, 0xF7, 0x1F,
    0x3B, 0xBD, 0xA5, 0x4D, 0x8E, 0xBF, 0x42, 0x31, 0xAB, 0x0A, 0x6A, 0x7D, 0x09, 0x22,
    0xB9, 0x99, 0xEE, 0xF2, 0xCC, 0x85, 0x8A, 0x26, 0x4D, 0x7B, 0x87, 0xFA, 0x8D, 0x5D,
    0x4A, 0xCB, 0x38, 0x7C, 0xF1, 0xC8, 0xB7, 0x5C, 0x9A, 0x8C, 0xD9, 0x03, 0x5E, 0x59,
    0x15, 0xA5, 0x5D, 0x8B, 0xD0, 0x7E, 0xCC, 0x7C, 0x62, 0xAA, 0xF0, 0x4B, 0xBF, 0xFF,
    0x50, 0x78, 0xB7, 0xD9, 0x9D, 0x3F, 0x0D, 0x5E, 0x24, 0x24, 0x4E, 0x30, 0xD0, 0xBB,
    0x46, 0xE5, 0x71, 0x5D, 0xB7, 0xF1, 0x6F, 0x6F, 0x4C, 0xBD, 0x17, 0xD5, 0x05, 0x33,
    0xC8, 0xF8, 0xB3, 0xA3, 0x9E, 0x7B, 0xAB, 0xFA, 0xDB, 0x3F, 0xF0, 0x6A, 0x41, 0x35,
    0x0D, 0x30, 0xC0, 0x66, 0xC7, 0x26, 0xFC, 0x76, 0x12, 0x9A, 0x05, 0xC2, 0x3F, 0x33,
    0x44, 0x7F, 0xDC, 0xFD,
};

var psa_inited: bool = false;

fn ensurePsaInit() void {
    if (!psa_inited) {
        _ = c.fw_crypto_init();
        psa_inited = true;
    }
}

fn allBytesEq(buf: []const u8, value: u8) bool {
    for (buf) |b| {
        if (b != value) return false;
    }
    return true;
}

fn buildSignedTrailer(body: []const u8, img_ver: u32, out: *c.ra8_rot_trailer_t) !void {
    ensurePsaInit();
    var digest: [c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    var dlen: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_psa_hash_compute(
        c.k_ra8_psa_alg_sha_256,
        body.ptr,
        body.len,
        &digest,
        digest.len,
        &dlen,
    ));

    var rootkey: [*c]const u8 = null;
    var rootlen: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rot_root_public_key(&rootkey, &rootlen));

    var sattr = std.mem.zeroes(c.fw_psa_key_attr_t);
    sattr.type = c.k_ra8_psa_key_type_ecc_p256_priv;
    sattr.alg = c.k_ra8_psa_alg_ecdsa_sha_256;
    sattr.usage = c.k_ra8_psa_usage_sign;
    var signer: c.fw_psa_key_t = null;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_psa_key_import(&signer, &sattr, rootkey, rootlen));

    var combined: [@sizeOf(u32) + c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    for (0..@sizeOf(u32)) |i| {
        combined[i] = @truncate(img_ver >> @intCast(i * k_t_octet_bits));
    }
    @memcpy(combined[@sizeOf(u32)..], &digest);

    var bound: [c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    var bound_len: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_psa_hash_compute(
        c.k_ra8_psa_alg_sha_256,
        &combined,
        combined.len,
        &bound,
        bound.len,
        &bound_len,
    ));

    var sig: [c.k_ra8_rot_sig_bytes]u8 = @splat(0);
    var siglen: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_psa_sign_hash(
        signer,
        c.k_ra8_psa_alg_ecdsa_sha_256,
        &bound,
        bound.len,
        &sig,
        sig.len,
        &siglen,
    ));
    _ = c.fw_psa_key_destroy(signer);

    out.* = std.mem.zeroes(c.ra8_rot_trailer_t);
    out.magic = @intCast(c.k_ra8_rot_trailer_magic);
    out.version = @intCast(c.k_ra8_rot_version);
    out.img_version = img_ver;
    out.body_len = @intCast(body.len);
    out.sig_len = @intCast(siglen);
    @memcpy(&out.digest, &digest);
    @memcpy(out.sig[0..siglen], sig[0..siglen]);
}

fn provisionHostKey(scalar32: *const [c.k_ra8_dfu_enc_privkey_bytes]u8) !void {
    c.ra8_dfu_enc_key_reset_host_otp();
    var rec = std.mem.zeroes(c.ra8_dfu_enc_key_record_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        scalar32,
        &k_golden_fp,
        &rec,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_provision_otp(&rec));
    c.ra8_dfu_enc_key_record_zeroize(&rec);
}

const EncryptedSlotLen = k_t_golden_body_len + c.k_ra8_dfu_enc_envelope_bytes + @sizeOf(c.ra8_rot_trailer_t);

fn buildGoldenEncryptedSlot(out_slot: *[EncryptedSlotLen]u8) !void {
    @memcpy(out_slot[0..k_t_golden_body_len], &k_golden_ciphertext);
    @memcpy(out_slot[k_t_golden_body_len .. k_t_golden_body_len + c.k_ra8_dfu_enc_envelope_bytes], &k_golden_envelope);
    var trailer = std.mem.zeroes(c.ra8_rot_trailer_t);
    try buildSignedTrailer(&k_golden_plaintext, k_t_img_version, &trailer);
    @memcpy(out_slot[k_t_golden_body_len + c.k_ra8_dfu_enc_envelope_bytes ..], std.mem.asBytes(&trailer));
}

fn readGoldenDevKey(out_record: [*c]c.ra8_dfu_enc_key_record_t) callconv(.c) c.ra8_err_t {
    if (out_record == null) return c.k_ra8_err_null_ptr;
    return c.ra8_dfu_enc_key_record_seal(
        k_t_key_id,
        c.k_ra8_dfu_enc_flag_ecies_p256 | c.k_ra8_dfu_enc_flag_dev_only,
        &k_golden_d_dev,
        &k_golden_fp,
        out_record,
    );
}

test "ra8_dfu_decrypt: golden ECIES-P256 + AES-128-CTR interop vector" {
    ensurePsaInit();
    var env = std.mem.zeroes(c.ra8_dfu_enc_envelope_t);
    @memcpy(std.mem.asBytes(&env), &k_golden_envelope);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_envelope_validate(&env, k_t_golden_body_len));

    var recovered: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_body_with_key(
        &k_golden_ciphertext,
        k_t_golden_body_len,
        &env,
        &k_golden_d_dev,
        &recovered,
    ));
    try testing.expectEqualSlices(u8, &k_golden_plaintext, &recovered);
}

test "ra8_dfu_decrypt: good key decrypt-to-SRAM + ROT1 verify PASS" {
    try provisionHostKey(&k_golden_d_dev);
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);
    const slot_snapshot = slot;

    var sram_dst: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);
    var img_ver: u32 = 0;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(k_t_img_version, img_ver);
    try testing.expectEqualSlices(u8, &k_golden_plaintext, &sram_dst);
    try testing.expectEqualSlices(u8, &slot_snapshot, &slot);

    c.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: wrong key -> HMAC fail + SRAM scrubbed" {
    var wrong_scalar = k_golden_d_dev;
    wrong_scalar[k_t_last_scalar_idx] ^= k_t_bit_flip;
    try provisionHostKey(&wrong_scalar);

    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    var sram_dst: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);
    var img_ver: u32 = k_t_bad_magic;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_checksum_mismatch), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(k_t_bad_magic, img_ver);
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));

    c.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: tampered ciphertext -> ROT1 fail + SRAM scrubbed" {
    try provisionHostKey(&k_golden_d_dev);
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);
    slot[k_t_tamper_body_idx] ^= k_t_bit_flip;

    var sram_dst: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);
    var img_ver: u32 = 0;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_checksum_mismatch), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(@as(u32, 0), img_ver);
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));

    c.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: tampered ROT1 sig / forged version -> SRAM scrubbed" {
    try provisionHostKey(&k_golden_d_dev);
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    const rot_off = k_t_golden_body_len + c.k_ra8_dfu_enc_envelope_bytes;
    var sram_dst: [k_t_golden_body_len]u8 = undefined;

    slot[rot_off + @offsetOf(c.ra8_rot_trailer_t, "sig")] ^= k_t_bit_flip;
    @memset(&sram_dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_crc_mismatch), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));
    slot[rot_off + @offsetOf(c.ra8_rot_trailer_t, "sig")] ^= k_t_bit_flip;

    slot[rot_off + @offsetOf(c.ra8_rot_trailer_t, "img_version")] ^= k_t_bit_flip;
    @memset(&sram_dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_crc_mismatch), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));

    c.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: tampered R8EN envelope + validation (MC/DC)" {
    try provisionHostKey(&k_golden_d_dev);
    var good_env = std.mem.zeroes(c.ra8_dfu_enc_envelope_t);
    @memcpy(std.mem.asBytes(&good_env), &k_golden_envelope);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_envelope_validate(null, k_t_golden_body_len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_envelope_validate(&good_env, k_t_golden_body_len));

    var bad = good_env;
    bad.magic = k_t_bad_magic;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));

    bad = good_env;
    bad.version = k_t_bad_version;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));

    bad = good_env;
    bad.flags = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));

    bad = good_env;
    bad.flags = k_t_unknown_flags;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));

    bad = good_env;
    bad.body_len = k_t_half_body_len;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_dfu_enc_envelope_validate(&good_env, 0));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_dfu_enc_envelope_validate(&good_env, @as(u32, c.k_ra8_rot_body_max) + 1));

    bad = good_env;
    bad.ephem_pubkey[0] = k_t_bad_point_tag;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));

    bad = good_env;
    bad.reserved[0] = k_t_bit_flip;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));

    bad = good_env;
    bad.nonce_iv[k_t_last_iv_idx] = k_t_bit_flip;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_envelope_validate(&bad, k_t_golden_body_len));

    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    var sram_dst: [k_t_golden_body_len]u8 = undefined;

    try buildGoldenEncryptedSlot(&slot);
    slot[k_t_golden_body_len + @offsetOf(c.ra8_dfu_enc_envelope_t, "ephem_pubkey") + k_t_last_pubkey_idx] ^= k_t_bit_flip;
    @memset(&sram_dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_decrypt_copy_and_verify(&slot, k_t_golden_body_len, &sram_dst, sram_dst.len, null, null));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));

    try buildGoldenEncryptedSlot(&slot);
    slot[k_t_golden_body_len + @offsetOf(c.ra8_dfu_enc_envelope_t, "wrapped_key")] ^= k_t_bit_flip;
    @memset(&sram_dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_checksum_mismatch), c.ra8_dfu_decrypt_copy_and_verify(&slot, k_t_golden_body_len, &sram_dst, sram_dst.len, null, null));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));

    try buildGoldenEncryptedSlot(&slot);
    slot[k_t_golden_body_len + @offsetOf(c.ra8_dfu_enc_envelope_t, "mac_tag") + k_t_last_mac_idx] ^= k_t_bit_flip;
    @memset(&sram_dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_checksum_mismatch), c.ra8_dfu_decrypt_copy_and_verify(&slot, k_t_golden_body_len, &sram_dst, sram_dst.len, null, null));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));

    c.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: unprovisioned key -> fail-closed + SRAM scrubbed" {
    c.ra8_dfu_enc_key_reset_host_otp();
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    var sram_dst: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));
}

test "ra8_dfu_decrypt: unencrypted [plaintext][ROT1] backward compatibility" {
    c.ra8_dfu_enc_key_reset_host_otp();
    var slot: [k_t_golden_body_len + @sizeOf(c.ra8_rot_trailer_t)]u8 align(@alignOf(c.ra8_rot_trailer_t)) =
        @splat(0);
    for (0..k_t_golden_body_len) |i| {
        slot[i] = @truncate((i * k_t_plain_stride) + k_t_plain_bias);
    }
    var trailer = std.mem.zeroes(c.ra8_rot_trailer_t);
    try buildSignedTrailer(slot[0..k_t_golden_body_len], k_t_img_version, &trailer);
    @memcpy(slot[k_t_golden_body_len..], std.mem.asBytes(&trailer));

    try testing.expectEqual(@as(c.ra8_dfu_enc_image_kind_t, c.k_ra8_dfu_img_kind_plaintext), c.ra8_dfu_enc_classify_image(&slot, k_t_golden_body_len));
    try testing.expectEqual(@intFromPtr(&slot[k_t_golden_body_len]), @intFromPtr(c.ra8_dfu_enc_rot_trailer_after(&slot, k_t_golden_body_len)));

    var sram_dst: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);
    var img_ver: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(k_t_img_version, img_ver);
    try testing.expectEqualSlices(u8, slot[0..k_t_golden_body_len], &sram_dst);

    slot[0] ^= k_t_bit_flip;
    @memset(&sram_dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_checksum_mismatch), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));
}

test "ra8_dfu_decrypt: Python dfu_image_encrypt.py 256-byte cross-round-trip" {
    try provisionHostKey(&k_golden_d_dev);
    var expected_pt: [k_t_multi_body_len]u8 = undefined;
    for (&expected_pt, 0..) |*b, i| {
        b.* = @truncate((i * k_t_multi_stride) + k_t_multi_bias);
    }

    const Slot256Len = k_t_multi_body_len + c.k_ra8_dfu_enc_envelope_bytes + @sizeOf(c.ra8_rot_trailer_t);
    var slot: [Slot256Len]u8 align(4) = @splat(0);
    @memcpy(slot[0..k_t_multi_body_len], &k_py256_ciphertext);
    @memcpy(slot[k_t_multi_body_len .. k_t_multi_body_len + c.k_ra8_dfu_enc_envelope_bytes], &k_py256_envelope);

    var trailer = std.mem.zeroes(c.ra8_rot_trailer_t);
    try buildSignedTrailer(&expected_pt, k_t_img_version, &trailer);
    @memcpy(slot[k_t_multi_body_len + c.k_ra8_dfu_enc_envelope_bytes ..], std.mem.asBytes(&trailer));

    var sram_dst: [k_t_multi_body_len]u8 = @splat(k_t_sentinel);
    var img_ver: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_multi_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(k_t_img_version, img_ver);
    try testing.expectEqualSlices(u8, &expected_pt, &sram_dst);

    c.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: guards, overlap, vtable, and helpers (MC/DC)" {
    var slot: [EncryptedSlotLen]u8 align(@alignOf(c.ra8_dfu_enc_envelope_t)) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);
    var dst: [k_t_golden_body_len]u8 = @splat(0);

    try testing.expectEqual(@as(c.ra8_dfu_enc_image_kind_t, c.k_ra8_dfu_img_kind_unknown), c.ra8_dfu_enc_classify_image(null, k_t_golden_body_len));
    try testing.expectEqual(@as(c.ra8_dfu_enc_image_kind_t, c.k_ra8_dfu_img_kind_unknown), c.ra8_dfu_enc_classify_image(&slot, 0));
    try testing.expectEqual(@as(c.ra8_dfu_enc_image_kind_t, c.k_ra8_dfu_img_kind_encrypted), c.ra8_dfu_enc_classify_image(&slot, k_t_golden_body_len));
    try testing.expectEqual(@as(?*const c.ra8_dfu_enc_envelope_t, null), c.ra8_dfu_enc_envelope_after(null, k_t_golden_body_len));
    try testing.expectEqual(@as(?*const c.ra8_dfu_enc_envelope_t, null), c.ra8_dfu_enc_envelope_after(&slot, 0));
    try testing.expectEqual(@intFromPtr(&slot[k_t_golden_body_len]), @intFromPtr(c.ra8_dfu_enc_envelope_after(&slot, k_t_golden_body_len)));
    try testing.expectEqual(@intFromPtr(&slot[k_t_golden_body_len + c.k_ra8_dfu_enc_envelope_bytes]), @intFromPtr(c.ra8_dfu_enc_rot_trailer_after(&slot, k_t_golden_body_len)));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_decrypt_copy_and_verify(null, k_t_golden_body_len, &dst, dst.len, null, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_decrypt_copy_and_verify(&slot, k_t_golden_body_len, null, dst.len, null, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_dfu_decrypt_copy_and_verify(&slot, 0, &dst, dst.len, null, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_dfu_decrypt_copy_and_verify(&slot, k_t_golden_body_len, &dst, k_t_half_body_len, null, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_dfu_decrypt_copy_and_verify(&slot, k_t_golden_body_len, &slot[k_t_overlap_off], k_t_golden_body_len, null, null));

    const bad_slot: [k_t_golden_body_len + @sizeOf(u32)]u8 = @splat(0);
    @memset(&dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_decrypt_copy_and_verify(&bad_slot, k_t_golden_body_len, &dst, dst.len, null, null));
    try testing.expect(allBytesEq(&dst, k_t_zero));

    var env = std.mem.zeroes(c.ra8_dfu_enc_envelope_t);
    @memcpy(std.mem.asBytes(&env), &k_golden_envelope);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_decrypt_body_with_key(null, k_t_golden_body_len, &env, &k_golden_d_dev, &dst));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_decrypt_body_with_key(&k_golden_ciphertext, k_t_golden_body_len, null, &k_golden_d_dev, &dst));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_decrypt_body_with_key(&k_golden_ciphertext, k_t_golden_body_len, &env, null, &dst));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_decrypt_body_with_key(&k_golden_ciphertext, k_t_golden_body_len, &env, &k_golden_d_dev, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_dfu_decrypt_body_with_key(&slot, k_t_golden_body_len, &env, &k_golden_d_dev, &slot));

    const partial = std.mem.zeroes(c.ra8_dfu_decrypt_crypto_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_decrypt_set_crypto(&partial));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_set_crypto(null));

    try testing.expectEqual(@as(?*const c.ra8_dfu_enc_envelope_t, null), c.ra8_dfu_enc_envelope_after(&slot[k_t_unaligned_off], k_t_golden_body_len));
    c.ra8_dfu_decrypt_zeroize(null, k_t_golden_body_len);
    @memset(&dst, k_t_sentinel);
    c.ra8_dfu_decrypt_zeroize(&dst, 0);
    try testing.expect(allBytesEq(&dst, k_t_sentinel));
    c.ra8_dfu_decrypt_zeroize(&dst, dst.len);
    try testing.expect(allBytesEq(&dst, k_t_zero));
}

test "ra8_dfu_decrypt: registered dev key provider opt-in + reset" {
    c.ra8_dfu_enc_key_reset_host_otp();
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    const def = c.ra8_dfu_enc_key_default_provider();
    var dev = std.mem.zeroes(c.ra8_dfu_enc_key_provider_t);
    dev.read_rsip = def.*.read_rsip;
    dev.read_otp = def.*.read_otp;
    dev.read_dev = readGoldenDevKey;
    dev.allow_dev = 1;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_set_key_provider(&dev));

    var sram_dst: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);
    var img_ver: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(k_t_img_version, img_ver);
    try testing.expectEqualSlices(u8, &k_golden_plaintext, &sram_dst);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_set_key_provider(null));
    @memset(&sram_dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        k_t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, k_t_zero));
}

test "ra8_dfu_decrypt: custom crypto vtable override, fault zeroize, and reset to default" {
    const FaultVtable = struct {
        var ecdh_calls: u32 = 0;

        fn failEcdh(_: [*c]const u8, _: [*c]const u8, _: [*c]u8) callconv(.c) c.ra8_err_t {
            ecdh_calls += 1;
            return c.k_ra8_err_hw_error;
        }
        fn failAes(_: [*c]const u8, _: [*c]const u8, _: [*c]const u8, _: [*c]u8, _: u32) callconv(.c) c.ra8_err_t {
            return c.k_ra8_err_hw_error;
        }
        fn failSha(_: [*c]const u8, _: u32, _: [*c]u8) callconv(.c) c.ra8_err_t {
            return c.k_ra8_err_hw_error;
        }
    };

    var env = std.mem.zeroes(c.ra8_dfu_enc_envelope_t);
    @memcpy(std.mem.asBytes(&env), &k_golden_envelope);
    var dst: [k_t_golden_body_len]u8 = @splat(k_t_sentinel);

    const vtable = c.ra8_dfu_decrypt_crypto_t{
        .ecdh_p256 = FaultVtable.failEcdh,
        .aes128_ctr = FaultVtable.failAes,
        .sha256 = FaultVtable.failSha,
    };
    FaultVtable.ecdh_calls = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_set_crypto(&vtable));
    defer _ = c.ra8_dfu_decrypt_set_crypto(null);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_dfu_decrypt_body_with_key(
        &k_golden_ciphertext,
        k_t_golden_body_len,
        &env,
        &k_golden_d_dev,
        &dst,
    ));
    try testing.expectEqual(@as(u32, 1), FaultVtable.ecdh_calls);
    try testing.expect(allBytesEq(&dst, k_t_zero));

    // Resetting to null restores the built-in backend and succeeds on golden vector.
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_set_crypto(null));
    @memset(&dst, k_t_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_decrypt_body_with_key(
        &k_golden_ciphertext,
        k_t_golden_body_len,
        &env,
        &k_golden_d_dev,
        &dst,
    ));
    try testing.expectEqualSlices(u8, &k_golden_plaintext, &dst);
}
