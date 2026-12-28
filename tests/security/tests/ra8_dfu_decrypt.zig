// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const fw_crypto = @import("fw_crypto");
const ra8_rot = @import("ra8_rot");
const fw_err = fw_core.err;
const psa = fw_crypto.abi;
const vocab = fw_crypto.vocab;

const DfuDecryptCrypto = @typeInfo(@typeInfo(@typeInfo(
    @TypeOf(ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_crypto),
).@"fn".param_types[0].?).optional.child).pointer.child;

fn rotTrailerAfter(slot_base: ?*const anyopaque, body_len: u32) ?*const ra8_rot.rot.Trailer {
    return @ptrCast(@alignCast(ra8_rot.dfu_decrypt_api.ra8_dfu_enc_rot_trailer_after(slot_base, body_len)));
}

const t_golden_body_len: usize = 64;
const t_multi_body_len: usize = 256;
const t_img_version: u32 = 11;
const t_key_id: u32 = 7;
const t_bad_magic: u32 = 0xDEADBEEF;
const t_bad_version: u32 = 2;
const t_unknown_flags: u32 = 0x00000003;
const t_tamper_body_idx: usize = 17;
const t_half_body_len: u32 = 32;

const t_zero: u8 = 0x00;
const t_bit_flip: u8 = 0x01;
const t_sentinel: u8 = 0xA5;
const t_octet_bits: u5 = 8;
const t_bad_point_tag: u8 = 0x02;
const t_last_scalar_idx: usize = 31;
const t_last_pubkey_idx: usize = 64;
const t_last_iv_idx: usize = 15;
const t_last_mac_idx: usize = 31;
const t_multi_stride: usize = 41;
const t_multi_bias: usize = 9;
const t_plain_stride: usize = 13;
const t_plain_bias: usize = 5;
const t_unaligned_off: usize = 1;
const t_overlap_off: usize = 16;

const golden_d_dev = [ra8_rot.enc_key.Size.privkey_bytes]u8{
    0x3B, 0x11, 0x42, 0x55, 0x7A, 0x89, 0x01, 0xCE, 0x44, 0x22, 0x99,
    0x10, 0xAB, 0xCD, 0xEF, 0x01, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC,
    0xDE, 0xF0, 0xFE, 0xDC, 0xBA, 0x98, 0x76, 0x54, 0x32, 0x10,
};

const golden_fp = [ra8_rot.enc_key.Size.fingerprint_bytes]u8{
    0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB,
};

