//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end wire-loopback tests for Composite USB Device descriptor builder
//! and multi-interface routing across CDC-ACM + MSC-BOT + DFU 1.1 (RA8FW-1738).

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const composite = usb.device.composite;
const cdc = usb.device.cdc_acm;
const msc = usb.device.msc_bot;
const dfu = usb.device.dfu;
const host_stack = usb.host.stack;
const host_msc = usb.host.msc;
const wire = usb.sim.wire_bus;

test "CompositeBuilder CDC-ACM + MSC + DFU descriptor validation and collision detection" {
    const layout = try composite.CompositeBuilder.initCdcMscDfu(
        .{ .vendor_id = 0x045B, .product_id = 0x2105 },
        .{},
        .{},
        .{ .start_in_runtime_mode = false },
    );

    // Device descriptor uses IAD composite triplet (0xEF/0x02/0x01).
    try std.testing.expectEqual(ch9.ClassCode.misc, layout.device_desc.device_class);
    try std.testing.expectEqual(@as(u8, 0x02), layout.device_desc.device_subclass);
    try std.testing.expectEqual(@as(u8, 0x01), layout.device_desc.device_protocol);

    // 4 contiguous interfaces: CDC (0,1), MSC (2), DFU (3).
    try std.testing.expectEqual(@as(u8, 4), layout.builder.interfaceCount());
    try std.testing.expectEqual(@as(u8, 0), layout.cdc_cfg.comm_iface);
    try std.testing.expectEqual(@as(u8, 1), layout.cdc_cfg.data_iface);
    try std.testing.expectEqual(@as(u8, 2), layout.msc_cfg.iface_num);
    try std.testing.expectEqual(@as(u8, 3), layout.dfu_cfg.iface_num);

    // Distinct non-overlapping endpoint allocations.
    try std.testing.expect(layout.cdc_cfg.ep_notif.raw != layout.cdc_cfg.ep_in.raw);
    try std.testing.expect(layout.cdc_cfg.ep_in.raw != layout.msc_cfg.ep_in.raw);
    try std.testing.expect(layout.cdc_cfg.ep_out.raw != layout.msc_cfg.ep_out.raw);

    // Interface owner lookup matches every function.
    try std.testing.expectEqual(composite.FunctionKind.cdc_acm, layout.builder.ownerOfInterface(0).?.kind);
    try std.testing.expectEqual(composite.FunctionKind.cdc_acm, layout.builder.ownerOfInterface(1).?.kind);
    try std.testing.expectEqual(composite.FunctionKind.msc_bot, layout.builder.ownerOfInterface(2).?.kind);
    try std.testing.expectEqual(composite.FunctionKind.dfu, layout.builder.ownerOfInterface(3).?.kind);
    try std.testing.expect(layout.builder.ownerOfInterface(4) == null);

    // Explicit endpoint reservation catches duplicate collision & EP0.
    var b = layout.builder;
    try std.testing.expectError(error.InvalidArg, b.reserveEndpoint(ch9.EndpointAddr.init(0, .in)));
    try std.testing.expectError(error.NoResources, b.reserveEndpoint(layout.cdc_cfg.ep_in));
    try std.testing.expectError(error.NoResources, b.reserveEndpoint(layout.msc_cfg.ep_out));
}

