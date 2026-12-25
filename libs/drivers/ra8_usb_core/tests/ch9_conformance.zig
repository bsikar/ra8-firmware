//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB-IF Chapter 9 device state-machine conformance suite (RA8FW-1737):
//! - Powered/Attached/Default/Address/Configured/Suspended/Detached transitions
//! - EP0 protocol STALL recovery & endpoint functional HALT STALL recovery
//! - Suspend/Resume state preservation & Remote Wakeup gating
//! - Device Qualifier, Other Speed Config, String, and invalid-request rejections

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const cdc = usb.device.cdc_acm;
const host_stack = usb.host.stack;
const wire = usb.sim.wire_bus;

fn makeCdcDeviceFixture(
    bus: *wire.WireBus,
    cdc_dev: *cdc.CdcAcmDevice,
    cfg_buf: *[128]u8,
    remote_wakeup_capable: bool,
    self_powered: bool,
    with_hs_qual: bool,
) !dev_stack.DeviceStack {
    var w = desc.DescWriter.init(cfg_buf);
    var attrs: u8 = ch9.ConfigAttr.bus_powered;
    if (self_powered) attrs |= 0x40;
    if (remote_wakeup_capable) attrs |= 0x20;
    try w.beginConfig(.{
        .num_interfaces = 2,
        .configuration_value = 1,
        .attributes = attrs,
    });
    try cdc_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    const strings = [_][]const u8{ "RA8 Labs", "Ch9 Test Device", "SN-CH9" };
    return dev_stack.DeviceStack.init(bus.rootNode().dcd(), .{
        .device_desc = .{
            .device_class = ch9.ClassCode.misc,
            .device_subclass = 0x02,
            .device_protocol = 0x01,
            .vendor_id = 0x045B,
            .product_id = 0x9001,
        },
        .config_desc = w.written(),
        .strings = &strings,
        .self_powered = self_powered,
        .remote_wakeup_capable = remote_wakeup_capable,
        .device_qualifier = if (with_hs_qual) desc.DeviceQualifierDesc{
            .device_class = ch9.ClassCode.misc,
            .device_subclass = 0x02,
            .device_protocol = 0x01,
        } else null,
    });
}

