// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const ra8_rot = @import("ra8_rot");
const fw_err = fw_core.err;

const t_key_id_otp: u32 = 101;
const t_key_id_dev: u32 = 202;
const t_key_id_rsip: u32 = 303;
const t_slot_id: u32 = 0;
const t_bad_magic: u32 = 0xDEADBEEF;
const t_bad_version: u32 = 2;
const t_unknown_flags: u32 = 0x00000005;

const t_byte_zero: u8 = 0x00;
const t_byte_one: u8 = 0x01;
const t_byte_erased: u8 = 0xFF;
const t_byte_sentinel: u8 = 0xA5;
const t_allow_dev_no: u8 = 0;
const t_allow_dev_yes: u8 = 1;
const t_allow_dev_bogus: u8 = 2;
const t_scalar_last_idx: usize = 31;
const t_scalar_first_idx: usize = 0;

const p256_order_be = [ra8_rot.enc_key.Size.privkey_bytes]u8{
    0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
    0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xBC, 0xE6, 0xFA, 0xAD, 0xA7, 0x17,
    0x9E, 0x84, 0xF3, 0xB9, 0xCA, 0xC2, 0xFC, 0x63, 0x25, 0x51,
};

const valid_scalar_otp = [ra8_rot.enc_key.Size.privkey_bytes]u8{
    0x2A, 0x19, 0x4B, 0x7C, 0x8D, 0x9E, 0xAF, 0x01, 0x12, 0x23, 0x34,
    0x45, 0x56, 0x67, 0x78, 0x89, 0x9A, 0xAB, 0xBC, 0xCD, 0xDE, 0xEF,
    0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80, 0x90, 0xA1,
};

const valid_scalar_dev = [ra8_rot.enc_key.Size.privkey_bytes]u8{
    0x55, 0x11, 0x22, 0x33, 0x44, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB,
    0xCC, 0xDD, 0xEE, 0x0F, 0x1E, 0x2D, 0x3C, 0x4B, 0x5A, 0x69, 0x78,
    0x87, 0x96, 0xA5, 0xB4, 0xC3, 0xD2, 0xE1, 0xF0, 0x13, 0x27,
};

const fp_otp = [ra8_rot.enc_key.Size.fingerprint_bytes]u8{
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C,
};

const fp_dev = [ra8_rot.enc_key.Size.fingerprint_bytes]u8{
    0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0xDA, 0xDB, 0xDC,
};

var mock_rsip_err: fw_err.Err = fw_err.not_supported;
var mock_rsip_slot: ra8_rot.enc_key.Slot = .{};
var mock_otp_err: fw_err.Err = fw_err.not_found;
var mock_otp_rec: ra8_rot.enc_key.Record = .{};
var mock_dev_err: fw_err.Err = fw_err.not_found;
var mock_dev_rec: ra8_rot.enc_key.Record = .{};

fn mockReadRsip(_: u32, out_slot: ?*ra8_rot.enc_key.Slot) callconv(.c) fw_err.Err {
    if (out_slot == null) return fw_err.null_ptr;
    if (mock_rsip_err == fw_err.ok) out_slot.?.* = mock_rsip_slot;
    return mock_rsip_err;
}

fn mockReadOtp(out_record: ?*ra8_rot.enc_key.Record) callconv(.c) fw_err.Err {
    if (out_record == null) return fw_err.null_ptr;
    if (mock_otp_err == fw_err.ok) out_record.?.* = mock_otp_rec;
    return mock_otp_err;
}

fn mockReadDev(out_record: ?*ra8_rot.enc_key.Record) callconv(.c) fw_err.Err {
    if (out_record == null) return fw_err.null_ptr;
    if (mock_dev_err == fw_err.ok) out_record.?.* = mock_dev_rec;
    return mock_dev_err;
}

fn allBytesEq(bytes: []const u8, value: u8) bool {
    for (bytes) |b| {
        if (b != value) return false;
    }
    return true;
}

