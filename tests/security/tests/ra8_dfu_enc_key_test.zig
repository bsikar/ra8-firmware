// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const c = @import("security_test_compat");

const k_t_key_id_otp: u32 = 101;
const k_t_key_id_dev: u32 = 202;
const k_t_key_id_rsip: u32 = 303;
const k_t_slot_id: u32 = 0;
const k_t_bad_magic: u32 = 0xDEADBEEF;
const k_t_bad_version: u32 = 2;
const k_t_unknown_flags: u32 = 0x00000005;

const k_t_byte_zero: u8 = 0x00;
const k_t_byte_one: u8 = 0x01;
const k_t_byte_erased: u8 = 0xFF;
const k_t_byte_sentinel: u8 = 0xA5;
const k_t_allow_dev_no: u8 = 0;
const k_t_allow_dev_yes: u8 = 1;
const k_t_allow_dev_bogus: u8 = 2;
const k_t_scalar_last_idx: usize = 31;
const k_t_scalar_first_idx: usize = 0;

const k_p256_order_be = [c.k_ra8_dfu_enc_privkey_bytes]u8{
    0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17,
    0x9E, 0x84, 0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x51,
};

const k_valid_scalar_otp = [c.k_ra8_dfu_enc_privkey_bytes]u8{
    0x2A, 0x19, 0x4B, 0x7C, 0x8D, 0x9E, 0xAF, 0x01, 0x12, 0x23, 0x34,
    0x45, 0x56, 0x67, 0x78, 0x89, 0x9A, 0xAB, 0xBC, 0xCD, 0xDE, 0xEF,
    0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA1,
};

const k_valid_scalar_dev = [c.k_ra8_dfu_enc_privkey_bytes]u8{
    0x55, 0x11, 0x22, 0x33, 0x44, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB,
    0xCC, 0xDD, 0xEE, 0x0F, 0x1E, 0x2D, 0x3C, 0x4B, 0x5A, 0x69, 0x78,
    0x87, 0x96, 0xA5, 0xB4, 0xC3, 0xD2, 0xE1, 0xF0, 0x13, 0x27,
};

const k_fp_otp = [c.k_ra8_dfu_enc_fingerprint_bytes]u8{
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C,
};

const k_fp_dev = [c.k_ra8_dfu_enc_fingerprint_bytes]u8{
    0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xDB, 0xDC,
};

var s_mock_rsip_err: c.ra8_err_t = c.k_ra8_err_not_supported;
var s_mock_rsip_slot: c.ra8_dfu_enc_key_slot_t = std.mem.zeroes(c.ra8_dfu_enc_key_slot_t);
var s_mock_otp_err: c.ra8_err_t = c.k_ra8_err_not_found;
var s_mock_otp_rec: c.ra8_dfu_enc_key_record_t = std.mem.zeroes(c.ra8_dfu_enc_key_record_t);
var s_mock_dev_err: c.ra8_err_t = c.k_ra8_err_not_found;
var s_mock_dev_rec: c.ra8_dfu_enc_key_record_t = std.mem.zeroes(c.ra8_dfu_enc_key_record_t);

fn mockReadRsip(_: u32, out_slot: [*c]c.ra8_dfu_enc_key_slot_t) callconv(.c) c.ra8_err_t {
    if (out_slot == null) return c.k_ra8_err_null_ptr;
    if (s_mock_rsip_err == c.k_ra8_ok) out_slot.* = s_mock_rsip_slot;
    return s_mock_rsip_err;
}

fn mockReadOtp(out_record: [*c]c.ra8_dfu_enc_key_record_t) callconv(.c) c.ra8_err_t {
    if (out_record == null) return c.k_ra8_err_null_ptr;
    if (s_mock_otp_err == c.k_ra8_ok) out_record.* = s_mock_otp_rec;
    return s_mock_otp_err;
}

fn mockReadDev(out_record: [*c]c.ra8_dfu_enc_key_record_t) callconv(.c) c.ra8_err_t {
    if (out_record == null) return c.k_ra8_err_null_ptr;
    if (s_mock_dev_err == c.k_ra8_ok) out_record.* = s_mock_dev_rec;
    return s_mock_dev_err;
}

fn allBytesEq(bytes: []const u8, value: u8) bool {
    for (bytes) |b| {
        if (b != value) return false;
    }
    return true;
}

