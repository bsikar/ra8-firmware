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

const t_body_stride: u8 = 7;
const t_tamper_mask: u8 = 0xA5;
const t_byte_mask: u8 = 0xFF;
const t_le32_hi_shift: u5 = 24;
const test_octet_bits: u5 = 8;

const test_rot_body_len: u32 = 64;
const test_rot_bad_magic: u32 = 0xDEADBEEF;
const test_rot_bad_ver: u32 = 0x000000FF;
const test_rot_siglen_hi: u32 = 65;
const test_rot_img_ver: u32 = 5;

const test_ns_hdr_off: u32 = 0x40;
const test_ns_magic: u32 = 0x3152534E;
const test_ns_body_len: u32 = 128;
const test_ns_tamper_off: u32 = 0x50;
const test_ns_lied_len: u32 = 96;

var psa_inited: bool = false;

fn ensurePsaInit() void {
    if (!psa_inited) {
        _ = psa.fw_crypto_init();
        psa_inited = true;
    }
}

fn readU32Le(buf: []const u8, off: usize) u32 {
    return @as(u32, buf[off]) |
        (@as(u32, buf[off + 1]) << 8) |
        (@as(u32, buf[off + 2]) << 16) |
        (@as(u32, buf[off + 3]) << t_le32_hi_shift);
}

fn writeU32Le(buf: []u8, off: usize, val: u32) void {
    buf[off] = @truncate(val & t_byte_mask);
    buf[off + 1] = @truncate((val >> 8) & t_byte_mask);
    buf[off + 2] = @truncate((val >> 16) & t_byte_mask);
    buf[off + 3] = @truncate((val >> t_le32_hi_shift) & t_byte_mask);
}

fn buildSignedTrailer(body: []const u8, out: *ra8_rot.rot.Trailer) !void {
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

    var sig: [ra8_rot.rot.Size.sig_bytes]u8 = @splat(0);
    var siglen: usize = 0;
    var combined: [@sizeOf(u32) + ra8_rot.rot.Size.digest_bytes]u8 = @splat(0);
    for (0..@sizeOf(u32)) |i| {
        combined[i] = @truncate(test_rot_img_ver >> @intCast(i * test_octet_bits));
    }
    @memcpy(combined[@sizeOf(u32)..], &digest);

    var signed_material: [ra8_rot.rot.Size.digest_bytes]u8 = @splat(0);
    var bound_len: usize = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), psa.fw_psa_hash_compute(
        @backingInt(vocab.Alg.sha_256),
        &combined,
        combined.len,
        &signed_material,
        signed_material.len,
        &bound_len,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), psa.fw_psa_sign_hash(
        signer,
        @backingInt(vocab.Alg.ecdsa_sha_256),
        &signed_material,
        signed_material.len,
        &sig,
        sig.len,
        &siglen,
    ));
    _ = psa.fw_psa_key_destroy(signer);

    out.* = std.mem.zeroInit(ra8_rot.rot.Trailer, .{});
    out.magic = @intCast(ra8_rot.rot.Format.trailer_magic);
    out.version = @intCast(ra8_rot.rot.Format.version);
    out.img_version = test_rot_img_ver;
    out.body_len = @intCast(body.len);
    out.sig_len = @intCast(siglen);
    @memcpy(&out.digest, &digest);
    @memcpy(out.sig[0..siglen], sig[0..siglen]);
}

fn fillBody(body: []u8) void {
    for (body, 0..) |*b, i| {
        b.* = @truncate((i * t_body_stride) + 3);
    }
}

test "ra8_rot: valid signature -> launch allowed" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &trailer);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &trailer));
}

test "ra8_rot: invalid signature -> denied" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &trailer);
    trailer.sig[0] ^= t_byte_mask;
    try testing.expectEqual(@as(fw_err.Err, fw_err.crc_mismatch), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &trailer));
}

test "ra8_rot: forged img_version -> denied" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &trailer);
    trailer.img_version +%= 1;
    try testing.expectEqual(@as(fw_err.Err, fw_err.crc_mismatch), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &trailer));
}

test "ra8_rot: tampered body (hash mismatch) -> denied" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &trailer);
    body[0] ^= t_tamper_mask;
    try testing.expectEqual(@as(fw_err.Err, fw_err.checksum_mismatch), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &trailer));
}

test "ra8_rot: missing trailer / body -> denied" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var trailer: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &trailer);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.rot_api.ra8_rot_verify_image(null, test_rot_body_len, &trailer));
}