const golden_envelope = [ra8_rot.dfu_decrypt.Size.envelope_bytes]u8{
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

const golden_plaintext = [t_golden_body_len]u8{
    0x05, 0x10, 0x1B, 0x26, 0x31, 0x3C, 0x47, 0x52, 0x5D, 0x68, 0x73, 0x7E, 0x89,
    0x94, 0x9F, 0xAA, 0xB5, 0xC0, 0xCB, 0xD6, 0xE1, 0xEC, 0xF7, 0x02, 0x0D, 0x18,
    0x23, 0x2E, 0x39, 0x44, 0x4F, 0x5A, 0x65, 0x70, 0x7B, 0x86, 0x91, 0x9C, 0xA7,
    0xB2, 0xBD, 0xC8, 0xD3, 0xDE, 0xE9, 0xF4, 0xFF, 0x0A, 0x15, 0x20, 0x2B, 0x36,
    0x41, 0x4C, 0x57, 0x62, 0x6D, 0x78, 0x83, 0x8E, 0x99, 0xA4, 0xAF, 0xBA,
};

const golden_ciphertext = [t_golden_body_len]u8{
    0x9D, 0xF8, 0xEA, 0x74, 0x23, 0x1A, 0x7F, 0x6E, 0x3C, 0x3A, 0x62, 0x58, 0xA0,
    0x01, 0x25, 0x02, 0xF7, 0xCE, 0x43, 0x57, 0x15, 0x93, 0xA8, 0x42, 0xEB, 0x71,
    0x78, 0x95, 0x01, 0x68, 0x97, 0x24, 0x66, 0x7C, 0xFE, 0x71, 0x1E, 0xF3, 0x70,
    0x62, 0xB6, 0xA4, 0x1B, 0xC1, 0x7E, 0x97, 0xC9, 0xB4, 0xC4, 0x13, 0x61, 0xC7,
    0x4F, 0xB8, 0x04, 0x53, 0x32, 0x5E, 0xA7, 0xB1, 0x37, 0x18, 0xB2, 0x34,
};

const py256_envelope = [ra8_rot.dfu_decrypt.Size.envelope_bytes]u8{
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

const py256_ciphertext = [t_multi_body_len]u8{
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
        _ = psa.fw_crypto_init();
        psa_inited = true;
    }
}

fn allBytesEq(buf: []const u8, value: u8) bool {
    for (buf) |b| {
        if (b != value) return false;
    }
    return true;
}

fn buildSignedTrailer(body: []const u8, img_ver: u32, out: *ra8_rot.rot.Trailer) !void {
    ensurePsaInit();
    var digest: [ra8_rot.rot.Size.digest_bytes]u8 = @splat(0);
    var dlen: usize = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), psa.fw_psa_hash_compute(
        @backingInt(vocab.Alg.sha_256),
        body.ptr,
        body.len,
        &digest,
        digest.len,
        &dlen,
    ));

    var rootkey: ?[*]const u8 = null;
    var rootlen: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.rot_api.ra8_rot_root_public_key(&rootkey, &rootlen));

    var sattr: fw_crypto.KeyAttr = .{};
    sattr.type = vocab.KeyType.ecc_p256_priv;
    sattr.alg = vocab.Alg.ecdsa_sha_256;
    sattr.usage = vocab.Usage.sign;
    var signer: ?*anyopaque = null;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), psa.fw_psa_key_import(&signer, &sattr, rootkey, rootlen));

    var combined: [@sizeOf(u32) + ra8_rot.rot.Size.digest_bytes]u8 = @splat(0);
    for (0..@sizeOf(u32)) |i| {
        combined[i] = @truncate(img_ver >> @intCast(i * t_octet_bits));
    }
    @memcpy(combined[@sizeOf(u32)..], &digest);

    var bound: [ra8_rot.rot.Size.digest_bytes]u8 = @splat(0);
    var bound_len: usize = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), psa.fw_psa_hash_compute(
        @backingInt(vocab.Alg.sha_256),
        &combined,
        combined.len,
        &bound,
        bound.len,
        &bound_len,
    ));

    var sig: [ra8_rot.rot.Size.sig_bytes]u8 = @splat(0);
    var siglen: usize = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), psa.fw_psa_sign_hash(
        signer,
        @backingInt(vocab.Alg.ecdsa_sha_256),
        &bound,
        bound.len,
        &sig,
        sig.len,
        &siglen,
    ));
    _ = psa.fw_psa_key_destroy(signer);

    out.* = std.mem.zeroInit(ra8_rot.rot.Trailer, .{});
    out.magic = @intCast(ra8_rot.rot.Format.trailer_magic);
    out.version = @intCast(ra8_rot.rot.Format.version);
    out.img_version = img_ver;
    out.body_len = @intCast(body.len);
    out.sig_len = @intCast(siglen);
    @memcpy(&out.digest, &digest);
    @memcpy(out.sig[0..siglen], sig[0..siglen]);
}

fn provisionHostKey(scalar32: *const [ra8_rot.enc_key.Size.privkey_bytes]u8) !void {
    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
    var rec: ra8_rot.enc_key.Record = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id,
        ra8_rot.enc_key.Flags.ecies_p256,
        scalar32,
        &golden_fp,
        &rec,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_provision_otp(&rec));
    ra8_rot.enc_key_api.ra8_dfu_enc_key_record_zeroize(&rec);
}

const EncryptedSlotLen = t_golden_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes + @sizeOf(ra8_rot.rot.Trailer);