test "ra8_dfu_enc_key: P-256 scalar bounds (MC/DC)" {
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_validate_scalar(null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_validate_scalar(&k_valid_scalar_otp));

    var one: [c.k_ra8_dfu_enc_privkey_bytes]u8 = @splat(0);
    one[k_t_scalar_last_idx] = k_t_byte_one;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_validate_scalar(&one));

    var n_minus_1 = k_p256_order_be;
    n_minus_1[k_t_scalar_last_idx] -%= 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_validate_scalar(&n_minus_1));

    const all_zero: [c.k_ra8_dfu_enc_privkey_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_validate_scalar(&all_zero));

    const all_ff: [c.k_ra8_dfu_enc_privkey_bytes]u8 = @splat(k_t_byte_erased);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_validate_scalar(&all_ff));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_validate_scalar(&k_p256_order_be));

    var n_plus_1 = k_p256_order_be;
    n_plus_1[k_t_scalar_last_idx] +%= 1;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_validate_scalar(&n_plus_1));
}

test "ra8_dfu_enc_key: record seal + validation (MC/DC)" {
    var rec = std.mem.zeroes(c.ra8_dfu_enc_key_record_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_record_validate(null));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        &k_valid_scalar_otp,
        &k_fp_otp,
        null,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        null,
        &k_fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        &k_valid_scalar_otp,
        null,
        &rec,
    ));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_dfu_enc_key_record_validate(&rec));
    @memset(std.mem.asBytes(&rec), k_t_byte_erased);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_dfu_enc_key_record_validate(&rec));

    @memset(std.mem.asBytes(&rec), k_t_byte_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_none,
        &k_valid_scalar_otp,
        &k_fp_otp,
        &rec,
    ));
    try testing.expect(allBytesEq(std.mem.asBytes(&rec), k_t_byte_sentinel));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        k_t_unknown_flags,
        &k_valid_scalar_otp,
        &k_fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        &k_p256_order_be,
        &k_fp_otp,
        &rec,
    ));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        &k_valid_scalar_otp,
        &k_fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_record_validate(&rec));

    var bad = rec;
    bad.magic = k_t_bad_magic;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_record_validate(&bad));

    bad = rec;
    bad.version = k_t_bad_version;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_record_validate(&bad));

    bad = rec;
    bad.priv_scalar[k_t_scalar_first_idx] ^= k_t_byte_one;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_crc_mismatch), c.ra8_dfu_enc_key_record_validate(&bad));

    c.ra8_dfu_enc_key_record_zeroize(&rec);
    c.ra8_dfu_enc_key_record_zeroize(&bad);
}