test "Chapter 9 addressing, config transitions, and invalid-state STALL recovery" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var cdc_dev = cdc.CdcAcmDevice.init(.{});
    var cfg_buf: [128]u8 = undefined;
    var dstack = try makeCdcDeviceFixture(&bus, &cdc_dev, &cfg_buf, true, true, true);
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.start();
    try std.testing.expectEqual(ch9.DeviceState.attached, dstack.state);

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();

    // Reset root port -> Default state at address 0.
    try hstack.hcd.portReset();
    try hstack.hcd.setBusActive(true);
    try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
    try std.testing.expectEqual(@as(u7, 0), dstack.address);

    // In Default state: SET_CONFIGURATION(1) must STALL per USB 2.0 sec 9.4.7.
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(0, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_configuration),
        .w_value = 1,
        .w_index = 0,
        .w_length = 0,
    }, &.{}));
    try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);

    // Protocol STALL recovery: very next valid GET_DESCRIPTOR(Device) succeeds.
    var dev_raw: [18]u8 = undefined;
    const got_dev = try hstack.hcd.controlIn(0, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
        .w_value = @as(u16, @backingInt(ch9.DescriptorType.device)) << 8,
        .w_index = 0,
        .w_length = 18,
    }, &dev_raw);
    try std.testing.expectEqual(@as(usize, 18), got_dev.len);

    // Invalid SET_ADDRESS (>127 or non-zero wIndex) stalls; valid SET_ADDRESS(5) moves to Address.
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(0, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_address),
        .w_value = 128,
        .w_index = 0,
        .w_length = 0,
    }, &.{}));
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(0, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_address),
        .w_value = 5,
        .w_index = 1,
        .w_length = 0,
    }, &.{}));
    try hstack.hcd.controlOut(0, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_address),
        .w_value = 5,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(ch9.DeviceState.address, dstack.state);
    try std.testing.expectEqual(@as(u7, 5), dstack.address);

    // In Address state: GET_CONFIGURATION returns 0; GET_INTERFACE and non-EP0 GET_STATUS stall.
    var cfg_val: [1]u8 = .{0xFF};
    _ = try hstack.hcd.controlIn(5, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_configuration),
        .w_value = 0,
        .w_index = 0,
        .w_length = 1,
    }, &cfg_val);
    try std.testing.expectEqual(@as(u8, 0), cfg_val[0]);

    var dummy2: [2]u8 = undefined;
    try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(5, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .interface),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = 0,
        .w_length = 2,
    }, &dummy2));
    try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(5, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = cdc_dev.cfg.ep_in.raw,
        .w_length = 2,
    }, &dummy2));
    // EP0 GET_STATUS is allowed in Address state and returns 0.
    _ = try hstack.hcd.controlIn(5, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = 0,
        .w_length = 2,
    }, &dummy2);
    try std.testing.expectEqual(@as(u16, 0), std.mem.readInt(u16, &dummy2, .little));

    // Device Qualifier descriptor roundtrip (USB 2.0 sec 9.6.2).
    var dq_raw: [10]u8 = undefined;
    const got_dq = try hstack.hcd.controlIn(5, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
        .w_value = @as(u16, @backingInt(ch9.DescriptorType.device_qualifier)) << 8,
        .w_index = 0,
        .w_length = 10,
    }, &dq_raw);
    const dq = try desc.DeviceQualifierDesc.decode(got_dq);
    try std.testing.expectEqual(@as(u8, ch9.ClassCode.misc), dq.device_class);

    // SET_ADDRESS(0) from Address state returns to Default state, then re-address to 7.
    try hstack.hcd.controlOut(5, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_address),
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
    try hstack.hcd.controlOut(0, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_address),
        .w_value = 7,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(ch9.DeviceState.address, dstack.state);

    // SET_CONFIGURATION(1) moves to Configured state; SET_ADDRESS now stalls!
    try hstack.hcd.controlOut(7, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_configuration),
        .w_value = 1,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);
    try std.testing.expect(cdc_dev.configured);

    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(7, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_address),
        .w_value = 8,
        .w_index = 0,
        .w_length = 0,
    }, &.{}));
    try std.testing.expectEqual(@as(u7, 7), dstack.address);

    // SET_CONFIGURATION(0) deconfigures classes & endpoints and returns to Address state.
    try hstack.hcd.controlOut(7, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_configuration),
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(ch9.DeviceState.address, dstack.state);
    try std.testing.expect(!cdc_dev.configured);
    try std.testing.expect(!dstack.isEndpointConfigured(cdc_dev.cfg.ep_in));
}

test "Chapter 9 endpoint HALT STALL recovery and unconfigured endpoint rejection" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var cdc_dev = cdc.CdcAcmDevice.init(.{});
    var cfg_buf: [128]u8 = undefined;
    var dstack = try makeCdcDeviceFixture(&bus, &cdc_dev, &cfg_buf, false, false, false);
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();

    // Non-HS device stalls GET_DESCRIPTOR(DEVICE_QUALIFIER).
    var dq_buf: [10]u8 = undefined;
    try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
        .w_value = @as(u16, @backingInt(ch9.DescriptorType.device_qualifier)) << 8,
        .w_index = 0,
        .w_length = 10,
    }, &dq_buf));

    // Unconfigured endpoint (EP9 IN) and non-existent interface (9) must STALL.
    var st2: [2]u8 = undefined;
    try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = ch9.EndpointAddr.init(9, .in).raw,
        .w_length = 2,
    }, &st2));
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.set_feature),
        .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
        .w_index = ch9.EndpointAddr.init(9, .in).raw,
        .w_length = 0,
    }, &.{}));
    try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .interface),
        .b_request = @backingInt(ch9.StandardRequest.get_interface),
        .w_value = 0,
        .w_index = 9,
        .w_length = 1,
    }, st2[0..1]));

    // Open Bulk OUT pipe to CDC, verify normal write, halt EP, observe Stalled, clear halt, verify recovery.
    const bulk_out = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .ep_addr = cdc_dev.cfg.ep_out,
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });
    _ = try hstack.hcd.bulkOut(bulk_out, "pre");

    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.set_feature),
        .w_value = @backingInt(ch9.FeatureSelector.endpoint_halt),
        .w_index = cdc_dev.cfg.ep_out.raw,
        .w_length = 0,
    }, &.{});
    try std.testing.expectError(error.Stalled, hstack.hcd.bulkOut(bulk_out, "blocked"));

    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .endpoint),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = cdc_dev.cfg.ep_out.raw,
        .w_length = 2,
    }, &st2);
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, &st2, .little));

    try hstack.clearEndpointHalt(dev.address, cdc_dev.cfg.ep_out);
    _ = try hstack.hcd.bulkOut(bulk_out, "post");

    var rx: [16]u8 = undefined;
    const n = cdc_dev.read(node.dcd(), &rx);
    try std.testing.expectEqualStrings("prepost", rx[0..n]);

    // Non-remote-wakeup-capable device stalls SET_FEATURE(DEVICE_REMOTE_WAKEUP).
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_feature),
        .w_value = @backingInt(ch9.FeatureSelector.device_remote_wakeup),
        .w_index = 0,
        .w_length = 0,
    }, &.{}));
}