test "ra8_dfu_enc_key: P-256 scalar bounds (MC/DC)" {
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(&valid_scalar_otp));

    var one: [ra8_rot.enc_key.Size.privkey_bytes]u8 = @splat(0);
    one[t_scalar_last_idx] = t_byte_one;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(&one));

    var n_minus_1 = p256_order_be;
    n_minus_1[t_scalar_last_idx] -%= 1;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(&n_minus_1));

    const all_zero: [ra8_rot.enc_key.Size.privkey_bytes]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(&all_zero));

    const all_ff: [ra8_rot.enc_key.Size.privkey_bytes]u8 = @splat(t_byte_erased);
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(&all_ff));

    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(&p256_order_be));

    var n_plus_1 = p256_order_be;
    n_plus_1[t_scalar_last_idx] +%= 1;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_validate_scalar(&n_plus_1));
}

test "ra8_dfu_enc_key: record seal + validation (MC/DC)" {
    var rec: ra8_rot.enc_key.Record = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_validate(null));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256,
        &valid_scalar_otp,
        &fp_otp,
        null,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256,
        null,
        &fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256,
        &valid_scalar_otp,
        null,
        &rec,
    ));

    try testing.expectEqual(@as(fw_err.Err, fw_err.not_found), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_validate(&rec));
    @memset(std.mem.asBytes(&rec), t_byte_erased);
    try testing.expectEqual(@as(fw_err.Err, fw_err.not_found), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_validate(&rec));

    @memset(std.mem.asBytes(&rec), t_byte_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.none,
        &valid_scalar_otp,
        &fp_otp,
        &rec,
    ));
    try testing.expect(allBytesEq(std.mem.asBytes(&rec), 0));
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        t_unknown_flags,
        &valid_scalar_otp,
        &fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256,
        &p256_order_be,
        &fp_otp,
        &rec,
    ));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256,
        &valid_scalar_otp,
        &fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_validate(&rec));

    var bad = rec;
    bad.magic = t_bad_magic;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_validate(&bad));

    bad = rec;
    bad.version = t_bad_version;
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_validate(&bad));

    bad = rec;
    bad.secret_scalar[t_scalar_first_idx] ^= t_byte_one;
    try testing.expectEqual(@as(fw_err.Err, fw_err.crc_mismatch), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_validate(&bad));

    ra8_rot.enc_key_api.ra8_dfu_enc_key_record_zeroize(&rec);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_record_zeroize(&bad);
}

test "ra8_dfu_enc_key: default provider OTP provision + read + zeroize" {
    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
    const prov = ra8_rot.enc_key_api.ra8_dfu_enc_key_default_provider();
    try testing.expectEqual(t_allow_dev_no, prov.*.allow_dev);
    try testing.expect(prov.*.read_dev == null);

    var slot: ra8_rot.enc_key.Slot = .{};
    @memset(std.mem.asBytes(&slot), t_byte_sentinel);
    try testing.expectEqual(@as(fw_err.Err, fw_err.not_found), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(prov, t_slot_id, &slot));
    try testing.expect(allBytesEq(std.mem.asBytes(&slot), 0));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_provision_otp(null));
    const blank_rec: ra8_rot.enc_key.Record = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.validation_failed), ra8_rot.enc_key_api.ra8_dfu_enc_key_provision_otp(&blank_rec));

    var rec: ra8_rot.enc_key.Record = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256,
        &valid_scalar_otp,
        &fp_otp,
        &rec,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_provision_otp(&rec));
    try testing.expectEqual(@as(fw_err.Err, fw_err.exists), ra8_rot.enc_key_api.ra8_dfu_enc_key_provision_otp(&rec));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(prov, t_slot_id, &slot));
    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.enc_key.Backend.otp)), slot.backend);
    try testing.expectEqual(t_key_id_otp, slot.key_id);
    try testing.expectEqual(@as(u32, ra8_rot.enc_key.Flags.ecies_p256), slot.flags);
    try testing.expectEqualSlices(u8, &valid_scalar_otp, &slot.secret_scalar);
    try testing.expectEqualSlices(u8, &fp_otp, &slot.pub_fingerprint);

    ra8_rot.enc_key_api.ra8_dfu_enc_key_zeroize(null);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_record_zeroize(null);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_zeroize(&slot);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_record_zeroize(&rec);
    try testing.expect(allBytesEq(std.mem.asBytes(&slot), t_byte_zero));
    try testing.expect(allBytesEq(std.mem.asBytes(&rec), t_byte_zero));

    ra8_rot.enc_key_api.ra8_dfu_enc_key_reset_host_otp();
}