fn buildGoldenEncryptedSlot(out_slot: *[EncryptedSlotLen]u8) !void {
    @memcpy(out_slot[0..t_golden_body_len], &golden_ciphertext);
    @memcpy(out_slot[t_golden_body_len .. t_golden_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes], &golden_envelope);
    var trailer: ra8_rot.rot.Trailer = std.mem.zeroInit(ra8_rot.rot.Trailer, .{});
    try buildSignedTrailer(&golden_plaintext, t_img_version, &trailer);
    @memcpy(out_slot[t_golden_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes ..], std.mem.asBytes(&trailer));
}

fn readGoldenDevKey(out_record: ?*ra8_rot.enc_key.Record) callconv(.c) fw_err.Err {
    if (out_record == null) return fw_err.null_ptr;
    return ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id,
        ra8_rot.enc_key.Flags.ecies_p256 | ra8_rot.enc_key.Flags.dev_only,
        &golden_d_dev,
        &golden_fp,
        out_record,
    );
}

test "ra8_dfu_decrypt: golden ECIES-P256 + AES-128-CTR interop vector" {
    ensurePsaInit();
    var env: ra8_rot.dfu_decrypt.Envelope = std.mem.zeroInit(ra8_rot.dfu_decrypt.Envelope, .{});
    @memcpy(std.mem.asBytes(&env), &golden_envelope);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&env, t_golden_body_len));

    var recovered: [t_golden_body_len]u8 = @splat(t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(
        &golden_ciphertext,
        t_golden_body_len,
        &env,
        &golden_d_dev,
        &recovered,
    ));
    try testing.expectEqualSlices(u8, &golden_plaintext, &recovered);
}

