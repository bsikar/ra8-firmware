//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for signed USB-DFU image verification and tamper detection.

const std = @import("std");
const fw_err = @import("fw_core").err;
const soc = @import("ra8_regs");
const crypto = @import("fw_crypto");
const dfu = @import("ra8_dfu");
const rot = @import("ra8_rot");

const t_dfu_stride: u8 = 7;
const t_tamper_body_mask: u8 = 0xA5;
const t_tamper_sig_mask: u8 = 0x5A;
const t_octet_bits: u32 = 8;

const test_signed_body_len: u32 = 64;
const test_program_len: u32 = 192;
const test_signed_img_ver: u32 = 3;
const test_bad_magic: u32 = 0xDEADBEEF;
const test_bad_version: u32 = 0x000000FE;
const test_lied_body_len: u32 = 32;
const test_dfu_seq: u32 = 7;

fn fakeMarkProgramReady() void {
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mrcps)).* = @intCast(soc.flash.ra8_mrcps_mask_abufemp);
}

fn fillBodyPattern(buf: []u8) void {
    for (buf, 0..) |*byte, i| {
        byte.* = @truncate((i * t_dfu_stride) + 11);
    }
}

fn buildTestSignedTrailer(
    body: []const u8,
    img_version: u32,
    out_trailer: *rot.rot.Trailer,
) !void {
    var digest: [rot.rot.Size.digest_bytes]u8 = @splat(0);
    var dlen: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        crypto.psa.fw_psa_hash_compute(
            .sha_256,
            body.ptr,
            body.len,
            &digest,
            digest.len,
            &dlen,
        ),
    );

    var rootkey: ?[*]const u8 = null;
    var rootlen: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, rot.rot_api.ra8_rot_root_public_key(&rootkey, &rootlen));

    const sattr: crypto.KeyAttr = .{
        .type = .ecc_p256_priv,
        .alg = .ecdsa_sha_256,
        .usage = crypto.vocab.Usage.sign,
    };
    var signer: ?*crypto.Slot = null;
    try std.testing.expectEqual(
        fw_err.ok,
        crypto.psa.fw_psa_key_import(&signer, &sattr, rootkey, @intCast(rootlen)),
    );

    var combined: [@sizeOf(u32) + rot.rot.Size.digest_bytes]u8 = @splat(0);
    for (0..@sizeOf(u32)) |i| {
        const shift: u5 = @intCast(i * t_octet_bits);
        combined[i] = @truncate(img_version >> shift);
    }
    @memcpy(combined[@sizeOf(u32)..], &digest);

    var signed_material: [rot.rot.Size.digest_bytes]u8 = @splat(0);
    var bound_len: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        crypto.psa.fw_psa_hash_compute(
            .sha_256,
            &combined,
            combined.len,
            &signed_material,
            signed_material.len,
            &bound_len,
        ),
    );

    var sig: [rot.rot.Size.sig_bytes]u8 = @splat(0);
    var siglen: usize = 0;
    try std.testing.expectEqual(
        fw_err.ok,
        crypto.psa.fw_psa_sign_hash(
            signer,
            .ecdsa_sha_256,
            &signed_material,
            signed_material.len,
            &sig,
            sig.len,
            &siglen,
        ),
    );
    _ = crypto.psa.fw_psa_key_destroy(signer);

    out_trailer.* = .{
        .magic = rot.rot.Format.trailer_magic,
        .version = rot.rot.Format.version,
        .img_version = img_version,
        .body_len = @intCast(body.len),
        .sig_len = @intCast(siglen),
        .digest = digest,
        .sig = sig,
    };
}

