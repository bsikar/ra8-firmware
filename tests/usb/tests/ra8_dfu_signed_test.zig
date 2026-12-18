//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for signed USB-DFU image verification and tamper detection.

const std = @import("std");
const c = @import("usb_test_compat");
const soc = @import("soc_ra8");

const k_t_dfu_stride: u8 = 7;
const k_t_tamper_body_mask: u8 = 0xA5;
const k_t_tamper_sig_mask: u8 = 0x5A;
const k_t_octet_bits: u32 = 8;

const k_test_signed_body_len: u32 = 64;
const k_test_program_len: u32 = 192;
const k_test_signed_img_ver: u32 = 3;
const k_test_bad_magic: u32 = 0xDEADBEEF;
const k_test_bad_version: u32 = 0x000000FE;
const k_test_lied_body_len: u32 = 32;
const k_test_dfu_seq: u32 = 7;

fn fakeMarkProgramReady() void {
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_abufemp);
}

fn fillBodyPattern(buf: []u8) void {
    for (buf, 0..) |*byte, i| {
        byte.* = @truncate((i * k_t_dfu_stride) + 11);
    }
}

fn buildTestSignedTrailer(
    body: []const u8,
    img_version: u32,
    out_trailer: *c.ra8_rot_trailer_t,
) !void {
    var digest: [c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    var dlen: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_psa_hash_compute(
            c.k_ra8_psa_alg_sha_256,
            body.ptr,
            body.len,
            &digest,
            digest.len,
            &dlen,
        ),
    );

    var rootkey: [*c]const u8 = null;
    var rootlen: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_rot_root_public_key(&rootkey, &rootlen));

    const sattr: c.fw_psa_key_attr_t = .{
        .type = c.k_ra8_psa_key_type_ecc_p256_priv,
        .alg = c.k_ra8_psa_alg_ecdsa_sha_256,
        .usage = c.k_ra8_psa_usage_sign,
    };
    var signer: c.fw_psa_key_t = null;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_psa_key_import(&signer, &sattr, rootkey, @intCast(rootlen)),
    );

    var combined: [@sizeOf(u32) + c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    for (0..@sizeOf(u32)) |i| {
        const shift: u5 = @intCast(i * k_t_octet_bits);
        combined[i] = @truncate(img_version >> shift);
    }
    @memcpy(combined[@sizeOf(u32)..], &digest);

    var signed_material: [c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    var bound_len: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_psa_hash_compute(
            c.k_ra8_psa_alg_sha_256,
            &combined,
            combined.len,
            &signed_material,
            signed_material.len,
            &bound_len,
        ),
    );

    var sig: [c.k_ra8_rot_sig_bytes]u8 = @splat(0);
    var siglen: usize = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_psa_sign_hash(
            signer,
            c.k_ra8_psa_alg_ecdsa_sha_256,
            &signed_material,
            signed_material.len,
            &sig,
            sig.len,
            &siglen,
        ),
    );
    _ = c.fw_psa_key_destroy(signer);

    out_trailer.* = .{
        .magic = @intCast(c.k_ra8_rot_trailer_magic),
        .version = @intCast(c.k_ra8_rot_version),
        .img_version = img_version,
        .body_len = @intCast(body.len),
        .sig_len = @intCast(siglen),
        .digest = digest,
        .sig = sig,
    };
}

test "dfu_signed: valid signed image accepted" {
    _ = c.fw_psa_crypto_init();

    var body: [k_test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: c.ra8_rot_trailer_t = .{};
    try buildTestSignedTrailer(&body, k_test_signed_img_ver, &trailer);

    var payload: [k_test_program_len]u8 = @splat(0);
    @memcpy(payload[0..body.len], &body);
    @memcpy(payload[body.len .. body.len + @sizeOf(c.ra8_rot_trailer_t)], std.mem.asBytes(&trailer));

    const found_tr = c.ra8_rot_trailer_after(&payload, k_test_signed_body_len);
    try std.testing.expect(found_tr != null);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rot_verify_image(&payload, k_test_signed_body_len, found_tr),
    );
    try std.testing.expectEqual(k_test_signed_img_ver, c.ra8_rot_trailer_image_version(found_tr));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_program_prepare(c.k_ra8_dfu_slot_a));
    fakeMarkProgramReady();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dfu_program_image(c.k_ra8_dfu_slot_a, 0, &payload, k_test_program_len),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dfu_program_commit(c.k_ra8_dfu_slot_a, k_test_program_len, k_test_dfu_seq),
    );
    try std.testing.expect(c.ra8_dfu_slot_valid(c.k_ra8_dfu_slot_a));

    const slot_base = c.ra8_dfu_slot_base(c.k_ra8_dfu_slot_a);
    const slot_tr = c.ra8_rot_trailer_after(@ptrFromInt(slot_base), k_test_signed_body_len);
    try std.testing.expect(slot_tr != null);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_rot_verify_image(@ptrFromInt(slot_base), k_test_signed_body_len, slot_tr),
    );
}

