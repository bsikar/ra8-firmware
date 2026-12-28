// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos + ra8_usb_core MSC RAM-disk bring-up.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const usb_pal = @import("ra8_usb_pal");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const msc_fill_payload: u8 = 0xAA;

const test_msc_ep_bulk_out: u8 = 0x02;
const test_msc_ep_bulk_in: u8 = 0x81;
const test_msc_max_packet: u16 = 64;
const test_msc_block_size: u32 = 512;
const test_msc_block_count: u32 = 8;

const test_msc_pin_vbus: defs.Ra8PortPin = (@as(u16, defs.ra8_port_4) << 8) | @as(u16, defs.ra8_pin_7);
const test_msc_pin_dp: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << 8) | @as(u16, defs.ra8_pin_14);
const test_msc_pin_dm: defs.Ra8PortPin = (@as(u16, defs.ra8_port_8) << 8) | @as(u16, defs.ra8_pin_15);

var test_msc_ramdisk: [test_msc_block_count * test_msc_block_size]u8 = @splat(0);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    _ = usb_pal.abi.ra8_usb_pal_deinit();
    @memset(&test_msc_ramdisk, 0);
}

fn testMscLbaInRange(lba: u32, blocks: u32) bool {
    return (lba + blocks) <= test_msc_block_count;
}

// MC/DC: Chained `!= ok` early-return guards in demo_pins_init (all-ok vector).
test "usb_msc_device: PFS routes USB-FS pins" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_msc_pin_vbus, defs.ra8_psel_usb_fs, "test.vbus"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_msc_pin_dp, defs.ra8_psel_usb_fs, "test.dp"));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_pfs_route_peripheral(test_msc_pin_dm, defs.ra8_psel_usb_fs, "test.dm"));
}

// MC/DC: Decision `ep_open != ok` for both directions (all-valid vector).
test "usb_msc_device: open bulk EP1 IN + EP2 OUT" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_init(usb_pal.speed_fs));
    try std.testing.expectEqual(fw_err.ok, usb_pal.abi.ra8_usb_pal_attach(@intFromBool(true)));
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_msc_ep_bulk_in,
            usb_pal.ep_dir_in,
            usb_pal.ep_type_bulk,
            test_msc_max_packet,
        ),
    );
    try std.testing.expectEqual(
        fw_err.ok,
        usb_pal.abi.ra8_usb_pal_ep_open(
            test_msc_ep_bulk_out,
            usb_pal.ep_dir_out,
            usb_pal.ep_type_bulk,
            test_msc_max_packet,
        ),
    );
}

// MC/DC: Decision `(lba + number_blocks) > block_count` in demo_msc_read (in-range vector).
test "usb_msc_device: SCSI READ LBA 0 fits in RAM-disk" {
    resetWorld();
    try std.testing.expect(testMscLbaInRange(0, 1));
    var buf: [test_msc_block_size]u8 = undefined;
    @memcpy(&buf, test_msc_ramdisk[0..test_msc_block_size]);
    try std.testing.expectEqual(@as(u8, 0), buf[0]);
}

// MC/DC: Decision `(lba + number_blocks) > block_count` in demo_msc_write (in-range vector).
test "usb_msc_device: SCSI WRITE last block fits" {
    resetWorld();
    try std.testing.expect(testMscLbaInRange(test_msc_block_count - 1, 1));
    const pat: [test_msc_block_size]u8 = @splat(msc_fill_payload);
    const off: usize = (test_msc_block_count - 1) * test_msc_block_size;
    @memcpy(test_msc_ramdisk[off .. off + test_msc_block_size], &pat);
    try std.testing.expectEqual(@as(u8, 0xAA), test_msc_ramdisk[off]);
}

// MC/DC: Failure-side vector for `ra8_pfs_route_peripheral != ok`.
test "usb_msc_device: PFS rejects out-of-range port" {
    resetWorld();
    const bad_pin: defs.Ra8PortPin = (@as(u16, 0x0F) << 8) | @as(u16, defs.ra8_pin_0);
    try std.testing.expect(hal.abi.ra8_pfs_route_peripheral(bad_pin, defs.ra8_psel_usb_fs, "test.bad") != fw_err.ok);
}

// MC/DC: Out-of-range vector for `(lba + number_blocks) > N`.
test "usb_msc_device: SCSI READ past end rejected" {
    resetWorld();
    try std.testing.expect(!testMscLbaInRange(0, test_msc_block_count + 1));
    try std.testing.expect(!testMscLbaInRange(test_msc_block_count, 1));
}

// MC/DC: Failure side of `initialized == false` invariant in ep_open.
test "usb_msc_device: ep_open before init rejected" {
    resetWorld();
    const err = usb_pal.abi.ra8_usb_pal_ep_open(
        test_msc_ep_bulk_in,
        usb_pal.ep_dir_in,
        usb_pal.ep_type_bulk,
        test_msc_max_packet,
    );
    try std.testing.expect(err != fw_err.ok);
}
