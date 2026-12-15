//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback integration tests: Host MSC SCSI BOT <-> Device MSC BOT + RamDisk.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const dev_msc = usb.device.msc_bot;
const host_stack = usb.host.stack;
const host_msc = usb.host.msc;
const wire = usb.sim.wire_bus;

test "Host MSC <-> Device MSC BOT: Inquiry, Capacity, Write10/Read10, Sense, and Reset Recovery" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var disk = dev_msc.RamDisk(16, 512){};
    var msc_dev = dev_msc.MscBotDevice.init(.{}, disk.blockDevice());

    var cfg_buf: [64]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try msc_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2002 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(msc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();

    var hmsc = try host_msc.HostMsc.attach(&hstack, enum_dev);
    defer hmsc.detach(&hstack);
    try std.testing.expectEqual(@as(u8, 0), hmsc.max_lun);

    try std.testing.expect(try hmsc.testUnitReady(&hstack, 0));

    const inq = try hmsc.inquiry(&hstack, 0);
    try std.testing.expectEqual(@as(u8, 0), inq.peripheral_type);
    try std.testing.expect(inq.removable);
    try std.testing.expectEqualStrings("RA8     ", &inq.vendor);

    const cap = try hmsc.readCapacity10(&hstack, 0);
    try std.testing.expectEqual(@as(u32, 16), cap.block_count);
    try std.testing.expectEqual(@as(u32, 512), cap.block_size);

    // Multi-sector Write10 + Read10 roundtrip across LBA 2..3 (1024 bytes).
    var tx_sectors: [1024]u8 = undefined;
    for (&tx_sectors, 0..) |*b, i| b.* = @truncate((i * 37) ^ 0xA5);
    try hmsc.write10(&hstack, 0, 2, 2, &tx_sectors);

    var rx_sectors: [1024]u8 = @splat(0);
    try hmsc.read10(&hstack, 0, 2, 2, &rx_sectors);
    try std.testing.expectEqualSlices(u8, &tx_sectors, &rx_sectors);

    // Out-of-range LBA fails CSW and sets SCSI Sense Illegal Request / LBA Out of Range.
    var one_blk: [512]u8 = @splat(0);
    try std.testing.expectError(error.DeviceError, hmsc.read10(&hstack, 0, 100, 1, &one_blk));
    const sense = try hmsc.requestSense(&hstack, 0);
    try std.testing.expectEqual(@as(u8, 0x05), sense.sense_key);
    try std.testing.expectEqual(@as(u8, 0x21), sense.asc);

    // Write-protected disk rejects Write10 with Data Protect (0x07/0x27).
    disk.write_protected = true;
    try std.testing.expectError(error.DeviceError, hmsc.write10(&hstack, 0, 0, 1, &one_blk));
    const wp_sense = try hmsc.requestSense(&hstack, 0);
    try std.testing.expectEqual(@as(u8, 0x07), wp_sense.sense_key);
    try std.testing.expectEqual(@as(u8, 0x27), wp_sense.asc);
    disk.write_protected = false;

    // Invalid CBW signature stalls bulk pipes; bulkOnlyReset recovers cleanly.
    const bad_cbw: [31]u8 = @splat(0xDE);
    _ = try hstack.hcd.bulkOut(hmsc.pipe_out, &bad_cbw);
    try std.testing.expect(node.dcd().isStalled(msc_dev.cfg.ep_in));
    try std.testing.expect(node.dcd().isStalled(msc_dev.cfg.ep_out));
    try hmsc.bulkOnlyReset(&hstack);
    try std.testing.expect(!node.dcd().isStalled(msc_dev.cfg.ep_in));
    try std.testing.expect(try hmsc.testUnitReady(&hstack, 0));
}
