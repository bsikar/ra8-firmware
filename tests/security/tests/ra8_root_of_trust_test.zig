// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_test_compat");

const k_t_body_stride: u8 = 7;
const k_t_tamper_mask: u8 = 0xA5;
const k_t_byte_mask: u8 = 0xFF;
const k_t_le32_hi_shift: u5 = 24;
const k_test_octet_bits: u5 = 8;

const k_test_rot_body_len: u32 = 64;
const k_test_rot_bad_magic: u32 = 0xDEADBEEF;
const k_test_rot_bad_ver: u32 = 0x000000FF;
const k_test_rot_siglen_hi: u32 = 65;
const k_test_rot_img_ver: u32 = 5;

const k_test_ns_hdr_off: u32 = 0x40;
const k_test_ns_magic: u32 = 0x3152534E;
const k_test_ns_body_len: u32 = 128;
const k_test_ns_tamper_off: u32 = 0x50;
const k_test_ns_lied_len: u32 = 96;

var psa_inited: bool = false;

fn ensurePsaInit() void {
    if (!psa_inited) {
        _ = c.fw_psa_crypto_init();
        psa_inited = true;
    }
}

fn readU32Le(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off]) |
        (@as(u32, buf[off + 1]) << 8) |
        (@as(u32, buf[off + 2]) << 16) |
        (@as(u32, buf[off + 3]) << k_t_le32_hi_shift);
}

fn writeU32Le(buf: []u8, off: usize, val: u32) void {
    buf[off] = @truncate(val & k_t_byte_mask);
    buf[off + 1] = @truncate((val >> 8) & k_t_byte_mask);
    buf[off + 2] = @truncate((val >> 16) & k_t_byte_mask);
    buf[off + 3] = @truncate((val >> k_t_le32_hi_shift) & k_t_byte_mask);
}

fn buildSignedTrailer(body: []const u8, out: *c.ra8_rot_trailer_t) !void {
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

    var sig: [c.k_ra8_rot_sig_bytes]u8 = @splat(0);
    var siglen: usize = 0;
    var combined: [@sizeOf(u32) + c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    for (0..@sizeOf(u32)) |i| {
        combined[i] = @truncate(k_test_rot_img_ver >> @intCast(i * k_test_octet_bits));
    }
    @memcpy(combined[@sizeOf(u32)..], &digest);

    var signed_material: [c.k_ra8_rot_digest_bytes]u8 = @splat(0);
    var bound_len: usize = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_psa_hash_compute(
        c.k_ra8_psa_alg_sha_256,
        &combined,
        combined.len,
        &signed_material,
        signed_material.len,
        &bound_len,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.fw_psa_sign_hash(
        signer,
        c.k_ra8_psa_alg_ecdsa_sha_256,
        &signed_material,
        signed_material.len,
        &sig,
        sig.len,
        &siglen,
    ));
    _ = c.fw_psa_key_destroy(signer);

    out.* = std.mem.zeroes(c.ra8_rot_trailer_t);
    out.magic = @intCast(c.k_ra8_rot_trailer_magic);
    out.version = @intCast(c.k_ra8_rot_version);
    out.img_version = k_test_rot_img_ver;
    out.body_len = @intCast(body.len);
    out.sig_len = @intCast(siglen);
    @memcpy(&out.digest, &digest);
    @memcpy(out.sig[0..siglen], sig[0..siglen]);
}

fn fillBody(body: []u8) void {
    for (body, 0..) |*b, i| {
        b.* = @truncate((i * k_t_body_stride) + 3);
    }
}

test "ra8_rot: valid signature -> launch allowed" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &trailer);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &trailer));
}

test "ra8_rot: invalid signature -> denied" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &trailer);
    trailer.sig[0] ^= k_t_byte_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_crc_mismatch), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &trailer));
}

test "ra8_rot: forged img_version -> denied" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &trailer);
    trailer.img_version +%= 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_crc_mismatch), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &trailer));
}

test "ra8_rot: tampered body (hash mismatch) -> denied" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &trailer);
    body[0] ^= k_t_tamper_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_checksum_mismatch), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &trailer));
}