test "ra8_dfu_decrypt: good key decrypt-to-SRAM + ROT1 verify PASS" {
    try provisionHostKey(&golden_d_dev);
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);
    const slot_snapshot = slot;

    var sram_dst: [t_golden_body_len]u8 = @splat(t_sentinel);
    var img_ver: u32 = 0;

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(t_img_version, img_ver);
    try testing.expectEqualSlices(u8, &golden_plaintext, &sram_dst);
    try testing.expectEqualSlices(u8, &slot_snapshot, &slot);

    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: wrong key -> HMAC fail + SRAM scrubbed" {
    var wrong_scalar = golden_d_dev;
    wrong_scalar[t_last_scalar_idx] ^= t_bit_flip;
    try provisionHostKey(&wrong_scalar);

    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    var sram_dst: [t_golden_body_len]u8 = @splat(t_sentinel);
    var img_ver: u32 = t_bad_magic;

    try testing.expectEqual(@as(fw_err.Err, fw_err.checksum_mismatch), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(@as(u32, 0), img_ver);
    try testing.expect(allBytesEq(&sram_dst, t_zero));

    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: tampered ciphertext -> ROT1 fail + SRAM scrubbed" {
    try provisionHostKey(&golden_d_dev);
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);
    slot[t_tamper_body_idx] ^= t_bit_flip;

    var sram_dst: [t_golden_body_len]u8 = @splat(t_sentinel);
    var img_ver: u32 = 0;

    try testing.expectEqual(@as(fw_err.Err, fw_err.checksum_mismatch), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(@as(u32, 0), img_ver);
    try testing.expect(allBytesEq(&sram_dst, t_zero));

    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: tampered ROT1 sig / forged version -> SRAM scrubbed" {
    try provisionHostKey(&golden_d_dev);
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    const rot_off = t_golden_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes;
    var sram_dst: [t_golden_body_len]u8 = undefined;

    slot[rot_off + @offsetOf(ra8_rot.rot.Trailer, "sig")] ^= t_bit_flip;
    @memset(&sram_dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.crc_mismatch), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, t_zero));
    slot[rot_off + @offsetOf(ra8_rot.rot.Trailer, "sig")] ^= t_bit_flip;

    slot[rot_off + @offsetOf(ra8_rot.rot.Trailer, "img_version")] ^= t_bit_flip;
    @memset(&sram_dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.crc_mismatch), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, t_zero));

    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: tampered R8EN envelope + validation (MC/DC)" {
    try provisionHostKey(&golden_d_dev);
    var good_env: ra8_rot.dfu_decrypt.Envelope = std.mem.zeroInit(ra8_rot.dfu_decrypt.Envelope, .{});
    @memcpy(std.mem.asBytes(&good_env), &golden_envelope);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(null, t_golden_body_len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&good_env, t_golden_body_len));

    var bad = good_env;
    bad.magic = t_bad_magic;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));

    bad = good_env;
    bad.version = t_bad_version;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));

    bad = good_env;
    bad.flags = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));

    bad = good_env;
    bad.flags = t_unknown_flags;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));

    bad = good_env;
    bad.body_len = t_half_body_len;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&good_env, 0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&good_env, @as(u32, ra8_rot.rot.Format.body_max) + 1));

    bad = good_env;
    bad.ephem_pubkey[0] = t_bad_point_tag;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));

    bad = good_env;
    bad.reserved[0] = t_bit_flip;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));

    bad = good_env;
    bad.nonce_iv[t_last_iv_idx] = t_bit_flip;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_validate(&bad, t_golden_body_len));

    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    var sram_dst: [t_golden_body_len]u8 = undefined;

    try buildGoldenEncryptedSlot(&slot);
    slot[t_golden_body_len + @offsetOf(ra8_rot.dfu_decrypt.Envelope, "ephem_pubkey") + t_last_pubkey_idx] ^= t_bit_flip;
    @memset(&sram_dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&slot, t_golden_body_len, &sram_dst, sram_dst.len, null, null));
    try testing.expect(allBytesEq(&sram_dst, t_zero));

    try buildGoldenEncryptedSlot(&slot);
    slot[t_golden_body_len + @offsetOf(ra8_rot.dfu_decrypt.Envelope, "wrapped_key")] ^= t_bit_flip;
    @memset(&sram_dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.checksum_mismatch), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&slot, t_golden_body_len, &sram_dst, sram_dst.len, null, null));
    try testing.expect(allBytesEq(&sram_dst, t_zero));

    try buildGoldenEncryptedSlot(&slot);
    slot[t_golden_body_len + @offsetOf(ra8_rot.dfu_decrypt.Envelope, "mac_tag") + t_last_mac_idx] ^= t_bit_flip;
    @memset(&sram_dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.checksum_mismatch), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&slot, t_golden_body_len, &sram_dst, sram_dst.len, null, null));
    try testing.expect(allBytesEq(&sram_dst, t_zero));

    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: unprovisioned key -> fail-closed + SRAM scrubbed" {
    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    var sram_dst: [t_golden_body_len]u8 = @splat(t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.not_found), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, t_zero));
}

test "ra8_dfu_decrypt: unencrypted [plaintext][ROT1] backward compatibility" {
    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
    var slot: [t_golden_body_len + @sizeOf(ra8_rot.rot.Trailer)]u8 align(@alignOf(ra8_rot.rot.Trailer)) =
        @splat(0);
    for (0..t_golden_body_len) |i| {
        slot[i] = @truncate((i * t_plain_stride) + t_plain_bias);
    }
    var trailer: ra8_rot.rot.Trailer = std.mem.zeroInit(ra8_rot.rot.Trailer, .{});
    try buildSignedTrailer(slot[0..t_golden_body_len], t_img_version, &trailer);
    @memcpy(slot[t_golden_body_len..], std.mem.asBytes(&trailer));

    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.dfu_decrypt.ImageKind.plaintext)), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_classify_image(&slot, t_golden_body_len));
    try testing.expectEqual(@intFromPtr(&slot[t_golden_body_len]), @intFromPtr(rotTrailerAfter(&slot, t_golden_body_len)));

    var sram_dst: [t_golden_body_len]u8 = @splat(t_sentinel);
    var img_ver: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(t_img_version, img_ver);
    try testing.expectEqualSlices(u8, slot[0..t_golden_body_len], &sram_dst);

    slot[0] ^= t_bit_flip;
    @memset(&sram_dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.checksum_mismatch), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, t_zero));
}

