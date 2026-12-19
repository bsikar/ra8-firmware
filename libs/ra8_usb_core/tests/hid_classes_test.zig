//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! End-to-end Device & Host HID tests covering Keyboard, Media/Consumer-Control,
//! and Vendor-Defined HID (including Feature reports and composite multi-HID)
//! (RA8FW-1740).

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const composite = usb.device.composite;
const dev_hid = usb.device.hid;
const host_stack = usb.host.stack;
const host_hid = usb.host.hid;
const wire = usb.sim.wire_bus;

test "HID Media/Consumer-Control device & host report descriptor and media keys" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var media_dev = dev_hid.HidDevice.init(.{
        .subclass = dev_hid.HidSubclass.none,
        .interface_protocol = dev_hid.HidInterfaceProto.none,
        .report_desc = &dev_hid.consumer_control_report_desc,
    });
    var cfg_buf: [64]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try media_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2030 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(media_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();
    var hhid = try host_hid.HostHid.attach(&hstack, dev);
    defer hhid.detach(&hstack);

    const rdesc = try hhid.fetchReportDescriptor(&hstack);
    const summary = try host_hid.parseReportDescriptor(rdesc);
    try std.testing.expect(summary.isConsumerControl());
    try std.testing.expectEqual(@as(u16, 0x000C), summary.usage_page);
    try std.testing.expectEqual(@as(u16, 0x0001), summary.top_usage);
    try std.testing.expectEqual(@as(u32, 16), summary.input_bits);

    // Device sends Play/Pause + Volume Up -> Host decodes ConsumerControlReport.
    try media_dev.sendConsumerReport(node.dcd(), .{ .play_pause = true, .volume_up = true });
    const rep = try hhid.pollConsumerReport(&hstack);
    try std.testing.expect(rep.play_pause and rep.volume_up);
    try std.testing.expect(!rep.mute and !rep.next_track);

    // Device sends Mute + Next Track.
    try media_dev.sendConsumerReport(node.dcd(), .{ .mute = true, .next_track = true });
    const rep2 = try hhid.pollConsumerReport(&hstack);
    try std.testing.expect(rep2.mute and rep2.next_track and !rep2.play_pause);
}

test "Vendor-Defined HID (0xFF00): 64-byte Interrupt IN/OUT and Feature Report roundtrip" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var vnd_dev = dev_hid.HidDevice.init(.{
        .subclass = dev_hid.HidSubclass.none,
        .interface_protocol = dev_hid.HidInterfaceProto.none,
        .ep_in = ch9.EndpointAddr.init(1, .in),
        .ep_out = ch9.EndpointAddr.init(1, .out),
        .ep_mps = 64,
        .report_desc = &dev_hid.vendor_hid_report_desc,
    });
    var cfg_buf: [64]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try vnd_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2031 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(vnd_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();
    var hhid = try host_hid.HostHid.attach(&hstack, dev);
    defer hhid.detach(&hstack);

    const rdesc = try hhid.fetchReportDescriptor(&hstack);
    const summary = try host_hid.parseReportDescriptor(rdesc);
    try std.testing.expect(summary.isVendorDefined());
    try std.testing.expectEqual(@as(u16, 0xFF00), summary.usage_page);
    try std.testing.expectEqual(@as(u32, 64 * 8), summary.input_bits);
    try std.testing.expectEqual(@as(u32, 64 * 8), summary.output_bits);
    try std.testing.expectEqual(@as(u32, 64 * 8), summary.feature_bits);

    // 64-byte bidirectional vendor interrupt reports.
    var tx_out: [64]u8 = undefined;
    var tx_in: [64]u8 = undefined;
    for (0..64) |i| {
        tx_out[i] = @truncate(i +% 0x10);
        tx_in[i] = @truncate(0xFF - i);
    }
    try std.testing.expectEqual(@as(usize, 64), try hhid.sendVendorReport(&hstack, &tx_out));
    var dev_rx: [64]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 64), vnd_dev.takeOutputReport(&dev_rx).?);
    try std.testing.expectEqualSlices(u8, &tx_out, &dev_rx);

    try vnd_dev.sendInputReport(node.dcd(), &tx_in);
    var host_rx: [64]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 64), try hhid.pollVendorReport(&hstack, &host_rx));
    try std.testing.expectEqualSlices(u8, &tx_in, &host_rx);

    // Feature report SET_REPORT(Feature) -> device consumes -> device updates -> GET_REPORT(Feature).
    const feat_set = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x02, 0x03, 0x04 };
    try hhid.setFeatureReport(&hstack, 0, &feat_set);
    var dev_feat: [16]u8 = undefined;
    const dfn = vnd_dev.takeFeatureReport(&dev_feat).?;
    try std.testing.expectEqualSlices(u8, &feat_set, dev_feat[0..dfn]);

    const feat_reply = [_]u8{ 0xCA, 0xFE, 0xBA, 0xBE, 0x42 };
    try vnd_dev.setFeatureReport(&feat_reply);
    var host_feat: [16]u8 = undefined;
    const hfn = try hhid.getFeatureReport(&hstack, 0, &host_feat);
    try std.testing.expectEqualSlices(u8, &feat_reply, host_feat[0..hfn]);
}