test "dfu_signed: valid signed image accepted" {
    _ = crypto.psa.fw_crypto_init();

    var body: [test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: rot.rot.Trailer = undefined;
    try buildTestSignedTrailer(&body, test_signed_img_ver, &trailer);

    var payload: [test_program_len]u8 = @splat(0);
    @memcpy(payload[0..body.len], &body);
    @memcpy(payload[body.len .. body.len + @sizeOf(rot.rot.Trailer)], std.mem.asBytes(&trailer));

    const found_tr = rot.rot_api.ra8_rot_trailer_after(&payload, test_signed_body_len);
    try std.testing.expect(found_tr != null);
    try std.testing.expectEqual(
        fw_err.ok,
        rot.rot_api.ra8_rot_verify_image(&payload, test_signed_body_len, found_tr),
    );
    try std.testing.expectEqual(test_signed_img_ver, rot.rot_api.ra8_rot_trailer_image_version(found_tr));

    try std.testing.expectEqual(fw_err.ok, dfu.program_api.ra8_dfu_program_prepare(.a));
    fakeMarkProgramReady();
    try std.testing.expectEqual(
        fw_err.ok,
        dfu.program_api.ra8_dfu_program_image(.a, 0, &payload, test_program_len),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        dfu.program_api.ra8_dfu_program_commit(.a, test_program_len, test_dfu_seq),
    );
    try std.testing.expect(dfu.program_api.ra8_dfu_slot_valid(.a));

    const slot_base = dfu.program_api.ra8_dfu_slot_base(.a);
    const slot_tr = rot.rot_api.ra8_rot_trailer_after(@ptrFromInt(slot_base), test_signed_body_len);
    try std.testing.expect(slot_tr != null);
    try std.testing.expectEqual(
        fw_err.ok,
        rot.rot_api.ra8_rot_verify_image(@ptrFromInt(slot_base), test_signed_body_len, slot_tr),
    );
}

test "dfu_signed: tampered body rejected" {
    _ = crypto.psa.fw_crypto_init();

    var body: [test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: rot.rot.Trailer = undefined;
    try buildTestSignedTrailer(&body, test_signed_img_ver, &trailer);

    body[0] ^= t_tamper_body_mask;
    try std.testing.expectEqual(
        fw_err.checksum_mismatch,
        rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, &trailer),
    );

    body[0] ^= t_tamper_body_mask;
    body[body.len / 2] ^= t_tamper_body_mask;
    try std.testing.expectEqual(
        fw_err.checksum_mismatch,
        rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, &trailer),
    );
}

test "dfu_signed: corrupted signature rejected" {
    _ = crypto.psa.fw_crypto_init();

    var body: [test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: rot.rot.Trailer = undefined;
    try buildTestSignedTrailer(&body, test_signed_img_ver, &trailer);

    trailer.sig[0] ^= t_tamper_sig_mask;
    const err = rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, &trailer);
    try std.testing.expectEqual(fw_err.crc_mismatch, err);
}

test "dfu_signed: bad magic and version rejected" {
    _ = crypto.psa.fw_crypto_init();

    var body: [test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: rot.rot.Trailer = undefined;
    try buildTestSignedTrailer(&body, test_signed_img_ver, &trailer);

    trailer.magic = test_bad_magic;
    try std.testing.expectEqual(
        fw_err.validation_failed,
        rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, &trailer),
    );

    trailer.magic = rot.rot.Format.trailer_magic;
    trailer.version = test_bad_version;
    try std.testing.expectEqual(
        fw_err.validation_failed,
        rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, &trailer),
    );
}

test "dfu_signed: mismatched lengths rejected" {
    _ = crypto.psa.fw_crypto_init();

    var body: [test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: rot.rot.Trailer = undefined;
    try buildTestSignedTrailer(&body, test_signed_img_ver, &trailer);

    try std.testing.expectEqual(
        fw_err.invalid_size,
        rot.rot_api.ra8_rot_verify_image(&body, test_lied_body_len, &trailer),
    );
    try std.testing.expectEqual(fw_err.invalid_size, rot.rot_api.ra8_rot_verify_image(&body, 0, &trailer));
    try std.testing.expectEqual(
        fw_err.invalid_size,
        rot.rot_api.ra8_rot_verify_image(&body, rot.rot.Format.body_max + 1, &trailer),
    );

    trailer.sig_len = 0;
    try std.testing.expectEqual(
        fw_err.invalid_size,
        rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, &trailer),
    );

    trailer.sig_len = rot.rot.Size.sig_bytes + 1;
    try std.testing.expectEqual(
        fw_err.invalid_size,
        rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, &trailer),
    );
}

test "dfu_signed: NULL guards fail closed" {
    _ = crypto.psa.fw_crypto_init();

    var body: [test_signed_body_len]u8 = @splat(0);
    fillBodyPattern(&body);

    var trailer: rot.rot.Trailer = undefined;
    try buildTestSignedTrailer(&body, test_signed_img_ver, &trailer);

    try std.testing.expectEqual(
        fw_err.null_ptr,
        rot.rot_api.ra8_rot_verify_image(null, test_signed_body_len, &trailer),
    );
    try std.testing.expectEqual(
        fw_err.null_ptr,
        rot.rot_api.ra8_rot_verify_image(&body, test_signed_body_len, null),
    );

    try std.testing.expect(rot.rot_api.ra8_rot_trailer_after(null, test_signed_body_len) == null);
    try std.testing.expect(rot.rot_api.ra8_rot_trailer_after(&body, 0) == null);
    try std.testing.expect(rot.rot_api.ra8_rot_trailer_after(&body, rot.rot.Format.body_max + 1) == null);
    try std.testing.expectEqual(@as(u32, 0), rot.rot_api.ra8_rot_trailer_image_version(null));
}
