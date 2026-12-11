//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure unit tests for the DFU device image-decryption key domain logic:
//! NIST P-256 scalar bounds, 64-byte sealed record validation, CRC32 check,
//! blank detection, and volatile zeroization.

const std = @import("std");
const enc = @import("enc_key");

fn sampleScalar() [enc.Size.privkey_bytes]u8 {
    // Deterministic valid NIST P-256 scalar strictly inside [1, n - 1].
    return .{
        0x3B, 0x11, 0x42, 0x55, 0x7A, 0x89, 0x01, 0xCE,
        0x44, 0x22, 0x99, 0x10, 0xAB, 0xCD, 0xEF, 0x01,
        0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0,
        0xFE, 0xDC, 0xBA, 0x98, 0x76, 0x54, 0x32, 0x10,
    };
}

fn sampleFingerprint() [enc.Size.fingerprint_bytes]u8 {
    return .{ 0x10, 0x21, 0x32, 0x43, 0x54, 0x65, 0x76, 0x87, 0x98, 0xA9, 0xBA, 0xCB };
}

test "P-256 scalar validation accepts 1, typical scalar, and n - 1" {
    var one: [enc.Size.privkey_bytes]u8 = @splat(0);
    one[enc.Size.privkey_bytes - 1] = 1;
    try std.testing.expect(enc.isValidP256Scalar(&one));

    const typical = sampleScalar();
    try std.testing.expect(enc.isValidP256Scalar(&typical));

    var n_minus_1 = enc.p256_order_be;
    n_minus_1[enc.Size.privkey_bytes - 1] -= 1;
    try std.testing.expect(enc.isValidP256Scalar(&n_minus_1));
}

test "P-256 scalar validation rejects 0, all-FF, n, and n + 1" {
    const all_zero: [enc.Size.privkey_bytes]u8 = @splat(0x00);
    try std.testing.expect(!enc.isValidP256Scalar(&all_zero));

    const all_ff: [enc.Size.privkey_bytes]u8 = @splat(0xFF);
    try std.testing.expect(!enc.isValidP256Scalar(&all_ff));

    try std.testing.expect(!enc.isValidP256Scalar(&enc.p256_order_be));

    var n_plus_1 = enc.p256_order_be;
    n_plus_1[enc.Size.privkey_bytes - 1] += 1;
    try std.testing.expect(!enc.isValidP256Scalar(&n_plus_1));

    // Leading bytes match n through byte 30, final byte exceeds n[31].
    var near_max = enc.p256_order_be;
    near_max[enc.Size.privkey_bytes - 1] = 0xFF;
    try std.testing.expect(!enc.isValidP256Scalar(&near_max));
}

test "IEEE CRC32 matches the canonical 123456789 check vector" {
    try std.testing.expectEqual(@as(u32, 0xCBF4_3926), enc.crc32("123456789"));
    try std.testing.expectEqual(@as(u32, 0x0000_0000), enc.crc32(""));
}

test "sealed record passes validation and populates slot metadata" {
    const scalar = sampleScalar();
    const fp = sampleFingerprint();
    const rec = enc.sealRecord(42, enc.Flags.ecies_p256, &scalar, &fp) orelse
        return error.SealFailed;

    try std.testing.expectEqual(enc.RecordVerdict.ok, enc.validateRecord(&rec));
    try std.testing.expectEqual(enc.Format.record_magic, rec.magic);
    try std.testing.expectEqual(enc.Format.record_version, rec.version);
    try std.testing.expectEqual(@as(u32, 42), rec.key_id);
    // Golden CRC32 parity vector shared with scripts/secrets/test_dfu_enc_key_provision.py.
    try std.testing.expectEqual(@as(u32, 0x7FA2_6CE3), rec.crc32);

    const slot = enc.slotFromRecord(&rec, .otp);
    try std.testing.expectEqual(@backingInt(enc.Backend.otp), slot.backend);
    try std.testing.expectEqual(@as(u32, 42), slot.key_id);
    try std.testing.expectEqualSlices(u8, &scalar, &slot.priv_scalar);
    try std.testing.expectEqualSlices(u8, &fp, &slot.pub_fingerprint);
}