test "ra8_rot: missing trailer / body -> denied" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &trailer);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rot_verify_image(&body, k_test_rot_body_len, null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rot_verify_image(null, k_test_rot_body_len, &trailer));
}

test "ra8_rot: trailer magic/version (MC/DC)" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var good: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &good);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &good));

    var bad_magic = good;
    bad_magic.magic = k_test_rot_bad_magic;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &bad_magic));

    var bad_ver = good;
    bad_ver.version = k_test_rot_bad_ver;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &bad_ver));
}

test "ra8_rot: body_len sanity/cross-check (MC/DC)" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var good: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &good);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &good));

    var zero = good;
    zero.body_len = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_rot_verify_image(&body, 0, &zero));

    var toobig = good;
    toobig.body_len = @as(u32, c.k_ra8_rot_body_max) + 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_rot_verify_image(&body, @as(u32, c.k_ra8_rot_body_max) + 1, &toobig));

    var mismatch = good;
    mismatch.body_len = k_test_rot_body_len / 2;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &mismatch));
}

test "ra8_rot: sig_len sanity (MC/DC)" {
    var body: [k_test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var good: c.ra8_rot_trailer_t = undefined;
    try buildSignedTrailer(&body, &good);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &good));

    var zero = good;
    zero.sig_len = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &zero));

    var toobig = good;
    toobig.sig_len = k_test_rot_siglen_hi;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_size), c.ra8_rot_verify_image(&body, k_test_rot_body_len, &toobig));
}

test "ra8_rot: trailer_after + root_public_key accessors" {
    ensurePsaInit();
    var image: [k_test_rot_body_len + @sizeOf(c.ra8_rot_trailer_t)]u8 align(@alignOf(c.ra8_rot_trailer_t)) =
        @splat(0);

    const at = c.ra8_rot_trailer_after(&image, k_test_rot_body_len);
    try testing.expectEqual(@intFromPtr(&image) + k_test_rot_body_len, @intFromPtr(at));

    try testing.expectEqual(@as(?*const c.ra8_rot_trailer_t, null), c.ra8_rot_trailer_after(null, k_test_rot_body_len));
    try testing.expectEqual(@as(?*const c.ra8_rot_trailer_t, null), c.ra8_rot_trailer_after(&image, 0));
    try testing.expectEqual(@as(?*const c.ra8_rot_trailer_t, null), c.ra8_rot_trailer_after(&image, @as(u32, c.k_ra8_rot_body_max) + 1));

    var key: [*c]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rot_root_public_key(&key, &len));
    try testing.expect(key != null);
    try testing.expectEqual(@as(u32, c.k_ra8_rot_pubkey_bytes), len);

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rot_root_public_key(null, &len));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_rot_root_public_key(&key, null));
}

test "ra8_rot: body_len-from-header path (genuine / tampered / lied len)" {
    var img: [k_test_ns_body_len + @sizeOf(c.ra8_rot_trailer_t)]u8 align(@alignOf(c.ra8_rot_trailer_t)) =
        @splat(0);
    fillBody(img[0..k_test_ns_body_len]);
    writeU32Le(&img, k_test_ns_hdr_off, k_test_ns_magic);
    writeU32Le(&img, k_test_ns_hdr_off + 4, k_test_ns_body_len);

    const trailer_ptr: *c.ra8_rot_trailer_t = @ptrCast(@alignCast(&img[k_test_ns_body_len]));
    try buildSignedTrailer(img[0..k_test_ns_body_len], trailer_ptr);

    const len = readU32Le(&img, k_test_ns_hdr_off + 4);
    try testing.expectEqual(k_test_ns_body_len, len);
    const trailer = c.ra8_rot_trailer_after(&img, len);
    try testing.expectEqual(@intFromPtr(&img[k_test_ns_body_len]), @intFromPtr(trailer));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_rot_verify_image(&img, len, trailer));

    img[k_test_ns_tamper_off] ^= k_t_tamper_mask;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_checksum_mismatch), c.ra8_rot_verify_image(&img, len, trailer));
    img[k_test_ns_tamper_off] ^= k_t_tamper_mask;

    const wrong = c.ra8_rot_trailer_after(&img, k_test_ns_lied_len);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_rot_verify_image(&img, k_test_ns_lied_len, wrong));
}