test "ra8_rot: trailer magic/version (MC/DC)" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var good: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &good);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &good));

    var bad_magic = good;
    bad_magic.magic = test_rot_bad_magic;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &bad_magic));

    var bad_ver = good;
    bad_ver.version = test_rot_bad_ver;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &bad_ver));
}

test "ra8_rot: body_len sanity/cross-check (MC/DC)" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var good: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &good);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &good));

    var zero = good;
    zero.body_len = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.rot_api.ra8_rot_verify_image(&body, 0, &zero));

    var toobig = good;
    toobig.body_len = @as(u32, ra8_rot.rot.Format.body_max) + 1;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.rot_api.ra8_rot_verify_image(&body, @as(u32, ra8_rot.rot.Format.body_max) + 1, &toobig));

    var mismatch = good;
    mismatch.body_len = test_rot_body_len / 2;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &mismatch));
}

test "ra8_rot: sig_len sanity (MC/DC)" {
    var body: [test_rot_body_len]u8 = undefined;
    fillBody(&body);
    var good: ra8_rot.rot.Trailer = undefined;
    try buildSignedTrailer(&body, &good);
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &good));

    var zero = good;
    zero.sig_len = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &zero));

    var toobig = good;
    toobig.sig_len = test_rot_siglen_hi;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_size), ra8_rot.rot_api.ra8_rot_verify_image(&body, test_rot_body_len, &toobig));
}

test "ra8_rot: trailer_after + root_public_key accessors" {
    ensurePsaInit();
    var image: [test_rot_body_len + @sizeOf(ra8_rot.rot.Trailer)]u8 align(@alignOf(ra8_rot.rot.Trailer)) =
        @splat(0);

    const at = ra8_rot.rot_api.ra8_rot_trailer_after(&image, test_rot_body_len);
    try testing.expectEqual(@intFromPtr(&image) + test_rot_body_len, @intFromPtr(at));

    try testing.expectEqual(@as(?*const ra8_rot.rot.Trailer, null), ra8_rot.rot_api.ra8_rot_trailer_after(null, test_rot_body_len));
    try testing.expectEqual(@as(?*const ra8_rot.rot.Trailer, null), ra8_rot.rot_api.ra8_rot_trailer_after(&image, 0));
    try testing.expectEqual(@as(?*const ra8_rot.rot.Trailer, null), ra8_rot.rot_api.ra8_rot_trailer_after(&image, @as(u32, ra8_rot.rot.Format.body_max) + 1));

    var key: ?[*]const u8 = null;
    var len: u32 = 0;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.rot_api.ra8_rot_root_public_key(&key, &len));
    try testing.expect(key != null);
    try testing.expectEqual(@as(u32, ra8_rot.rot.Size.pubkey_bytes), len);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.rot_api.ra8_rot_root_public_key(null, &len));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.rot_api.ra8_rot_root_public_key(&key, null));
}

test "ra8_rot: body_len-from-header path (genuine / tampered / lied len)" {
    var img: [test_ns_body_len + @sizeOf(ra8_rot.rot.Trailer)]u8 align(@alignOf(ra8_rot.rot.Trailer)) =
        @splat(0);
    fillBody(img[0..test_ns_body_len]);
    writeU32Le(&img, test_ns_hdr_off, test_ns_magic);
    writeU32Le(&img, test_ns_hdr_off + 4, test_ns_body_len);

    const trailer_ptr: *ra8_rot.rot.Trailer = @ptrCast(@alignCast(&img[test_ns_body_len]));
    try buildSignedTrailer(img[0..test_ns_body_len], trailer_ptr);

    const len = readU32Le(&img, test_ns_hdr_off + 4);
    try testing.expectEqual(test_ns_body_len, len);
    const trailer = ra8_rot.rot_api.ra8_rot_trailer_after(&img, len);
    try testing.expectEqual(@intFromPtr(&img[test_ns_body_len]), @intFromPtr(trailer));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.rot_api.ra8_rot_verify_image(&img, len, trailer));

    img[test_ns_tamper_off] ^= t_tamper_mask;
    try testing.expectEqual(@as(fw_err.Err, fw_err.checksum_mismatch), ra8_rot.rot_api.ra8_rot_verify_image(&img, len, trailer));
    img[test_ns_tamper_off] ^= t_tamper_mask;

    const wrong = ra8_rot.rot_api.ra8_rot_trailer_after(&img, test_ns_lied_len);
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.rot_api.ra8_rot_verify_image(&img, test_ns_lied_len, wrong));
}