test "Composite CDC-ACM + MSC-BOT + DFU 1.1 concurrent multi-interface routing over WireBus" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    const layout = try composite.CompositeBuilder.initCdcMscDfu(
        .{ .vendor_id = 0x045B, .product_id = 0x2106 },
        .{},
        .{},
        .{ .start_in_runtime_mode = false },
    );

    var cdc_dev = cdc.CdcAcmDevice.init(layout.cdc_cfg);
    var disk = msc.RamDisk(8, 512){};
    var msc_dev = msc.MscBotDevice.init(layout.msc_cfg, disk.blockDevice());
    var flash = dfu.MemoryFlash(512){};
    var dfu_dev = dfu.DfuDevice.init(layout.dfu_cfg, flash.backend());

    var cfg_buf: [384]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try layout.builder.beginConfig(&w);
    try cdc_dev.writeDescriptors(&w);
    try msc_dev.writeDescriptors(&w);
    try dfu_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    const summary = try composite.CompositeBuilder.validateConfig(w.written());
    try std.testing.expectEqual(@as(u8, 4), summary.num_interfaces);
    try std.testing.expectEqual(@as(u8, 1), summary.num_iads);
    try std.testing.expectEqual(@as(u8, 5), summary.num_alt0_endpoints);

    const strings = [_][]const u8{ "RA8 Labs", "RA8 CDC+MSC+DFU", "COMP-001" };
    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = layout.device_desc,
        .config_desc = w.written(),
        .strings = &strings,
    });
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.registerClass(msc_dev.classDriver());
    try dstack.registerClass(dfu_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();
    try std.testing.expectEqual(@as(u8, 4), dev.config_desc.num_interfaces);
    try std.testing.expect(cdc_dev.configured and msc_dev.configured);

    // 1. CDC-ACM control (iface 0) + bulk data streaming (data iface 1).
    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = cdc.CdcRequest.set_control_line_state,
        .w_value = 0x0003,
        .w_index = layout.cdc_cfg.comm_iface,
        .w_length = 0,
    }, &.{});
    try std.testing.expect(cdc_dev.line_state.dtr and cdc_dev.line_state.rts);

    const cdc_out = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .ep_addr = layout.cdc_cfg.ep_out,
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });
    const cdc_in = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .ep_addr = layout.cdc_cfg.ep_in,
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });
    _ = try hstack.hcd.bulkOut(cdc_out, "hello-composite");
    var cdc_rx: [32]u8 = undefined;
    const rn = cdc_dev.read(node.dcd(), &cdc_rx);
    try std.testing.expectEqualStrings("hello-composite", cdc_rx[0..rn]);
    _ = try cdc_dev.write(node.dcd(), "ack-cdc");
    var host_cdc: [32]u8 = undefined;
    const hcn = try hstack.hcd.bulkIn(cdc_in, &host_cdc);
    try std.testing.expectEqualStrings("ack-cdc", host_cdc[0..hcn]);

    // 2. MSC-BOT (iface 2) block read/write via HostMsc simultaneously.
    var hmsc = try host_msc.HostMsc.attach(&hstack, dev);
    defer hmsc.detach(&hstack);
    try std.testing.expectEqual(layout.msc_cfg.iface_num, hmsc.iface_num);

    var sector_tx: [512]u8 = @splat(0x3C);
    sector_tx[0] = 0xDE;
    sector_tx[511] = 0xAD;
    try hmsc.write10(&hstack, 0, 2, 1, &sector_tx);
    var sector_rx: [512]u8 = @splat(0);
    try hmsc.read10(&hstack, 0, 2, 1, &sector_rx);
    try std.testing.expectEqualSlices(u8, &sector_tx, &sector_rx);

    // 3. DFU 1.1 (iface 3) firmware download, manifest, and upload readback.
    const fw = "RA8-COMPOSITE-DFU-PAYLOAD-1234567890";
    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.dnload,
        .w_value = 0,
        .w_index = layout.dfu_cfg.iface_num,
        .w_length = fw.len,
    }, fw);
    var dfu_st: [6]u8 = undefined;
    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = dfu.DfuRequest.getstatus,
        .w_value = 0,
        .w_index = layout.dfu_cfg.iface_num,
        .w_length = 6,
    }, &dfu_st);
    try std.testing.expectEqual(@as(u8, @backingInt(dfu.DfuState.dfu_dnload_idle)), dfu_st[4]);

    // ZLP manifest.
    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = dfu.DfuRequest.dnload,
        .w_value = 1,
        .w_index = layout.dfu_cfg.iface_num,
        .w_length = 0,
    }, &.{});
    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = dfu.DfuRequest.getstatus,
        .w_value = 0,
        .w_index = layout.dfu_cfg.iface_num,
        .w_length = 6,
    }, &dfu_st);
    try std.testing.expect(flash.manifested);
    try std.testing.expectEqual(@as(usize, fw.len), flash.written_len);

    var up_buf: [64]u8 = undefined;
    const up_got = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = dfu.DfuRequest.upload,
        .w_value = 0,
        .w_index = layout.dfu_cfg.iface_num,
        .w_length = 64,
    }, &up_buf);
    try std.testing.expectEqualStrings(fw, up_got);

    // 4. Cross-interface isolation: CDC request sent to MSC iface stalls; MSC endpoint halt does not affect CDC!
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = cdc.CdcRequest.set_control_line_state,
        .w_value = 0x0001,
        .w_index = layout.msc_cfg.iface_num,
        .w_length = 0,
    }, &.{}));

    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.set_feature),
        .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
        .w_index = layout.msc_cfg.ep_out.raw,
        .w_length = 0,
    }, &.{});
    _ = try hstack.hcd.bulkOut(cdc_out, "still-works");
    const rn2 = cdc_dev.read(node.dcd(), &cdc_rx);
    try std.testing.expectEqualStrings("still-works", cdc_rx[0..rn2]);
}

test "CompositeBuilder rolls back interface and endpoint state on allocation failure" {
    var b = composite.CompositeBuilder.init(.{ .vendor_id = 0x045B, .product_id = 0x2199 });
    // Exhaust all IN endpoints 1..15 so addCdcAcm fails mid-allocation after claiming interfaces.
    var ep: u4 = 1;
    while (true) : (ep += 1) {
        try b.reserveEndpoint(ch9.EndpointAddr.init(ep, .in));
        if (ep == 15) break;
    }
    const before_iface = b.next_iface;
    const before_in = b.used_ep_in;
    const before_out = b.used_ep_out;
    const before_slots = b.slot_count;
    const before_iad = b.uses_iad;

    try std.testing.expectError(error.NoResources, b.addCdcAcm(.{}));
    try std.testing.expectEqual(before_iface, b.next_iface);
    try std.testing.expectEqual(before_in, b.used_ep_in);
    try std.testing.expectEqual(before_out, b.used_ep_out);
    try std.testing.expectEqual(before_slots, b.slot_count);
    try std.testing.expectEqual(before_iad, b.uses_iad);
}
