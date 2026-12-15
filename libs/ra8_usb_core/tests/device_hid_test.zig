//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback integration tests: Host HID <-> Device HID (Boot Keyboard & Mouse + Report Parser).

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const dev_hid = usb.device.hid;
const host_stack = usb.host.stack;
const host_hid = usb.host.hid;
const wire = usb.sim.wire_bus;

test "Host HID <-> Device HID Boot Keyboard: Report Descriptor parse, Protocol, LEDs, Keystrokes" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var hid_dev = dev_hid.HidDevice.init(.{
        .subclass = dev_hid.HidSubclass.boot,
        .interface_protocol = dev_hid.HidInterfaceProto.keyboard,
        .report_desc = &dev_hid.boot_keyboard_report_desc,
    });

    var cfg_buf: [64]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try hid_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2003 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(hid_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();

    var hhid = try host_hid.HostHid.attach(&hstack, enum_dev);
    defer hhid.detach(&hstack);

    // Fetch and parse HID Report Descriptor.
    const rdesc = try hhid.fetchReportDescriptor(&hstack);
    try std.testing.expectEqualSlices(u8, &dev_hid.boot_keyboard_report_desc, rdesc);
    const summary = try host_hid.parseReportDescriptor(rdesc);
    try std.testing.expectEqual(@as(u16, 0x01), summary.usage_page); // Generic Desktop
    try std.testing.expectEqual(@as(u16, 0x06), summary.top_usage); // Keyboard
    try std.testing.expectEqual(@as(u32, 64), summary.input_bits); // 8-byte boot kbd report
    try std.testing.expectEqual(@as(u32, 8), summary.output_bits); // 1-byte LED report

    // SET_PROTOCOL / GET_PROTOCOL / SET_IDLE.
    try hhid.setProtocol(&hstack, .boot);
    try std.testing.expectEqual(dev_hid.HidProtocol.boot, try hhid.getProtocol(&hstack));
    try hhid.setIdle(&hstack, 25, 0);
    try std.testing.expectEqual(@as(u8, 25), hid_dev.idle_rate);

    // Host sends CapsLock + NumLock LED report via SET_REPORT.
    try hhid.setReport(&hstack, 2, 0, &[_]u8{0x03});
    var led_buf: [8]u8 = undefined;
    const led_n = hid_dev.takeOutputReport(&led_buf).?;
    try std.testing.expectEqual(@as(usize, 1), led_n);
    try std.testing.expectEqual(@as(u8, 0x03), led_buf[0]);

    // Device sends Boot Keyboard report (Left Shift + 'A' keycode 0x04).
    const kbd_pkt = [_]u8{ 0x02, 0x00, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00 };
    try hid_dev.sendInputReport(node.dcd(), &kbd_pkt);
    var rx_buf: [16]u8 = undefined;
    const rx_n = try hhid.pollInputReport(&hstack, &rx_buf);
    const kbd = try host_hid.BootKeyboardReport.decode(rx_buf[0..rx_n]);
    try std.testing.expectEqual(@as(u8, 0x02), kbd.modifiers);
    try std.testing.expectEqual(@as(u8, 0x04), kbd.keys[0]);

    // GET_REPORT returns the cached input report.
    var get_buf: [8]u8 = undefined;
    const gn = try hhid.getReport(&hstack, 1, 0, &get_buf);
    try std.testing.expectEqualSlices(u8, &kbd_pkt, get_buf[0..gn]);
}

test "Host HID <-> Device HID Boot Mouse with Interrupt OUT" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var hid_dev = dev_hid.HidDevice.init(.{
        .subclass = dev_hid.HidSubclass.boot,
        .interface_protocol = dev_hid.HidInterfaceProto.mouse,
        .ep_out = ch9.EndpointAddr.init(1, .out),
        .report_desc = &dev_hid.boot_mouse_report_desc,
    });

    var cfg_buf: [64]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try hid_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2004 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(hid_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();
    var hhid = try host_hid.HostHid.attach(&hstack, enum_dev);
    defer hhid.detach(&hstack);

    const rdesc = try hhid.fetchReportDescriptor(&hstack);
    const summary = try host_hid.parseReportDescriptor(rdesc);
    try std.testing.expectEqual(@as(u16, 0x02), summary.top_usage); // Mouse
    try std.testing.expectEqual(@as(u32, 32), summary.input_bits); // 4-byte mouse report

    const mouse_pkt = [_]u8{ 0x01, @bitCast(@as(i8, -12)), @bitCast(@as(i8, 25)), @bitCast(@as(i8, -1)) };
    try hid_dev.sendInputReport(node.dcd(), &mouse_pkt);
    var rx: [8]u8 = undefined;
    const n = try hhid.pollInputReport(&hstack, &rx);
    const m = try host_hid.BootMouseReport.decode(rx[0..n]);
    try std.testing.expectEqual(@as(u8, 0x01), m.buttons);
    try std.testing.expectEqual(@as(i8, -12), m.dx);
    try std.testing.expectEqual(@as(i8, 25), m.dy);
    try std.testing.expectEqual(@as(i8, -1), m.wheel);

    // Send output report over Interrupt OUT endpoint.
    const out_payload = [_]u8{ 0xAA, 0x55 };
    _ = try hhid.sendOutputReport(&hstack, &out_payload);
    var dev_out: [8]u8 = undefined;
    const dev_out_n = hid_dev.takeOutputReport(&dev_out).?;
    try std.testing.expectEqualSlices(u8, &out_payload, dev_out[0..dev_out_n]);
}