test "ra8_dfu_enc_key: provider hierarchy + fail-closed (MC/DC)" {
    var slot: ra8_rot.enc_key.Slot = .{};
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(null, t_slot_id, &slot));

    var prov: ra8_rot.enc_key_api.Provider = std.mem.zeroInit(ra8_rot.enc_key_api.Provider, .{});
    prov.read_rsip = mockReadRsip;
    prov.read_otp = mockReadOtp;
    prov.read_dev = mockReadDev;
    prov.allow_dev = t_allow_dev_yes;
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, null));

    prov.allow_dev = t_allow_dev_bogus;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));
    prov.allow_dev = t_allow_dev_yes;

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256,
        &valid_scalar_otp,
        &fp_otp,
        &mock_otp_rec,
    ));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_dev,
        ra8_rot.enc_key.Flags.ecies_p256 | ra8_rot.enc_key.Flags.dev_only,
        &valid_scalar_dev,
        &fp_dev,
        &mock_dev_rec,
    ));

    mock_rsip_slot = .{};
    mock_rsip_slot.backend = @intCast(@backingInt(ra8_rot.enc_key.Backend.rsip_slot));
    mock_rsip_slot.key_id = t_key_id_rsip;
    mock_rsip_slot.flags = @intCast(ra8_rot.enc_key.Flags.ecies_p256);
    mock_rsip_err = fw_err.ok;
    mock_otp_err = fw_err.ok;
    mock_dev_err = fw_err.ok;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));
    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.enc_key.Backend.rsip_slot)), slot.backend);
    try testing.expectEqual(t_key_id_rsip, slot.key_id);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_zeroize(&slot);

    mock_rsip_err = fw_err.hw_error;
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));

    mock_rsip_err = fw_err.not_supported;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));
    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.enc_key.Backend.otp)), slot.backend);
    try testing.expectEqual(t_key_id_otp, slot.key_id);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_zeroize(&slot);

    mock_otp_rec.secret_scalar[t_scalar_first_idx] ^= t_byte_one;
    try testing.expectEqual(@as(fw_err.Err, fw_err.crc_mismatch), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));
    mock_otp_rec.secret_scalar[t_scalar_first_idx] ^= t_byte_one;

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_record_seal(
        t_key_id_otp,
        ra8_rot.enc_key.Flags.ecies_p256 | ra8_rot.enc_key.Flags.dev_only,
        &valid_scalar_otp,
        &fp_otp,
        &mock_otp_rec,
    ));
    prov.allow_dev = t_allow_dev_no;
    try testing.expectEqual(@as(fw_err.Err, fw_err.access_denied), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));

    @memset(std.mem.asBytes(&mock_otp_rec), t_byte_erased);
    try testing.expectEqual(@as(fw_err.Err, fw_err.not_found), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));

    prov.allow_dev = t_allow_dev_yes;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), ra8_rot.enc_key_api.ra8_dfu_enc_key_load(&prov, t_slot_id, &slot));
    try testing.expectEqual(@as(u8, @backingInt(ra8_rot.enc_key.Backend.dev_key)), slot.backend);
    try testing.expectEqual(t_key_id_dev, slot.key_id);
    try testing.expectEqualSlices(u8, &valid_scalar_dev, &slot.secret_scalar);

    ra8_rot.enc_key_api.ra8_dfu_enc_key_zeroize(&slot);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_record_zeroize(&mock_otp_rec);
    ra8_rot.enc_key_api.ra8_dfu_enc_key_record_zeroize(&mock_dev_rec);
}
