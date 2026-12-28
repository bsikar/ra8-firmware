// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const fw_core = @import("fw_core");
const ra8_regs = @import("ra8_regs");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;
const rsip_fld = ra8_regs.rsip.fields;

const t_tamper_mask: u8 = 0xFF;
const t_modulus_cap: usize = 256;
const test_aes128_bytes: usize = 16;
const test_p256_priv: usize = 32;
const test_p256_pub: usize = 64;
const test_pattern_key: u8 = 0x42;
const test_pattern_d: u8 = 0x77;
const test_pattern_h: u8 = 0xA5;
const test_bad_key_bits: u32 = 0xABCD;

fn prep() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "rsip ki aes128 round-trip" {
    prep();
    const raw_key: [test_aes128_bytes]u8 = @splat(test_pattern_key);
    var blob: [@as(u32, 636)]u8 = undefined;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_inject_aes(&blob, &raw_key, @as(u16, 128)));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_validate(&blob, @as(u32, 0xD1D2D3D4)));
}

test "rsip ki aes bad width" {
    prep();
    const raw_key: [test_aes128_bytes]u8 = @splat(test_pattern_key);
    var blob: [@as(u32, 636)]u8 = undefined;
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_key_inject_aes(&blob, &raw_key, test_bad_key_bits));
}

test "rsip ki rsa2048 round-trip" {
    prep();
    const modulus: [t_modulus_cap]u8 = @splat(test_pattern_h);
    const exponent = [4]u8{ 0x00, 0x01, 0x00, 0x01 };
    var blob: [@as(u32, 636)]u8 = undefined;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_inject_rsa(&blob, &modulus, &exponent, rsip_fld.ra8_rsip_rsa_2048));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_validate(&blob, @as(u32, 0xE1E2E3E4)));
}

test "rsip ki ecc priv+pub round-trip" {
    prep();
    const priv: [test_p256_priv]u8 = @splat(test_pattern_d);
    const pub_key: [test_p256_pub]u8 = @splat(test_pattern_h);
    var blob_priv: [@as(u32, 636)]u8 = undefined;
    var blob_pub: [@as(u32, 636)]u8 = undefined;

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_inject_ecc(&blob_priv, rsip_fld.ra8_rsip_curve_secp256r1, &priv, true));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_validate(&blob_priv, @as(u32, 0xF5F6F7F8)));

    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_inject_ecc(&blob_pub, rsip_fld.ra8_rsip_curve_secp256r1, &pub_key, false));
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_validate(&blob_pub, @as(u32, 0xF1F2F3F4)));
}

test "rsip ki validate detects tamper" {
    prep();
    const raw_key: [test_aes128_bytes]u8 = @splat(test_pattern_key);
    var blob: [@as(u32, 636)]u8 = undefined;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_inject_aes(&blob, &raw_key, @as(u16, 128)));
    blob[@as(u32, 636) - 1] ^= t_tamper_mask;
    try testing.expectEqual(@as(fw_err.Err, fw_err.hw_error), hal.abi.ra8_rsip_key_validate(&blob, @as(u32, 0xD1D2D3D4)));

    var fresh: [@as(u32, 636)]u8 = undefined;
    try testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_rsip_key_inject_aes(&fresh, &raw_key, @as(u16, 128)));
    try testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), hal.abi.ra8_rsip_key_validate(&fresh, @as(u32, 0xF5F6F7F8)));
}

test "rsip ki null args" {
    prep();
    var blob: [@as(u32, 636)]u8 = undefined;
    const key: [test_aes128_bytes]u8 = @splat(0);

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_inject_aes(null, &key, @as(u16, 128)));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_inject_aes(&blob, null, @as(u16, 128)));

    const mod: [t_modulus_cap]u8 = @splat(0);
    const exp: [4]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_inject_rsa(null, &mod, &exp, rsip_fld.ra8_rsip_rsa_2048));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_inject_rsa(&blob, null, &exp, rsip_fld.ra8_rsip_rsa_2048));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_inject_rsa(&blob, &mod, null, rsip_fld.ra8_rsip_rsa_2048));

    const scalar: [test_p256_priv]u8 = @splat(0);
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_inject_ecc(null, rsip_fld.ra8_rsip_curve_secp256r1, &scalar, true));
    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_inject_ecc(&blob, rsip_fld.ra8_rsip_curve_secp256r1, null, true));

    try testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), hal.abi.ra8_rsip_key_validate(null, @as(u32, 0xD1D2D3D4)));
}
