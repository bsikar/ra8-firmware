//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback edge-case tests: Composite USB Device (CDC-ACM + HID on one
//! DeviceStack), suspend/resume, VBUS detach, endpoint halt GET_STATUS, invalid
//! configuration/interface stalls, and recursive Hub subtree detach.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const cdc = usb.device.cdc_acm;
const dev_hid = usb.device.hid;
const host_stack = usb.host.stack;
const host_hid = usb.host.hid;
const host_hub = usb.host.hub;
const wire = usb.sim.wire_bus;
const vhub = usb.sim.virtual_hub;

test "Composite CDC-ACM + HID device shares one DeviceStack cleanly" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var cdc_dev = cdc.CdcAcmDevice.init(.{
        .comm_iface = 0,
        .data_iface = 1,
        .ep_notif = ch9.EndpointAddr.init(1, .in),
        .ep_in = ch9.EndpointAddr.init(2, .in),
        .ep_out = ch9.EndpointAddr.init(2, .out),
    });
    var hid_dev = dev_hid.HidDevice.init(.{
        .iface_num = 2,
        .ep_in = ch9.EndpointAddr.init(3, .in),
        .report_desc = &dev_hid.boot_keyboard_report_desc,
    });

    var cfg_buf: [256]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 3, .configuration_value = 1 });
    try cdc_dev.writeDescriptors(&w);
    try hid_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{
            .device_class = ch9.ClassCode.misc,
            .device_subclass = 0x02,
            .device_protocol = 0x01,
            .vendor_id = 0x045B,
            .product_id = 0x20FF,
        },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.registerClass(hid_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();
    try std.testing.expect(cdc_dev.configured and hid_dev.configured);

    // Exercise CDC bulk OUT and HID interrupt IN concurrently on the same composite device.
    const cdc_out = try hstack.hcd.openPipe(.{
        .dev_addr = enum_dev.address,
        .ep_addr = cdc_dev.cfg.ep_out,
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });
    _ = try hstack.hcd.bulkOut(cdc_out, "composite");
    var rx: [16]u8 = undefined;
    const rn = cdc_dev.read(node.dcd(), &rx);
    try std.testing.expectEqualStrings("composite", rx[0..rn]);

    var hhid = try host_hid.HostHid.attach(&hstack, enum_dev);
    defer hhid.detach(&hstack);
    try std.testing.expectEqual(@as(u8, 2), hhid.iface_num);
    const kbd = [_]u8{ 0, 0, 0x05, 0, 0, 0, 0, 0 };
    try hid_dev.sendInputReport(node.dcd(), &kbd);
    var hr: [8]u8 = undefined;
    const hn = try hhid.pollInputReport(&hstack, &hr);
    try std.testing.expectEqualSlices(u8, &kbd, hr[0..hn]);

    // Endpoint halt SET_FEATURE -> GET_STATUS(endpoint) reports bit 0 -> CLEAR_FEATURE clears it.
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.set_feature),
        .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
        .w_index = cdc_dev.cfg.ep_in.raw,
        .w_length = 0,
    }, &.{});
    var ep_st: [2]u8 = undefined;
    _ = try hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = cdc_dev.cfg.ep_in.raw,
        .w_length = 2,
    }, &ep_st);
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, &ep_st, .little));
    try hstack.clearEndpointHalt(enum_dev.address, cdc_dev.cfg.ep_in);
    _ = try hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = cdc_dev.cfg.ep_in.raw,
        .w_length = 2,
    }, &ep_st);
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, &ep_st, .little));

    // Invalid configuration value stalls EP0; Suspend/Resume preserves configured state.
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_configuration),
        .w_value = 9,
        .w_index = 0,
        .w_length = 0,
    }, &.{}));

    try dstack.handleEvent(.suspend_bus);
    try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
    try dstack.handleEvent(.resume_bus);
    try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);
    try dstack.handleEvent(.{ .vbus_change = false });
    try std.testing.expectEqual(ch9.DeviceState.detached, dstack.state);
    try std.testing.expect(!cdc_dev.configured);
}