test "ra8_dfu_decrypt: Python dfu_image_encrypt.py 256-byte cross-round-trip" {
    try provisionHostKey(&golden_d_dev);
    var expected_pt: [t_multi_body_len]u8 = undefined;
    for (&expected_pt, 0..) |*b, i| {
        b.* = @truncate((i * t_multi_stride) + t_multi_bias);
    }

    const Slot256Len = t_multi_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes + @sizeOf(ra8_rot.rot.Trailer);
    var slot: [Slot256Len]u8 align(4) = @splat(0);
    @memcpy(slot[0..t_multi_body_len], &py256_ciphertext);
    @memcpy(slot[t_multi_body_len .. t_multi_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes], &py256_envelope);

    var trailer: ra8_rot.rot.Trailer = std.mem.zeroInit(ra8_rot.rot.Trailer, .{});
    try buildSignedTrailer(&expected_pt, t_img_version, &trailer);
    @memcpy(slot[t_multi_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes ..], std.mem.asBytes(&trailer));

    var sram_dst: [t_multi_body_len]u8 = @splat(t_sentinel);
    var img_ver: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_multi_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(t_img_version, img_ver);
    try testing.expectEqualSlices(u8, &expected_pt, &sram_dst);

    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_decrypt: guards, overlap, vtable, and helpers (MC/DC)" {
    var slot: [EncryptedSlotLen]u8 align(@alignOf(ra8_rot.dfu_decrypt.Envelope)) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);
    var dst: [t_golden_body_len]u8 = @splat(0);

    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.dfu_decrypt.ImageKind.unknown)), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_classify_image(null, t_golden_body_len));
    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.dfu_decrypt.ImageKind.unknown)), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_classify_image(&slot, 0));
    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.dfu_decrypt.ImageKind.encrypted)), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_classify_image(&slot, t_golden_body_len));
    try testing.expectEqual(@as(?*const ra8_rot.dfu_decrypt.Envelope, null), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_after(null, t_golden_body_len));
    try testing.expectEqual(@as(?*const ra8_rot.dfu_decrypt.Envelope, null), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_after(&slot, 0));
    try testing.expectEqual(@intFromPtr(&slot[t_golden_body_len]), @intFromPtr(ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_after(&slot, t_golden_body_len)));
    try testing.expectEqual(@intFromPtr(&slot[t_golden_body_len + ra8_rot.dfu_decrypt.Size.envelope_bytes]), @intFromPtr(rotTrailerAfter(&slot, t_golden_body_len)));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(null, t_golden_body_len, &dst, dst.len, null, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&slot, t_golden_body_len, null, dst.len, null, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&slot, 0, &dst, dst.len, null, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&slot, t_golden_body_len, &dst, t_half_body_len, null, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&slot, t_golden_body_len, @ptrCast(slot[t_overlap_off..].ptr), t_golden_body_len, null, null));

    const bad_slot: [t_golden_body_len + @sizeOf(u32)]u8 = @splat(0);
    @memset(&dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(&bad_slot, t_golden_body_len, &dst, dst.len, null, null));
    try testing.expect(allBytesEq(&dst, t_zero));

    var env: ra8_rot.dfu_decrypt.Envelope = std.mem.zeroInit(ra8_rot.dfu_decrypt.Envelope, .{});
    @memcpy(std.mem.asBytes(&env), &golden_envelope);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(null, t_golden_body_len, &env, &golden_d_dev, &dst));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(&golden_ciphertext, t_golden_body_len, null, &golden_d_dev, &dst));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(&golden_ciphertext, t_golden_body_len, &env, null, &dst));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(&golden_ciphertext, t_golden_body_len, &env, &golden_d_dev, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(&slot, t_golden_body_len, &env, &golden_d_dev, &slot));

    const partial: DfuDecryptCrypto = std.mem.zeroInit(DfuDecryptCrypto, .{});
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_crypto(&partial));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_crypto(null));

    try testing.expectEqual(@as(?*const ra8_rot.dfu_decrypt.Envelope, null), ra8_rot.dfu_decrypt_api.ra8_dfu_enc_envelope_after(&slot[t_unaligned_off], t_golden_body_len));
    ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_zeroize(null, t_golden_body_len);
    @memset(&dst, t_sentinel);
    ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_zeroize(&dst, 0);
    try testing.expect(allBytesEq(&dst, t_sentinel));
    ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_zeroize(&dst, dst.len);
    try testing.expect(allBytesEq(&dst, t_zero));
}

