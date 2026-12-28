// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_crc`.

const std = @import("std");
const err_mod = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");

const crc_probe_crcdor: u32 = 0x12345678;
const crc_poison_out: u32 = 0xDEADBEEF;

const ra8_crc_test_dorclr: u8 = 1 << 7;
const ra8_crc_test_gps_mask: u8 = 0x07;

const ra8_crc_test_marker: u32 = 0xDEADBEEF;
const ra8_crc_test_len: u32 = 4;

const payload = [_]u8{ 0x01, 0x02, 0x03, 0x04 };

fn computeWithPreseededResult(poly: soc.crc.Ra8CrcPoly, preset: u32) !u32 {
    _ = hal.direct.ra8_crc_init(poly);
    const reg = soc.crc.ra8_crc();
    reg.*.dor.CRCDOR = preset;
    var got: u32 = 0;
    const err = hal.direct.ra8_crc_compute(&payload, ra8_crc_test_len, &got);
    try std.testing.expectEqual(err_mod.ok, err);
    return got;
}

fn prepW44() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

test "crc init programs poly crc8" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_8));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(soc.crc.ra8_crc_poly_8, reg.*.CRCCR0 & ra8_crc_test_gps_mask);
    try std.testing.expectEqual(ra8_crc_test_dorclr, reg.*.CRCCR0 & ra8_crc_test_dorclr);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CRCCR1);
}

test "crc init programs poly crc16" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_16));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(soc.crc.ra8_crc_poly_16, reg.*.CRCCR0 & ra8_crc_test_gps_mask);
}

test "crc init programs poly crc32" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_32_ieee802_3));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(
        soc.crc.ra8_crc_poly_32_ieee802_3,
        reg.*.CRCCR0 & ra8_crc_test_gps_mask,
    );
}

test "crc init poly none" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_none));
}

test "crc init pulses DORCLR" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_16_ccitt));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(ra8_crc_test_dorclr, reg.*.CRCCR0 & ra8_crc_test_dorclr);
    try std.testing.expectEqual(soc.crc.ra8_crc_poly_16_ccitt, reg.*.CRCCR0 & ra8_crc_test_gps_mask);
}

test "crc reset sets CRCCR0.DORCLR" {
    mocks.ra8_fake_mmap_reset();

    _ = hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_8);
    hal.direct.ra8_crc_reset();
    const reg = soc.crc.ra8_crc();
    const expected: u8 = soc.crc.ra8_crc_poly_8 | ra8_crc_test_dorclr;
    try std.testing.expectEqual(expected, reg.*.CRCCR0);
}

test "crc compute null data" {
    mocks.ra8_fake_mmap_reset();

    var out: u32 = 0;
    try std.testing.expectEqual(
        err_mod.null_ptr,
        hal.direct.ra8_crc_compute(null, ra8_crc_test_len, &out),
    );
}

test "crc compute null out" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        err_mod.null_ptr,
        hal.direct.ra8_crc_compute(&payload, ra8_crc_test_len, null),
    );
}

test "crc compute crc8 reads dor" {
    mocks.ra8_fake_mmap_reset();

    const got = try computeWithPreseededResult(soc.crc.ra8_crc_poly_8, ra8_crc_test_marker);
    try std.testing.expectEqual(ra8_crc_test_marker, got);
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(payload[3], reg.*.dir.CRCDIR_BY);
}

test "crc compute crc16 reads dor" {
    mocks.ra8_fake_mmap_reset();

    const marker: u32 = 0x1122;
    const got = try computeWithPreseededResult(soc.crc.ra8_crc_poly_16_ccitt, marker);
    try std.testing.expectEqual(marker, got);
}

test "crc compute crc32 reads dor" {
    mocks.ra8_fake_mmap_reset();

    _ = hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_32c_rev);
    var got: u32 = crc_poison_out;
    const err = hal.direct.ra8_crc_compute(&payload, ra8_crc_test_len, &got);
    try std.testing.expectEqual(err_mod.ok, err);
    try std.testing.expectEqual(@as(u32, 0), got);

    const reg = soc.crc.ra8_crc();
    const packed_word: u32 = @as(u32, payload[0]) |
        (@as(u32, payload[1]) << 8) |
        (@as(u32, payload[2]) << 16) |
        (@as(u32, payload[3]) << 24);
    try std.testing.expectEqual(packed_word, reg.*.dir.CRCDIR);
}

test "crc compute zero length" {
    mocks.ra8_fake_mmap_reset();

    _ = hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_8);
    const reg = soc.crc.ra8_crc();
    reg.*.dor.CRCDOR = crc_probe_crcdor;

    var got: u32 = 0;
    const err = hal.direct.ra8_crc_compute(&payload, 0, &got);
    try std.testing.expectEqual(err_mod.ok, err);
    try std.testing.expectEqual(@as(u32, 0x12345678), got);
}

test "crc deinit" {
    prepW44();
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_32_ieee802_3));
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_deinit());
    try std.testing.expectEqual(@as(u8, 0), soc.crc.ra8_crc().*.CRCCR0);
}

test "crc set_poly" {
    prepW44();
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_8));
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_set_poly(soc.crc.ra8_crc_poly_16_ccitt));
    try std.testing.expectEqual(
        soc.crc.ra8_crc_poly_16_ccitt,
        soc.crc.ra8_crc().*.CRCCR0 & ra8_crc_test_gps_mask,
    );
}

test "crc get_status" {
    prepW44();
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_32c_rev));

    var mask: u8 = 0;
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_get_status(&mask));
    try std.testing.expectEqual(soc.crc.ra8_crc_poly_32c_rev, mask & ra8_crc_test_gps_mask);
    try std.testing.expectEqual(err_mod.null_ptr, hal.direct.ra8_crc_get_status(null));
}

test "crc power transition" {
    prepW44();
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_16));
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_enter_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.crc.ra8_crc().*.CRCCR0);
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_exit_stop());
}

test "crc compute MC/DC: poly==32_ieee || poly==32c_rev" {
    prepW44();

    var crc: u32 = 0;

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_32_ieee802_3));
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_compute(&payload, ra8_crc_test_len, &crc));

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_32c_rev));
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_compute(&payload, ra8_crc_test_len, &crc));

    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_init(soc.crc.ra8_crc_poly_16));
    try std.testing.expectEqual(err_mod.ok, hal.direct.ra8_crc_compute(&payload, ra8_crc_test_len, &crc));
}