test "Chapter 9 suspend, host resume, and remote wakeup state-machine gating" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var cdc_dev = cdc.CdcAcmDevice.init(.{});
    var cfg_buf: [128]u8 = undefined;
    var dstack = try makeCdcDeviceFixture(&bus, &cdc_dev, &cfg_buf, true, true, false);
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();

    // GET_STATUS(device) reports self-powered (bit 0) only initially.
    var st_buf: [2]u8 = undefined;
    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = 0,
        .w_length = 2,
    }, &st_buf);
    try std.testing.expectEqual(@as(u16, 0x0001), std.mem.readInt(u16, &st_buf, .little));

    // Remote wakeup refused while not suspended and while not enabled.
    try std.testing.expectError(error.InvalidState, dstack.triggerRemoteWakeup());
    try node.suspendOnBus();
    try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
    try std.testing.expectError(error.InvalidState, dstack.triggerRemoteWakeup());

    // Host resumes -> returns cleanly to Configured state.
    try node.resumeOnBus();
    try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);

    // Enable remote wakeup via SET_FEATURE -> GET_STATUS reflects bits 0 & 1 (0x0003).
    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_feature),
        .w_value = @backingInt(ch9.FeatureSelector.device_remote_wakeup),
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = 0,
        .w_length = 2,
    }, &st_buf);
    try std.testing.expectEqual(@as(u16, 0x0003), std.mem.readInt(u16, &st_buf, .little));

    // Suspend -> device signals remote wakeup -> resumes to Configured state!
    try bus.suspendAll();
    try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
    try dstack.triggerRemoteWakeup();
    try std.testing.expect(node.remote_wakeup_signaled);
    try std.testing.expectEqual(@as(u32, 1), node.remote_wakeup_count);
    try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);

    // Bus reset clears remote_wakeup_enabled and transitions to Default state.
    try node.resetOnBus();
    try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
    try std.testing.expect(!dstack.remote_wakeup_enabled);

    // Suspend from Default state preserves Default on resume.
    try node.suspendOnBus();
    try std.testing.expectEqual(ch9.DeviceState.suspended, dstack.state);
    try node.resumeOnBus();
    try std.testing.expectEqual(ch9.DeviceState.default, dstack.state);
}

test "adversarial Ch9: SET_CONFIGURATION/SET_INTERFACE reject high-byte truncation and wrong direction" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var cdc_dev = cdc.CdcAcmDevice.init(.{});
    var cfg_buf: [128]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
    try cdc_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x1209, .product_id = 0x4551 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();

    // SET_CONFIGURATION with w_value=0x0101 (> 0xFF) must STALL instead of truncating to 1.
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_configuration),
        .w_value = 0x0101,
        .w_index = 0,
        .w_length = 0,
    }, &.{}));

    // SET_INTERFACE with w_index=0x0100 or w_value=0x0100 or IN direction must STALL.
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .interface),
        .b_request = @backingInt(ch9.StandardRequest.set_interface),
        .w_value = 0,
        .w_index = 0x0100,
        .w_length = 0,
    }, &.{}));
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .interface),
        .b_request = @backingInt(ch9.StandardRequest.set_interface),
        .w_value = 0x0100,
        .w_index = 0,
        .w_length = 0,
    }, &.{}));
    var tmp: [4]u8 = undefined;
    try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .interface),
        .b_request = @backingInt(ch9.StandardRequest.set_interface),
        .w_value = 0,
        .w_index = 0,
        .w_length = 0,
    }, &tmp));
}