test "ra8_dfu_decrypt: registered dev key provider opt-in + reset" {
    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
    var slot: [EncryptedSlotLen]u8 align(4) = @splat(0);
    try buildGoldenEncryptedSlot(&slot);

    const def = ra8_rot.enc_key_api.ra8_dfu_enc_key_default_provider();
    var dev: ra8_rot.enc_key_api.Provider = std.mem.zeroInit(ra8_rot.enc_key_api.Provider, .{});
    dev.read_rsip = def.*.read_rsip;
    dev.read_otp = def.*.read_otp;
    dev.read_dev = readGoldenDevKey;
    dev.allow_dev = 1;

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_key_provider(&dev));

    var sram_dst: [t_golden_body_len]u8 = @splat(t_sentinel);
    var img_ver: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        &img_ver,
    ));
    try testing.expectEqual(t_img_version, img_ver);
    try testing.expectEqualSlices(u8, &golden_plaintext, &sram_dst);

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_key_provider(null));
    @memset(&sram_dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.not_found), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_copy_and_verify(
        &slot,
        t_golden_body_len,
        &sram_dst,
        sram_dst.len,
        null,
        null,
    ));
    try testing.expect(allBytesEq(&sram_dst, t_zero));
}

test "ra8_dfu_decrypt: custom crypto vtable override, fault zeroize, and reset to default" {
    const FaultVtable = struct {
        var ecdh_calls: u32 = 0;

        fn failEcdh(_: [*]const u8, _: [*]const u8, _: [*]u8) callconv(.c) fw_err.Err {
            ecdh_calls += 1;
            return fw_err.hw_error;
        }
        fn failAes(_: [*]const u8, _: [*]const u8, _: [*]const u8, _: [*]u8, _: u32) callconv(.c) fw_err.Err {
            return fw_err.hw_error;
        }
        fn failSha(_: ?[*]const u8, _: u32, _: [*]u8) callconv(.c) fw_err.Err {
            return fw_err.hw_error;
        }
    };

    var env: ra8_rot.dfu_decrypt.Envelope = std.mem.zeroInit(ra8_rot.dfu_decrypt.Envelope, .{});
    @memcpy(std.mem.asBytes(&env), &golden_envelope);
    var dst: [t_golden_body_len]u8 = @splat(t_sentinel);

    const vtable = DfuDecryptCrypto{
        .ecdh_p256 = FaultVtable.failEcdh,
        .aes128_ctr = FaultVtable.failAes,
        .sha256 = FaultVtable.failSha,
    };
    FaultVtable.ecdh_calls = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_crypto(&vtable));
    defer _ = ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_crypto(null);

    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(
        &golden_ciphertext,
        t_golden_body_len,
        &env,
        &golden_d_dev,
        &dst,
    ));
    try testing.expectEqual(@as(u32, 1), FaultVtable.ecdh_calls);
    try testing.expect(allBytesEq(&dst, t_zero));

    // Resetting to null restores the built-in backend and succeeds on golden vector.
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_set_crypto(null));
    @memset(&dst, t_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.dfu_decrypt_api.ra8_dfu_decrypt_body_with_key(
        &golden_ciphertext,
        t_golden_body_len,
        &env,
        &golden_d_dev,
        &dst,
    ));
    try testing.expectEqualSlices(u8, &golden_plaintext, &dst);
}