test "ra8_dfu_enc_key: default provider OTP provision + read + zeroize" {
    c.ra8_dfu_enc_key_reset_host_otp();
    const prov = c.ra8_dfu_enc_key_default_provider();
    try testing.expect(prov != null);
    try testing.expectEqual(k_t_allow_dev_no, prov.*.allow_dev);
    try testing.expect(prov.*.read_dev == null);

    var slot = std.mem.zeroes(c.ra8_dfu_enc_key_slot_t);
    @memset(std.mem.asBytes(&slot), k_t_byte_sentinel);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_dfu_enc_key_load(prov, k_t_slot_id, &slot));
    try testing.expect(allBytesEq(std.mem.asBytes(&slot), k_t_byte_sentinel));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_provision_otp(null));
    const blank_rec = std.mem.zeroes(c.ra8_dfu_enc_key_record_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_validation_failed), c.ra8_dfu_enc_key_provision_otp(&blank_rec));

    var rec = std.mem.zeroes(c.ra8_dfu_enc_key_record_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        &k_valid_scalar_otp,
        &k_fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_provision_otp(&rec));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_exists), c.ra8_dfu_enc_key_provision_otp(&rec));

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_load(prov, k_t_slot_id, &slot));
    try testing.expectEqual(@as(u8, c.k_ra8_dfu_enc_backend_otp), slot.backend);
    try testing.expectEqual(k_t_key_id_otp, slot.key_id);
    try testing.expectEqual(@as(u32, c.k_ra8_dfu_enc_flag_ecies_p256), slot.flags);
    try testing.expectEqualSlices(u8, &k_valid_scalar_otp, &slot.priv_scalar);
    try testing.expectEqualSlices(u8, &k_fp_otp, &slot.pub_fingerprint);

    c.ra8_dfu_enc_key_zeroize(null);
    c.ra8_dfu_enc_key_record_zeroize(null);
    c.ra8_dfu_enc_key_zeroize(&slot);
    c.ra8_dfu_enc_key_record_zeroize(&rec);
    try testing.expect(allBytesEq(std.mem.asBytes(&slot), k_t_byte_zero));
    try testing.expect(allBytesEq(std.mem.asBytes(&rec), k_t_byte_zero));

    c.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_enc_key: provider hierarchy + fail-closed (MC/DC)" {
    var slot = std.mem.zeroes(c.ra8_dfu_enc_key_slot_t);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_load(null, k_t_slot_id, &slot));

    var prov = std.mem.zeroes(c.ra8_dfu_enc_key_provider_t);
    prov.read_rsip = mockReadRsip;
    prov.read_otp = mockReadOtp;
    prov.read_dev = mockReadDev;
    prov.allow_dev = k_t_allow_dev_yes;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, null));

    prov.allow_dev = k_t_allow_dev_bogus;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
    prov.allow_dev = k_t_allow_dev_yes;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256,
        &k_valid_scalar_otp,
        &k_fp_otp,
        &s_mock_otp_rec,
    ));
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_dev,
        c.k_ra8_dfu_enc_flag_ecies_p256 | c.k_ra8_dfu_enc_flag_dev_only,
        &k_valid_scalar_dev,
        &k_fp_dev,
        &s_mock_dev_rec,
    ));

    s_mock_rsip_slot = std.mem.zeroes(c.ra8_dfu_enc_key_slot_t);
    s_mock_rsip_slot.backend = @intCast(c.k_ra8_dfu_enc_backend_rsip_slot);
    s_mock_rsip_slot.key_id = k_t_key_id_rsip;
    s_mock_rsip_slot.flags = @intCast(c.k_ra8_dfu_enc_flag_ecies_p256);
    s_mock_rsip_err = c.k_ra8_ok;
    s_mock_otp_err = c.k_ra8_ok;
    s_mock_dev_err = c.k_ra8_ok;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
    try testing.expectEqual(@as(u8, c.k_ra8_dfu_enc_backend_rsip_slot), slot.backend);
    try testing.expectEqual(k_t_key_id_rsip, slot.key_id);
    c.ra8_dfu_enc_key_zeroize(&slot);

    s_mock_rsip_err = c.k_ra8_err_hw_error;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_hw_error), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));

    s_mock_rsip_err = c.k_ra8_err_not_supported;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
    try testing.expectEqual(@as(u8, c.k_ra8_dfu_enc_backend_otp), slot.backend);
    try testing.expectEqual(k_t_key_id_otp, slot.key_id);
    c.ra8_dfu_enc_key_zeroize(&slot);

    s_mock_otp_rec.priv_scalar[k_t_scalar_first_idx] ^= k_t_byte_one;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_crc_mismatch), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
    s_mock_otp_rec.priv_scalar[k_t_scalar_first_idx] ^= k_t_byte_one;

    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_record_seal(
        k_t_key_id_otp,
        c.k_ra8_dfu_enc_flag_ecies_p256 | c.k_ra8_dfu_enc_flag_dev_only,
        &k_valid_scalar_otp,
        &k_fp_otp,
        &s_mock_otp_rec,
    ));
    prov.allow_dev = k_t_allow_dev_no;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_access_denied), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));

    @memset(std.mem.asBytes(&s_mock_otp_rec), k_t_byte_erased);
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_found), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));

    prov.allow_dev = k_t_allow_dev_yes;
    try testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
    try testing.expectEqual(@as(u8, c.k_ra8_dfu_enc_backend_dev_key), slot.backend);
    try testing.expectEqual(k_t_key_id_dev, slot.key_id);
    try testing.expectEqualSlices(u8, &k_valid_scalar_dev, &slot.priv_scalar);

    c.ra8_dfu_enc_key_zeroize(&slot);
    c.ra8_dfu_enc_key_record_zeroize(&s_mock_otp_rec);
    c.ra8_dfu_enc_key_record_zeroize(&s_mock_dev_rec);
}
