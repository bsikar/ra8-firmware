//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback integration tests for USB DFU 1.1 state machine, download,
//! manifest, upload verification, abort, and error recovery.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const dfu = usb.device.dfu;
const host_stack = usb.host.stack;
const wire = usb.sim.wire_bus;

fn dfuGetStatus(hstack: *host_stack.HostStack, addr: u7) !struct { status: dfu.DfuStatus, state: dfu.DfuState } {
    var buf: [6]u8 = undefined;
    const got = try hstack.hcd.controlIn(addr, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = dfu.DfuRequest.getstatus,
        .w_value = 0,
        .w_index = 0,
        .w_length = 6,
    }, &buf);
    try std.testing.expectEqual(@as(usize, 6), got.len);
    return .{
        .status = @fromBackingInt(@intCast(got[0])),
        .state = @fromBackingInt(@intCast(got[4])),
    };
}

test "DFU 1.1: DETACH -> reset -> multi-block DNLOAD -> manifest -> UPLOAD -> error/CLRSTATUS -> ABORT" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var flash = dfu.MemoryFlash(512){};
    var dfu_dev = dfu.DfuDevice.init(.{
        .transfer_size = 64,
        .start_in_runtime_mode = true,
    }, flash.backend());

    var cfg_buf: [64]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try dfu_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2005 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(dfu_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    var enum_dev = try hstack.enumerateRoot();

    // Runtime appIDLE -> DFU_DETACH -> appDETACH.
    try std.testing.expectEqual(dfu.DfuState.app_idle, dfu_dev.state);
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.detach,
        .w_value = 100,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(dfu.DfuState.app_detach, dfu_dev.state);
    try std.testing.expectEqual(@as(u32, 1), flash.detach_count);

    // USB bus reset transitions appDETACH -> dfuIDLE.
    hstack.detachDevice(enum_dev.address);
    enum_dev = try hstack.enumerateRoot();
    try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);

    // Download 160-byte firmware image in 3 blocks (64 + 64 + 32).
    var fw_img: [160]u8 = undefined;
    for (&fw_img, 0..) |*b, i| b.* = @truncate((i * 13) +% 7);

    var block: u16 = 0;
    var off: usize = 0;
    while (off < fw_img.len) : (block += 1) {
        const chunk = @min(fw_img.len - off, 64);
        try hstack.hcd.controlOut(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
            .b_request = dfu.DfuRequest.dnload,
            .w_value = block,
            .w_index = 0,
            .w_length = @intCast(chunk),
        }, fw_img[off .. off + chunk]);
        const st = try dfuGetStatus(&hstack, enum_dev.address);
        try std.testing.expectEqual(dfu.DfuStatus.ok, st.status);
        try std.testing.expectEqual(dfu.DfuState.dfu_dnload_idle, st.state);
        off += chunk;
    }

    // Zero-length DNLOAD triggers manifest.
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.dnload,
        .w_value = block,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    const manifest_st = try dfuGetStatus(&hstack, enum_dev.address);
    try std.testing.expectEqual(dfu.DfuStatus.ok, manifest_st.status);
    try std.testing.expectEqual(dfu.DfuState.dfu_idle, manifest_st.state);
    try std.testing.expect(flash.manifested);
    try std.testing.expectEqual(@as(usize, 160), flash.written_len);

    // Upload back the entire firmware image and verify byte-for-byte.
    var readback: [160]u8 = @splat(0);
    var up_off: usize = 0;
    var up_blk: u16 = 0;
    while (up_off < readback.len) : (up_blk += 1) {
        var tmp: [64]u8 = undefined;
        const got = try hstack.hcd.controlIn(enum_dev.address, 64, .{
            .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
            .b_request = dfu.DfuRequest.upload,
            .w_value = up_blk,
            .w_index = 0,
            .w_length = 64,
        }, &tmp);
        @memcpy(readback[up_off .. up_off + got.len], got);
        up_off += got.len;
        if (got.len < 64) break;
    }
    try std.testing.expectEqualSlices(u8, &fw_img, &readback);
    try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);

    // Inject write error -> dfuERROR -> CLRSTATUS recovers to dfuIDLE.
    flash.inject_write_error = .err_write;
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.dnload,
        .w_value = 0,
        .w_index = 0,
        .w_length = 16,
    }, fw_img[0..16]));
    const err_st = try dfuGetStatus(&hstack, enum_dev.address);
    try std.testing.expectEqual(dfu.DfuStatus.err_write, err_st.status);
    try std.testing.expectEqual(dfu.DfuState.dfu_error, err_st.state);

    flash.inject_write_error = null;
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.clrstatus,
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);

    // Mid-download DFU_ABORT resets cleanly to dfuIDLE.
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.dnload,
        .w_value = 0,
        .w_index = 0,
        .w_length = 16,
    }, fw_img[0..16]);
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.abort,
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(dfu.DfuState.dfu_idle, dfu_dev.state);
}

test "adversarial DFU: undersized resp_buf on GETSTATUS/GETSTATE stalls cleanly without OOB" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var flash = dfu.MemoryFlash(256){};
    var dfu_dev = dfu.DfuDevice.init(.{}, flash.backend());
    const drv = dfu_dev.classDriver();

    var tiny_status: [5]u8 = undefined;
    const act1 = drv.vtable.onControlSetup(drv.ptr, node.dcd(), .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = dfu.DfuRequest.getstatus,
        .w_value = 0,
        .w_index = 0,
        .w_length = 6,
    }, &tiny_status);
    try std.testing.expect(act1 == .stall);

    var empty_state: [0]u8 = .{};
    const act2 = drv.vtable.onControlSetup(drv.ptr, node.dcd(), .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = dfu.DfuRequest.getstate,
        .w_value = 0,
        .w_index = 0,
        .w_length = 1,
    }, &empty_state);
    try std.testing.expect(act2 == .stall);
}
