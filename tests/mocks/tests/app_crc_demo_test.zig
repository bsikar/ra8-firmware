// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_crc_demo.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/crc_demo/src/main.c`.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_crc_poison_out: u32 = 0xDEADBEEF;
const k_t_crc_sw_poly_rev: u32 = 0xEDB88320;
const k_t_crc_sw_init: u32 = 0xFFFFFFFF;
const k_t_crc_sw_xor_out: u32 = 0xFFFFFFFF;
const k_t_crc_lsb_mask: u32 = 0x1;
const k_t_crc_bits: u8 = 8;
const k_t_crc_payload_n: usize = 16;

const k_t_crc_payload = [k_t_crc_payload_n]u8{
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77,
    0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF,
};

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn swCrc32(data: []const u8) u32 {
    var crc: u32 = k_t_crc_sw_init;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var b: u8 = 0;
        while (b < k_t_crc_bits) : (b += 1) {
            if ((crc & k_t_crc_lsb_mask) != 0) {
                crc = (crc >> 1) ^ k_t_crc_sw_poly_rev;
            } else {
                crc = crc >> 1;
            }
        }
    }
    return crc ^ k_t_crc_sw_xor_out;
}

// Bring-up succeeds with the IEEE 802.3 polynomial selector.
test "crc_demo: init with IEEE 802.3 polynomial" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(c.k_ra8_crc_poly_32_ieee802_3));
}

// Reset + compute applies the IEEE-802.3 init / xor-out convention.
test "crc_demo: compute applies IEEE seed + xor-out" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(c.k_ra8_crc_poly_32_ieee802_3));
    c.ra8_crc_reset();
    var got: u32 = k_crc_poison_out;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_crc_compute(&k_t_crc_payload, k_t_crc_payload_n, &got),
    );
    try std.testing.expectEqual(@as(u32, 0), got);
}

// Software CRC-32 reference exercises both inner-loop branches.
// MC/DC: `(crc & 1U) != 0`.
test "crc_demo: software CRC-32 takes both bit branches" {
    try std.testing.expectEqual(@as(u32, 0), swCrc32(k_t_crc_payload[0..0]));
    const v = swCrc32(&k_t_crc_payload);
    try std.testing.expect(v != 0);
    const zero = [_]u8{0};
    try std.testing.expect(swCrc32(&zero) != 0);
}

// NULL data pointer rejected by ra8_crc_compute.
test "crc_demo: NULL data rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_crc_init(c.k_ra8_crc_poly_32_ieee802_3));
    var out: u32 = 0;
    try std.testing.expect(c.ra8_crc_compute(null, k_t_crc_payload_n, &out) != c.k_ra8_ok);
}
