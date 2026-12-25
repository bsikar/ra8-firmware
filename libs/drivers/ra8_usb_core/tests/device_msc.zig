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

test "adversarial MSC: truncated CDB, count=0 with nonzero transfer length, and HostMsc readCapacity10 overflow" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var disk = dev_msc.RamDisk(8, 512){};
    var msc_dev = dev_msc.MscBotDevice.init(.{}, disk.blockDevice());
    var cfg_buf: [128]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try msc_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x1209, .product_id = 0x4550 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(msc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();
    var hmsc = try host_msc.HostMsc.attach(&hstack, enum_dev);

    // 1. Truncated READ(10) CDB (cb_len=4 < 10) -> CSW failed with ASC 0x24 (Invalid Field in CDB).
    const short_read = [_]u8{ dev_msc.ScsiOp.read_10, 0, 0, 0 };
    var dummy: [512]u8 = @splat(0);
    const csw_short = try hmsc.executeBot(&hstack, 0, &short_read, &.{}, &dummy);
    try std.testing.expectEqual(dev_msc.CswStatus.failed, csw_short.status);
    const sense = try hmsc.requestSense(&hstack, 0);
    try std.testing.expectEqual(@as(u8, 0x05), sense.sense_key);
    try std.testing.expectEqual(@as(u8, 0x24), sense.asc);

    // 2. READ(10) with count=0 and nonzero data_transfer_length -> CSW phase_error with full residue.
    const zero_cnt = [_]u8{ dev_msc.ScsiOp.read_10, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    try std.testing.expectError(error.ProtocolError, hmsc.executeBot(&hstack, 0, &zero_cnt, &.{}, &dummy));
    try std.testing.expectEqual(dev_msc.CswStatus.phase_error, msc_dev.cur_status);
    try std.testing.expectEqual(@as(u32, 512), msc_dev.cur_residue);

    // 3. HostMsc.readCapacity10 rejects last_lba=0xFFFF_FFFF (no u32 overflow panic) and blk_size=0.
    const MockHcd = struct {
        last_tag: u32 = 0,
        phase: u8 = 0,
        cap_payload: [8]u8 = .{ 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x00, 0x02, 0x00 },
        fn initFn(_: *anyopaque) ch9.UsbError!void {}
        fn deinitFn(_: *anyopaque) void {}
        fn portPower(_: *anyopaque, _: bool) ch9.UsbError!void {}
        fn portReset(_: *anyopaque) ch9.UsbError!void {}
        fn portStatus(_: *anyopaque) usb.hcd.RootPortStatus {
            return .{};
        }
        fn setBusActive(_: *anyopaque, _: bool) ch9.UsbError!void {}
        fn openPipe(_: *anyopaque, _: usb.hcd.PipeConfig) ch9.UsbError!usb.hcd.PipeHandle {
            return .{ .id = 1, .dev_addr = 1, .ep_addr = ch9.EndpointAddr.init(1, .in), .xfer_type = .bulk, .max_packet_size = 64, .interval = 0 };
        }
        fn closePipe(_: *anyopaque, _: usb.hcd.PipeHandle) void {}
        fn controlTransfer(_: *anyopaque, _: u7, _: u16, _: ch9.SetupPacket, _: []const u8, _: []u8) ch9.UsbError!usize {
            return error.NotSupported;
        }
        fn bulkOut(ctx: *anyopaque, _: usb.hcd.PipeHandle, data: []const u8) ch9.UsbError!usize {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.last_tag = std.mem.readInt(u32, data[4..8], .little);
            self.phase = 0;
            return data.len;
        }
        fn bulkIn(ctx: *anyopaque, _: usb.hcd.PipeHandle, buf: []u8) ch9.UsbError!usize {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (self.phase == 0) {
                self.phase = 1;
                @memcpy(buf[0..8], &self.cap_payload);
                return 8;
            }
            const csw = dev_msc.Csw{ .tag = self.last_tag, .data_residue = 0, .status = .passed };
            csw.encode(buf[0..dev_msc.csw_len]);
            return dev_msc.csw_len;
        }
        fn interruptOut(_: *anyopaque, _: usb.hcd.PipeHandle, _: []const u8) ch9.UsbError!usize {
            return error.NotSupported;
        }
        fn interruptIn(_: *anyopaque, _: usb.hcd.PipeHandle, _: []u8) ch9.UsbError!usize {
            return error.Nak;
        }
        fn isoOut(_: *anyopaque, _: usb.hcd.PipeHandle, _: []const u8) ch9.UsbError!usize {
            return error.NotSupported;
        }
        fn isoIn(_: *anyopaque, _: usb.hcd.PipeHandle, _: []u8) ch9.UsbError!usize {
            return error.NotSupported;
        }
        fn clearPipeHalt(_: *anyopaque, _: usb.hcd.PipeHandle) ch9.UsbError!void {}
        const vtable = usb.hcd.Hcd.VTable{
            .init = initFn,
            .deinit = deinitFn,
            .portPower = portPower,
            .portReset = portReset,
            .portStatus = portStatus,
            .setBusActive = setBusActive,
            .openPipe = openPipe,
            .closePipe = closePipe,
            .controlTransfer = controlTransfer,
            .bulkOut = bulkOut,
            .bulkIn = bulkIn,
            .interruptOut = interruptOut,
            .interruptIn = interruptIn,
            .isoOut = isoOut,
            .isoIn = isoIn,
            .clearPipeHalt = clearPipeHalt,
        };
    };
    var mh = MockHcd{};
    var mock_host = host_stack.HostStack.init(.{ .ptr = &mh, .vtable = &MockHcd.vtable });
    var mock_msc = host_msc.HostMsc{
        .dev_addr = 1,
        .mps0 = 64,
        .iface_num = 0,
        .pipe_in = .{ .id = 1, .dev_addr = 1, .ep_addr = ch9.EndpointAddr.init(1, .in), .xfer_type = .bulk, .max_packet_size = 64, .interval = 0 },
        .pipe_out = .{ .id = 2, .dev_addr = 1, .ep_addr = ch9.EndpointAddr.init(1, .out), .xfer_type = .bulk, .max_packet_size = 64, .interval = 0 },
    };
    try std.testing.expectError(error.ProtocolError, mock_msc.readCapacity10(&mock_host, 0));
    mh.cap_payload = .{ 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00 }; // blk_size == 0
    try std.testing.expectError(error.ProtocolError, mock_msc.readCapacity10(&mock_host, 0));
    // Also verify undersized resp_buf on GET_MAX_LUN stalls cleanly.
    var empty_resp: [0]u8 = .{};
    const msc_drv = msc_dev.classDriver();
    const act = msc_drv.vtable.onControlSetup(
        msc_drv.ptr,
        node.dcd(),
        .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dev_msc.MscRequest.get_max_lun,
            .w_value = 0,
            .w_index = 0,
            .w_length = 1,
        },
        &empty_resp,
    );
    try std.testing.expect(act == .stall);
}