test "HostStack.detachDevice recursively removes downstream Hub children" {
    var bus = wire.WireBus.init();
    const root_node = bus.rootNode();
    var hub_dev = vhub.VirtualHubDevice.init(&bus, 2);
    var hub_cfg: [64]u8 = undefined;
    var hw = desc.DescWriter.init(&hub_cfg);
    try hw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try hub_dev.writeDescriptors(&hw);
    _ = try hw.endConfig();
    var hub_stack = dev_stack.DeviceStack.init(root_node.dcd(), .{
        .device_desc = .{ .device_class = ch9.ClassCode.hub, .vendor_id = 0x045B, .product_id = 9 },
        .config_desc = hw.written(),
    });
    root_node.bindStack(&hub_stack);
    try hub_stack.registerClass(hub_dev.classDriver());
    try hub_stack.start();

    const p1 = try bus.downstreamNode(1);
    var hid_dev = dev_hid.HidDevice.init(.{});
    var hid_cfg: [64]u8 = undefined;
    var iw = desc.DescWriter.init(&hid_cfg);
    try iw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try hid_dev.writeDescriptors(&iw);
    _ = try iw.endConfig();
    var hid_stack = dev_stack.DeviceStack.init(p1.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2020 },
        .config_desc = iw.written(),
    });
    p1.bindStack(&hid_stack);
    try hid_stack.registerClass(hid_dev.classDriver());
    try hid_stack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const hub_enum = try hstack.enumerateRoot();
    var hhub = try host_hub.HostHub.attach(&hstack, hub_enum);
    try hhub.powerAllPorts(&hstack);
    _ = try hhub.scanAllPorts(&hstack);
    try std.testing.expectEqual(@as(usize, 2), hstack.activeDeviceCount());

    // Detaching the parent Hub recursively removes both Hub and its downstream child!
    hstack.detachDevice(hub_enum.address);
    try std.testing.expectEqual(@as(usize, 0), hstack.activeDeviceCount());
}

test "adversarial HostHid report descriptor overflow and USB/IP CmdSubmit bounds" {
    // 1. HID report_size * report_count u32 overflow returns InvalidDescriptor cleanly (no panic).
    const overflow_mul = [_]u8{
        0x77, 0x00, 0x00, 0x01, 0x00, // REPORT_SIZE = 0x00010000
        0x97, 0x00, 0x00, 0x01, 0x00, // REPORT_COUNT = 0x00010000
        0x81, 0x02, // INPUT (Main)
    };
    try std.testing.expectError(error.InvalidDescriptor, host_hid.parseReportDescriptor(&overflow_mul));

    // Cumulative input_bits u32 overflow returns InvalidDescriptor cleanly.
    const overflow_add = [_]u8{
        0x77, 0x00, 0x00, 0x00, 0x80, // REPORT_SIZE = 0x80000000
        0x95, 0x01, // REPORT_COUNT = 1
        0x81, 0x02, // INPUT #1
        0x81, 0x02, // INPUT #2 -> overflows u32
    };
    try std.testing.expectError(error.InvalidDescriptor, host_hid.parseReportDescriptor(&overflow_add));

    // 2. USB/IP VirtualUsbipServer rejects invalid ep/direction, huge IN length, and truncated OUT payload.
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var cdc_dev = cdc.CdcAcmDevice.init(.{});
    var cfg_buf: [128]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
    try cdc_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x1209, .product_id = 0x4553 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();
    var srv = usb.sim.usbip.VirtualUsbipServer.init(&hstack, enum_dev.address, "1-1");
    srv.imported = true;

    var cmd_raw: [48]u8 = @splat(0);
    var out_buf: [64]u8 = undefined;

    // Invalid ep=16 -> ProtocolError.
    const bad_ep = usb.sim.usbip.CmdSubmit{ .seqnum = 1, .direction = 1, .ep = 16, .transfer_buffer_length = 4 };
    _ = try bad_ep.encode(&cmd_raw);
    try std.testing.expectError(error.ProtocolError, srv.handleCmdSubmit(&cmd_raw, .bulk, &out_buf));

    // Huge IN transfer_buffer_length=0xFFFF_FFFF -> BufferTooSmall (no usize overflow).
    const huge_in = usb.sim.usbip.CmdSubmit{ .seqnum = 2, .direction = 1, .ep = 0, .transfer_buffer_length = 0xFFFF_FFFF };
    _ = try huge_in.encode(&cmd_raw);
    try std.testing.expectError(error.BufferTooSmall, srv.handleCmdSubmit(&cmd_raw, .control, &out_buf));

    // Truncated OUT payload (claims 16 bytes, packet has 0 payload bytes) -> ProtocolError.
    const trunc_out = usb.sim.usbip.CmdSubmit{ .seqnum = 3, .direction = 0, .ep = 0, .transfer_buffer_length = 16 };
    _ = try trunc_out.encode(&cmd_raw);
    try std.testing.expectError(error.ProtocolError, srv.handleCmdSubmit(&cmd_raw, .control, &out_buf));
}
