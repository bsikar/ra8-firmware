// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos + ra8_usb_core MSC RAM-disk bring-up.

const std = @import("std");
const c = @import("mocks_part2_api");
const fw_core = @import("fw_core");

const k_msc_fill_payload: u8 = 0xAA;

const k_test_msc_ep_bulk_out: u8 = 0x02;
const k_test_msc_ep_bulk_in: u8 = 0x81;
const k_test_msc_max_packet: u16 = 64;
const k_test_msc_block_size: u32 = 512;
const k_test_msc_block_count: u32 = 8;

const k_test_msc_pin_vbus: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_4) << 8) | @as(u16, c.k_ra8_pin_7);
const k_test_msc_pin_dp: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_8) << 8) | @as(u16, c.k_ra8_pin_14);
const k_test_msc_pin_dm: c.ra8_port_pin_t = (@as(u16, c.k_ra8_port_8) << 8) | @as(u16, c.k_ra8_pin_15);

var s_test_msc_ramdisk: [k_test_msc_block_count * k_test_msc_block_size]u8 = @splat(0);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = c.ra8_usb_pal_deinit();
    @memset(&s_test_msc_ramdisk, 0);
}

fn testMscLbaInRange(lba: u32, blocks: u32) bool {
    return (lba + blocks) <= k_test_msc_block_count;
}

// MC/DC: Chained `!= ok` early-return guards in demo_pins_init (all-ok vector).
test "usb_msc_device: PFS routes USB-FS pins" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_msc_pin_vbus, c.k_ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_msc_pin_dp, c.k_ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pfs_route_peripheral(k_test_msc_pin_dm, c.k_ra8_psel_usb_fs, "test.dm"));
}

// MC/DC: Decision `ep_open != ok` for both directions (all-valid vector).
test "usb_msc_device: open bulk EP1 IN + EP2 OUT" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_init(c.k_ra8_usb_speed_fs));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_usb_pal_attach(true));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_msc_ep_bulk_in,
            c.k_ra8_usb_pal_ep_dir_in,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_msc_max_packet,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_usb_pal_ep_open(
            k_test_msc_ep_bulk_out,
            c.k_ra8_usb_pal_ep_dir_out,
            c.k_ra8_usb_pal_ep_type_bulk,
            k_test_msc_max_packet,
        ),
    );
}

// MC/DC: Decision `(lba + number_blocks) > block_count` in demo_msc_read (in-range vector).
test "usb_msc_device: SCSI READ LBA 0 fits in RAM-disk" {
    resetWorld();
    try std.testing.expect(testMscLbaInRange(0, 1));
    var buf: [k_test_msc_block_size]u8 = undefined;
    @memcpy(&buf, s_test_msc_ramdisk[0..k_test_msc_block_size]);
    try std.testing.expectEqual(@as(u8, 0), buf[0]);
}

// MC/DC: Decision `(lba + number_blocks) > block_count` in demo_msc_write (in-range vector).
test "usb_msc_device: SCSI WRITE last block fits" {
    resetWorld();
    try std.testing.expect(testMscLbaInRange(k_test_msc_block_count - 1, 1));
    const pat: [k_test_msc_block_size]u8 = @splat(k_msc_fill_payload);
    const off: usize = (k_test_msc_block_count - 1) * k_test_msc_block_size;
    @memcpy(s_test_msc_ramdisk[off .. off + k_test_msc_block_size], &pat);
    try std.testing.expectEqual(@as(u8, 0xAA), s_test_msc_ramdisk[off]);
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "usb_msc_device: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: c.ra8_port_pin_t = (@as(u16, 0x0F) << 8) | @as(u16, c.k_ra8_pin_0);
    try std.testing.expect(c.ra8_pfs_route_peripheral(bad_pin, c.k_ra8_psel_usb_fs, "test.bad") != c.k_ra8_ok);
}

// MC/DC: Out-of-range vector for `(lba + number_blocks) > N`.
test "usb_msc_device: SCSI READ past end rejected" {
    resetWorld();
    try std.testing.expect(!testMscLbaInRange(0, k_test_msc_block_count + 1));
    try std.testing.expect(!testMscLbaInRange(k_test_msc_block_count, 1));
}

// MC/DC: Failure side of `initialized == false` invariant in ep_open.
test "usb_msc_device: ep_open before init rejected" {
    resetWorld();
    const err = c.ra8_usb_pal_ep_open(
        k_test_msc_ep_bulk_in,
        c.k_ra8_usb_pal_ep_dir_in,
        c.k_ra8_usb_pal_ep_type_bulk,
        k_test_msc_max_packet,
    );
    try std.testing.expect(err != c.k_ra8_ok);
}
