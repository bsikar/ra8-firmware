// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_crc.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");

const k_crc_probe_crcdor: u32 = 0x12345678;
const k_crc_poison_out: u32 = 0xDEADBEEF;

const k_ra8_crc_test_dorclr: u8 = 1 << 7;
const k_ra8_crc_test_gps_mask: u8 = 0x07;

const k_ra8_crc_test_marker: u32 = 0xDEADBEEF;
const k_ra8_crc_test_len: u32 = 4;

const s_payload = [_]u8{ 0x01, 0x02, 0x03, 0x04 };

fn computeWithPreseededResult(poly: soc.crc.ra8_crc_poly_t, preset: u32) !u32 {
    _ = c.ra8_crc_init(poly);
    const reg = soc.crc.ra8_crc();
    reg.*.dor.CRCDOR = preset;
    var got: u32 = 0;
    const err = c.ra8_crc_compute(&s_payload, k_ra8_crc_test_len, &got);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    return got;
}

fn prepW44() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

test "crc init programs poly crc8" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_8));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(soc.crc.k_ra8_crc_poly_8, reg.*.CRCCR0 & k_ra8_crc_test_gps_mask);
    try std.testing.expectEqual(k_ra8_crc_test_dorclr, reg.*.CRCCR0 & k_ra8_crc_test_dorclr);
    try std.testing.expectEqual(@as(u8, 0), reg.*.CRCCR1);
}

test "crc init programs poly crc16" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_16));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(soc.crc.k_ra8_crc_poly_16, reg.*.CRCCR0 & k_ra8_crc_test_gps_mask);
}

test "crc init programs poly crc32" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_32_ieee802_3));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(
        soc.crc.k_ra8_crc_poly_32_ieee802_3,
        reg.*.CRCCR0 & k_ra8_crc_test_gps_mask,
    );
}

test "crc init poly none" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_none));
}

test "crc init pulses DORCLR" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_16_ccitt));
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(k_ra8_crc_test_dorclr, reg.*.CRCCR0 & k_ra8_crc_test_dorclr);
    try std.testing.expectEqual(soc.crc.k_ra8_crc_poly_16_ccitt, reg.*.CRCCR0 & k_ra8_crc_test_gps_mask);
}

test "crc reset sets CRCCR0.DORCLR" {
    c.ra8_fake_mmap_reset();

    _ = c.ra8_crc_init(soc.crc.k_ra8_crc_poly_8);
    c.ra8_crc_reset();
    const reg = soc.crc.ra8_crc();
    const expected: u8 = soc.crc.k_ra8_crc_poly_8 | k_ra8_crc_test_dorclr;
    try std.testing.expectEqual(expected, reg.*.CRCCR0);
}

test "crc compute null data" {
    c.ra8_fake_mmap_reset();

    var out: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_crc_compute(null, k_ra8_crc_test_len, &out),
    );
}

test "crc compute null out" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_crc_compute(&s_payload, k_ra8_crc_test_len, null),
    );
}

test "crc compute crc8 reads dor" {
    c.ra8_fake_mmap_reset();

    const got = try computeWithPreseededResult(soc.crc.k_ra8_crc_poly_8, k_ra8_crc_test_marker);
    try std.testing.expectEqual(k_ra8_crc_test_marker, got);
    const reg = soc.crc.ra8_crc();
    try std.testing.expectEqual(s_payload[3], reg.*.dir.CRCDIR_BY);
}

test "crc compute crc16 reads dor" {
    c.ra8_fake_mmap_reset();

    const marker: u32 = 0x1122;
    const got = try computeWithPreseededResult(soc.crc.k_ra8_crc_poly_16_ccitt, marker);
    try std.testing.expectEqual(marker, got);
}

test "crc compute crc32 reads dor" {
    c.ra8_fake_mmap_reset();

    _ = c.ra8_crc_init(soc.crc.k_ra8_crc_poly_32c_rev);
    var got: u32 = k_crc_poison_out;
    const err = c.ra8_crc_compute(&s_payload, k_ra8_crc_test_len, &got);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 0), got);

    const reg = soc.crc.ra8_crc();
    const packed_word: u32 = @as(u32, s_payload[0]) |
        (@as(u32, s_payload[1]) << 8) |
        (@as(u32, s_payload[2]) << 16) |
        (@as(u32, s_payload[3]) << 24);
    try std.testing.expectEqual(packed_word, reg.*.dir.CRCDIR);
}

test "crc compute zero length" {
    c.ra8_fake_mmap_reset();

    _ = c.ra8_crc_init(soc.crc.k_ra8_crc_poly_8);
    const reg = soc.crc.ra8_crc();
    reg.*.dor.CRCDOR = k_crc_probe_crcdor;

    var got: u32 = 0;
    const err = c.ra8_crc_compute(&s_payload, 0, &got);
    try std.testing.expectEqual(c.k_ra8_ok, err);
    try std.testing.expectEqual(@as(u32, 0x12345678), got);
}

test "crc deinit" {
    prepW44();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_32_ieee802_3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_deinit());
    try std.testing.expectEqual(@as(u8, 0), soc.crc.ra8_crc().*.CRCCR0);
}

test "crc set_poly" {
    prepW44();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_8));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_set_poly(soc.crc.k_ra8_crc_poly_16_ccitt));
    try std.testing.expectEqual(
        soc.crc.k_ra8_crc_poly_16_ccitt,
        soc.crc.ra8_crc().*.CRCCR0 & k_ra8_crc_test_gps_mask,
    );
}

test "crc get_status" {
    prepW44();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_32c_rev));

    var mask: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_get_status(&mask));
    try std.testing.expectEqual(soc.crc.k_ra8_crc_poly_32c_rev, mask & k_ra8_crc_test_gps_mask);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_crc_get_status(null));
}

test "crc power transition" {
    prepW44();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_16));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_enter_stop());
    try std.testing.expectEqual(@as(u8, 0), soc.crc.ra8_crc().*.CRCCR0);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_exit_stop());
}

test "crc compute MC/DC: poly==32_ieee || poly==32c_rev" {
    prepW44();

    var crc: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_32_ieee802_3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_compute(&s_payload, k_ra8_crc_test_len, &crc));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_32c_rev));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_compute(&s_payload, k_ra8_crc_test_len, &crc));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(soc.crc.k_ra8_crc_poly_16));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_compute(&s_payload, k_ra8_crc_test_len, &crc));
}