test "blank all-FF and all-00 records are reported as blank" {
    var erased_bytes: [enc.Size.record_bytes]u8 align(@alignOf(enc.Record)) = @splat(0xFF);
    const erased_rec: *const enc.Record = @ptrCast(&erased_bytes);
    try std.testing.expectEqual(enc.RecordVerdict.blank, enc.validateRecord(erased_rec));

    var zero_bytes: [enc.Size.record_bytes]u8 align(@alignOf(enc.Record)) = @splat(0x00);
    const zero_rec: *const enc.Record = @ptrCast(&zero_bytes);
    try std.testing.expectEqual(enc.RecordVerdict.blank, enc.validateRecord(zero_rec));
}

test "record validation rejects bad magic, version, flags, CRC, and scalar" {
    const scalar = sampleScalar();
    const fp = sampleFingerprint();
    const good = enc.sealRecord(1, enc.Flags.ecies_p256, &scalar, &fp).?;

    var bad_magic = good;
    bad_magic.magic ^= 1;
    try std.testing.expectEqual(enc.RecordVerdict.malformed, enc.validateRecord(&bad_magic));

    var bad_ver = good;
    bad_ver.version = enc.Format.record_version + 1;
    try std.testing.expectEqual(enc.RecordVerdict.malformed, enc.validateRecord(&bad_ver));

    var no_alg = good;
    no_alg.flags = enc.Flags.none;
    no_alg.crc32 = enc.recordCrc(&no_alg);
    try std.testing.expectEqual(enc.RecordVerdict.malformed, enc.validateRecord(&no_alg));

    var unknown_flag = good;
    unknown_flag.flags = enc.Flags.ecies_p256 | 0x0000_0004;
    unknown_flag.crc32 = enc.recordCrc(&unknown_flag);
    try std.testing.expectEqual(enc.RecordVerdict.malformed, enc.validateRecord(&unknown_flag));

    var bad_crc = good;
    bad_crc.priv_scalar[0] ^= 0x80;
    try std.testing.expectEqual(enc.RecordVerdict.bad_crc, enc.validateRecord(&bad_crc));

    // Re-CRC a record whose scalar is out of curve range (scalar == n): must still fail!
    var bad_scalar = good;
    bad_scalar.priv_scalar = enc.p256_order_be;
    bad_scalar.crc32 = enc.recordCrc(&bad_scalar);
    try std.testing.expectEqual(enc.RecordVerdict.bad_scalar, enc.validateRecord(&bad_scalar));
}

test "sealRecord refuses invalid flags or invalid P-256 scalar" {
    const scalar = sampleScalar();
    const fp = sampleFingerprint();
    try std.testing.expectEqual(@as(?enc.Record, null), enc.sealRecord(1, 0, &scalar, &fp));
    try std.testing.expectEqual(@as(?enc.Record, null), enc.sealRecord(1, enc.Flags.ecies_p256 | 2, &scalar, &fp));

    const zero_scalar: [enc.Size.privkey_bytes]u8 = @splat(0);
    try std.testing.expectEqual(@as(?enc.Record, null), enc.sealRecord(1, enc.Flags.ecies_p256, &zero_scalar, &fp));
    try std.testing.expectEqual(@as(?enc.Record, null), enc.sealRecord(1, enc.Flags.ecies_p256, &enc.p256_order_be, &fp));
}

test "zeroizeBytes scrubs every byte in place" {
    var buf: [enc.Size.record_bytes]u8 = @splat(0xA5);
    enc.zeroizeBytes(&buf);
    try std.testing.expect(enc.allEqualByte(&buf, 0x00));
}
