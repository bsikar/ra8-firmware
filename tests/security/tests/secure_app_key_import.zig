// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises sealed-key import, AES-CMAC authentication, missing-KAK fail-closed,
//! handle resolution, and MC/DC slot matching via the C ABI.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_secure_app = @import("fw_secure_app");
const fw_err = fw_core.err;
const sec = fw_secure_app.abi;

const t_fill_arm_a: u8 = 0x22;
const t_fill_arm_b: u8 = 0x42;
const t_fill_arm_c: u8 = 0x55;
const t_kak_base: u8 = 0xA0;
const t_slot_unset: u16 = 0xFFFF;

const test_kimp_xor_flip_bit: u8 = 0x01;
const test_kimp_invalid_size_short: u32 = 47;
const test_kimp_invalid_size_long: u32 = 49;
const test_kimp_kak_bytes: u16 = 32;
const test_kimp_mac_byte0: usize = 32;

fn fillPattern(seed: u8) [fw_secure_app.key_import.Blob.key_bytes]u8 {
    var out: [fw_secure_app.key_import.Blob.key_bytes]u8 = undefined;
    for (0..fw_secure_app.key_import.Blob.key_bytes) |i| {
        out[i] = seed +% @as(u8, @truncate(i));
    }
    return out;
}

fn provision() !void {
    var kak: [test_kimp_kak_bytes]u8 = undefined;
    for (0..test_kimp_kak_bytes) |i| {
        kak[i] = t_kak_base +% @as(u8, @truncate(i));
    }
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_set_mac_key(&kak, test_kimp_kak_bytes));
    try std.testing.expectEqual(fw_err.ok, sec.keyImportReset());
}

test "key_import: reset clears slot bitmap" {
    try provision();
    try std.testing.expectEqual(fw_err.ok, sec.keyImportReset());
}

test "key_import: seal then resolve round-trips" {
    try provision();
    const key = fillPattern(0x10);
    var blob: [fw_secure_app.key_import.Blob.bytes]u8 = @splat(0);
    var handle: u32 = 0;

    try std.testing.expectEqual(fw_err.ok, sec.keyImportBuildBlob(&key, &blob));
    try std.testing.expectEqual(fw_err.ok, sec.keyImportSeal(&blob, fw_secure_app.key_import.Blob.bytes, &handle));
    try std.testing.expect(handle != @as(u16, @intCast(fw_secure_app.key_handle.zero)));

    var slot: u16 = t_slot_unset;
    try std.testing.expectEqual(fw_err.ok, sec.keyImportResolve(handle, &slot));
    try std.testing.expect(slot < fw_secure_app.vault.Limits.slots);
}

test "key_import: seal arg validation" {
    try provision();
    var blob: [fw_secure_app.key_import.Blob.bytes]u8 = @splat(0);
    var handle: u32 = 0;

    try std.testing.expectEqual(fw_err.null_ptr, sec.keyImportSeal(null, fw_secure_app.key_import.Blob.bytes, &handle));
    try std.testing.expectEqual(fw_err.null_ptr, sec.keyImportSeal(&blob, fw_secure_app.key_import.Blob.bytes, null));
    try std.testing.expectEqual(fw_err.invalid_size, sec.keyImportSeal(&blob, test_kimp_invalid_size_short, &handle));
    try std.testing.expectEqual(fw_err.invalid_size, sec.keyImportSeal(&blob, test_kimp_invalid_size_long, &handle));
    try std.testing.expectEqual(fw_err.invalid_arg, sec.keyImportSeal(&blob, fw_secure_app.key_import.Blob.bytes, &handle));
}

test "key_import: seal rejects a tampered blob (CMAC authenticates)" {
    try provision();
    const key = fillPattern(t_fill_arm_c);
    var blob: [fw_secure_app.key_import.Blob.bytes]u8 = @splat(0);
    var handle: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, sec.keyImportBuildBlob(&key, &blob));

    var key_tampered = blob;
    key_tampered[0] ^= test_kimp_xor_flip_bit;
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        sec.keyImportSeal(&key_tampered, fw_secure_app.key_import.Blob.bytes, &handle),
    );

    var mac_tampered = blob;
    mac_tampered[test_kimp_mac_byte0] ^= test_kimp_xor_flip_bit;
    try std.testing.expectEqual(
        fw_err.invalid_arg,
        sec.keyImportSeal(&mac_tampered, fw_secure_app.key_import.Blob.bytes, &handle),
    );

    try std.testing.expectEqual(fw_err.ok, sec.keyImportSeal(&blob, fw_secure_app.key_import.Blob.bytes, &handle));
}

test "key_import: no vault KAK -> build/seal fail (not_found)" {
    try std.testing.expectEqual(fw_err.ok, sec.fw_key_vault_init());
    try std.testing.expectEqual(fw_err.ok, sec.keyImportReset());

    const key = fillPattern(t_fill_arm_a);
    var blob: [fw_secure_app.key_import.Blob.bytes]u8 = @splat(0);
    var handle: u32 = 0;
    try std.testing.expectEqual(fw_err.not_found, sec.keyImportBuildBlob(&key, &blob));
    try std.testing.expectEqual(fw_err.not_found, sec.keyImportSeal(&blob, fw_secure_app.key_import.Blob.bytes, &handle));
}

test "key_import: resolve unknown handle returns not_found" {
    try provision();
    var slot: u16 = 0;
    try std.testing.expectEqual(fw_err.null_ptr, sec.keyImportResolve(0xDEADBEEF, null));
    try std.testing.expectEqual(fw_err.not_found, sec.keyImportResolve(0xDEADBEEF, &slot));
}

test "key_import MC/DC: slot-used && handle-match" {
    try provision();

    var slot_v1: u16 = 0;
    try std.testing.expectEqual(fw_err.not_found, sec.keyImportResolve(0x80000001, &slot_v1));

    const key = fillPattern(t_fill_arm_b);
    var blob: [fw_secure_app.key_import.Blob.bytes]u8 = @splat(0);
    var handle: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, sec.keyImportBuildBlob(&key, &blob));
    try std.testing.expectEqual(fw_err.ok, sec.keyImportSeal(&blob, fw_secure_app.key_import.Blob.bytes, &handle));

    const bad_handle = handle ^ test_kimp_xor_flip_bit;
    var slot_v2: u16 = t_slot_unset;
    try std.testing.expectEqual(fw_err.not_found, sec.keyImportResolve(bad_handle, &slot_v2));

    var slot_v3: u16 = t_slot_unset;
    try std.testing.expectEqual(fw_err.ok, sec.keyImportResolve(handle, &slot_v3));
    try std.testing.expect(slot_v3 < fw_secure_app.vault.Limits.slots);
}