test "Composite 3-interface HID (Keyboard + Consumer Control + Vendor HID) on Device & Host" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var b = composite.CompositeBuilder.init(.{ .vendor_id = 0x045B, .product_id = 0x2032 });
    const kbd_cfg = try b.addHid(.{
        .subclass = dev_hid.HidSubclass.boot,
        .interface_protocol = dev_hid.HidInterfaceProto.keyboard,
        .report_desc = &dev_hid.boot_keyboard_report_desc,
    });
    const media_cfg = try b.addHid(.{
        .report_desc = &dev_hid.consumer_control_report_desc,
    });
    const vnd_cfg = try b.addHid(.{
        .with_out_ep = true,
        .report_desc = &dev_hid.vendor_hid_report_desc,
    });

    var kbd_dev = dev_hid.HidDevice.init(kbd_cfg);
    var media_dev = dev_hid.HidDevice.init(media_cfg);
    var vnd_dev = dev_hid.HidDevice.init(vnd_cfg);

    var cfg_buf: [256]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try b.beginConfig(&w);
    try kbd_dev.writeDescriptors(&w);
    try media_dev.writeDescriptors(&w);
    try vnd_dev.writeDescriptors(&w);
    _ = try w.endConfig();
    _ = try composite.CompositeBuilder.validateConfig(w.written());

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = b.buildDeviceDesc(),
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(kbd_dev.classDriver());
    try dstack.registerClass(media_dev.classDriver());
    try dstack.registerClass(vnd_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();

    // Host attaches simultaneously to all 3 HID interfaces by interface number!
    var h_kbd = try host_hid.HostHid.attachInterface(&hstack, dev, kbd_cfg.iface_num);
    defer h_kbd.detach(&hstack);
    var h_media = try host_hid.HostHid.attachInterface(&hstack, dev, media_cfg.iface_num);
    defer h_media.detach(&hstack);
    var h_vnd = try host_hid.HostHid.attachInterface(&hstack, dev, vnd_cfg.iface_num);
    defer h_vnd.detach(&hstack);

    try std.testing.expect((try host_hid.parseReportDescriptor(try h_kbd.fetchReportDescriptor(&hstack))).isKeyboard());
    try std.testing.expect((try host_hid.parseReportDescriptor(try h_media.fetchReportDescriptor(&hstack))).isConsumerControl());
    try std.testing.expect((try host_hid.parseReportDescriptor(try h_vnd.fetchReportDescriptor(&hstack))).isVendorDefined());

    // Keyboard IDLE GET/SET + keystroke + LED.
    try h_kbd.setIdle(&hstack, 12, 0);
    try std.testing.expectEqual(@as(u8, 12), try h_kbd.getIdle(&hstack, 0));
    try kbd_dev.sendKeyboardReport(node.dcd(), dev_hid.KeyboardMod.left_ctrl, .{ 0x06, 0, 0, 0, 0, 0 }); // Ctrl+C
    const krep = try h_kbd.pollKeyboardReport(&hstack);
    try std.testing.expectEqual(dev_hid.KeyboardMod.left_ctrl, krep.modifiers);
    try std.testing.expectEqual(@as(u8, 0x06), krep.keys[0]);

    // Consumer control simultaneously.
    try media_dev.sendConsumerReport(node.dcd(), .{ .volume_down = true });
    const mrep = try h_media.pollConsumerReport(&hstack);
    try std.testing.expect(mrep.volume_down);

    // Vendor HID simultaneously.
    const cmd = [_]u8{ 0x5A, 0xA5, 0x01, 0x02 };
    _ = try h_vnd.sendVendorReport(&hstack, &cmd);
    var vrx: [16]u8 = undefined;
    try std.testing.expectEqualSlices(u8, &cmd, vrx[0..vnd_dev.takeOutputReport(&vrx).?]);
}
