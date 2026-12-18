// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_secure_app_key_import.c`.
//! Exercises sealed-key import, AES-CMAC authentication, missing-KAK fail-closed,
//! handle resolution, and MC/DC slot matching via the C ABI.

const std = @import("std");
const c = @import("security_test_compat");

const k_t_fill_arm_a: u8 = 0x22;
const k_t_fill_arm_b: u8 = 0x42;
const k_t_fill_arm_c: u8 = 0x55;
const k_t_kak_base: u8 = 0xA0;
const k_t_slot_unset: u16 = 0xFFFF;

const k_test_kimp_xor_flip_bit: u8 = 0x01;
const k_test_kimp_invalid_size_short: u32 = 47;
const k_test_kimp_invalid_size_long: u32 = 49;
const k_test_kimp_kak_bytes: u16 = 32;
const k_test_kimp_mac_byte0: usize = 32;

fn fillPattern(seed: u8) [c.k_ra8_key_import_key_bytes]u8 {
    var out: [c.k_ra8_key_import_key_bytes]u8 = undefined;
    for (0..c.k_ra8_key_import_key_bytes) |i| {
        out[i] = seed +% @as(u8, @truncate(i));
    }
    return out;
}

fn provision() !void {
    var kak: [k_test_kimp_kak_bytes]u8 = undefined;
    for (0..k_test_kimp_kak_bytes) |i| {
        kak[i] = k_t_kak_base +% @as(u8, @truncate(i));
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_key_vault_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_key_vault_set_mac_key(&kak, k_test_kimp_kak_bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_reset());
}

test "key_import: reset clears slot bitmap" {
    try provision();
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_reset());
}

test "key_import: seal then resolve round-trips" {
    try provision();
    const key = fillPattern(0x10);
    var blob: [c.k_ra8_key_import_blob_bytes]u8 = @splat(0);
    var handle: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_build_blob(&key, &blob));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_seal(&blob, c.k_ra8_key_import_blob_bytes, &handle));
    try std.testing.expect(handle != c.k_ra8_key_import_handle_zero);

    var slot: u16 = k_t_slot_unset;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_resolve(handle, &slot));
    try std.testing.expect(slot < c.k_ra8_key_vault_slots);
}

test "key_import: seal arg validation" {
    try provision();
    var blob: [c.k_ra8_key_import_blob_bytes]u8 = @splat(0);
    var handle: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_key_import_seal(null, c.k_ra8_key_import_blob_bytes, &handle));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_key_import_seal(&blob, c.k_ra8_key_import_blob_bytes, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_ra8_key_import_seal(&blob, k_test_kimp_invalid_size_short, &handle));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.priv_ra8_key_import_seal(&blob, k_test_kimp_invalid_size_long, &handle));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.priv_ra8_key_import_seal(&blob, c.k_ra8_key_import_blob_bytes, &handle));
}

test "key_import: seal rejects a tampered blob (CMAC authenticates)" {
    try provision();
    const key = fillPattern(k_t_fill_arm_c);
    var blob: [c.k_ra8_key_import_blob_bytes]u8 = @splat(0);
    var handle: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_build_blob(&key, &blob));

    var key_tampered = blob;
    key_tampered[0] ^= k_test_kimp_xor_flip_bit;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_ra8_key_import_seal(&key_tampered, c.k_ra8_key_import_blob_bytes, &handle),
    );

    var mac_tampered = blob;
    mac_tampered[k_test_kimp_mac_byte0] ^= k_test_kimp_xor_flip_bit;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.priv_ra8_key_import_seal(&mac_tampered, c.k_ra8_key_import_blob_bytes, &handle),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_seal(&blob, c.k_ra8_key_import_blob_bytes, &handle));
}

test "key_import: no vault KAK -> build/seal fail (not_found)" {
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_key_vault_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_reset());

    const key = fillPattern(k_t_fill_arm_a);
    var blob: [c.k_ra8_key_import_blob_bytes]u8 = @splat(0);
    var handle: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.priv_ra8_key_import_build_blob(&key, &blob));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.priv_ra8_key_import_seal(&blob, c.k_ra8_key_import_blob_bytes, &handle));
}

test "key_import: resolve unknown handle returns not_found" {
    try provision();
    var slot: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.priv_ra8_key_import_resolve(0xDEADBEEF, null));
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.priv_ra8_key_import_resolve(0xDEADBEEF, &slot));
}

test "key_import MC/DC: slot-used && handle-match" {
    try provision();

    var slot_v1: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.priv_ra8_key_import_resolve(0x80000001, &slot_v1));

    const key = fillPattern(k_t_fill_arm_b);
    var blob: [c.k_ra8_key_import_blob_bytes]u8 = @splat(0);
    var handle: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_build_blob(&key, &blob));
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_seal(&blob, c.k_ra8_key_import_blob_bytes, &handle));

    const bad_handle = handle ^ k_test_kimp_xor_flip_bit;
    var slot_v2: u16 = k_t_slot_unset;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.priv_ra8_key_import_resolve(bad_handle, &slot_v2));

    var slot_v3: u16 = k_t_slot_unset;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_ra8_key_import_resolve(handle, &slot_v3));
    try std.testing.expect(slot_v3 < c.k_ra8_key_vault_slots);
}