test "dfu_signed: tampered body rejected" {
    _ = c.fw_psa_crypto_init();

    var body: [k_test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: c.ra8_rot_trailer_t = .{};
    try buildTestSignedTrailer(&body, k_test_signed_img_ver, &trailer);

    body[0] ^= k_t_tamper_body_mask;
    try std.testing.expectEqual(
        c.k_ra8_err_checksum_mismatch,
        c.ra8_rot_verify_image(&body, k_test_signed_body_len, &trailer),
    );

    body[0] ^= k_t_tamper_body_mask;
    body[body.len / 2] ^= k_t_tamper_body_mask;
    try std.testing.expectEqual(
        c.k_ra8_err_checksum_mismatch,
        c.ra8_rot_verify_image(&body, k_test_signed_body_len, &trailer),
    );
}

test "dfu_signed: corrupted signature rejected" {
    _ = c.fw_psa_crypto_init();

    var body: [k_test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: c.ra8_rot_trailer_t = .{};
    try buildTestSignedTrailer(&body, k_test_signed_img_ver, &trailer);

    trailer.sig[0] ^= k_t_tamper_sig_mask;
    const err = c.ra8_rot_verify_image(&body, k_test_signed_body_len, &trailer);
    try std.testing.expectEqual(c.k_ra8_err_crc_mismatch, err);
}

test "dfu_signed: bad magic and version rejected" {
    _ = c.fw_psa_crypto_init();

    var body: [k_test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: c.ra8_rot_trailer_t = .{};
    try buildTestSignedTrailer(&body, k_test_signed_img_ver, &trailer);

    trailer.magic = k_test_bad_magic;
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        c.ra8_rot_verify_image(&body, k_test_signed_body_len, &trailer),
    );

    trailer.magic = @intCast(c.k_ra8_rot_trailer_magic);
    trailer.version = k_test_bad_version;
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        c.ra8_rot_verify_image(&body, k_test_signed_body_len, &trailer),
    );
}

test "dfu_signed: mismatched lengths rejected" {
    _ = c.fw_psa_crypto_init();

    var body: [k_test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: c.ra8_rot_trailer_t = .{};
    try buildTestSignedTrailer(&body, k_test_signed_img_ver, &trailer);

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_rot_verify_image(&body, k_test_lied_body_len, &trailer),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_rot_verify_image(&body, 0, &trailer));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_rot_verify_image(&body, @as(u32, c.k_ra8_rot_body_max) + 1, &trailer),
    );

    trailer.sig_len = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_rot_verify_image(&body, k_test_signed_body_len, &trailer),
    );

    trailer.sig_len = @as(u32, c.k_ra8_rot_sig_bytes) + 1;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_rot_verify_image(&body, k_test_signed_body_len, &trailer),
    );
}

test "dfu_signed: NULL guards fail closed" {
    _ = c.fw_psa_crypto_init();

    var body: [k_test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: c.ra8_rot_trailer_t = .{};
    try buildTestSignedTrailer(&body, k_test_signed_img_ver, &trailer);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rot_verify_image(null, k_test_signed_body_len, &trailer),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_rot_verify_image(&body, k_test_signed_body_len, null),
    );

    try std.testing.expect(c.ra8_rot_trailer_after(null, k_test_signed_body_len) == null);
    try std.testing.expect(c.ra8_rot_trailer_after(&body, 0) == null);
    try std.testing.expect(c.ra8_rot_trailer_after(&body, @as(u32, c.k_ra8_rot_body_max) + 1) == null);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_rot_trailer_image_version(null));
}
