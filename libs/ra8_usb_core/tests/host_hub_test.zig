//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback integration tests: Host Hub + External Downstream Enumeration
//! (4-port VirtualHub on root port with live MSC & HID devices behind it + hot-unplug).

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const dev_msc = usb.device.msc_bot;
const dev_hid = usb.device.hid;
const host_stack = usb.host.stack;
const host_hub = usb.host.hub;
const host_msc = usb.host.msc;
const host_hid = usb.host.hid;
const wire = usb.sim.wire_bus;
const vhub = usb.sim.virtual_hub;

test "Host Hub enumerates external MSC (port 1) + HID Mouse (port 2) concurrently and handles hot-unplug" {
    var bus = wire.WireBus.init();

    // Root Port: 4-port Virtual Hub
    const root_node = bus.rootNode();
    var hub_dev = vhub.VirtualHubDevice.init(&bus, 4);
    var hub_cfg_buf: [64]u8 = undefined;
    var hw = desc.DescWriter.init(&hub_cfg_buf);
    try hw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try hub_dev.writeDescriptors(&hw);
    _ = try hw.endConfig();

    var hub_stack = dev_stack.DeviceStack.init(root_node.dcd(), .{
        .device_desc = .{
            .device_class = ch9.ClassCode.hub,
            .vendor_id = 0x045B,
            .product_id = 0x0009,
        },
        .config_desc = hw.written(),
    });
    root_node.bindStack(&hub_stack);
    try hub_stack.registerClass(hub_dev.classDriver());
    try hub_stack.start();

    // Downstream Hub Port 1: MSC RamDisk
    const p1_node = try bus.downstreamNode(1);
    var disk = dev_msc.RamDisk(8, 512){};
    var msc_dev = dev_msc.MscBotDevice.init(.{}, disk.blockDevice());
    var msc_cfg_buf: [64]u8 = undefined;
    var mw = desc.DescWriter.init(&msc_cfg_buf);
    try mw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try msc_dev.writeDescriptors(&mw);
    _ = try mw.endConfig();
    var msc_stack = dev_stack.DeviceStack.init(p1_node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2010 },
        .config_desc = mw.written(),
    });
    p1_node.bindStack(&msc_stack);
    try msc_stack.registerClass(msc_dev.classDriver());
    try msc_stack.start();

    // Downstream Hub Port 2: HID Boot Mouse
    const p2_node = try bus.downstreamNode(2);
    var hid_dev = dev_hid.HidDevice.init(.{
        .subclass = dev_hid.HidSubclass.boot,
        .interface_protocol = dev_hid.HidInterfaceProto.mouse,
        .report_desc = &dev_hid.boot_mouse_report_desc,
    });
    var hid_cfg_buf: [64]u8 = undefined;
    var iw = desc.DescWriter.init(&hid_cfg_buf);
    try iw.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try hid_dev.writeDescriptors(&iw);
    _ = try iw.endConfig();
    var hid_stack = dev_stack.DeviceStack.init(p2_node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2011 },
        .config_desc = iw.written(),
    });
    p2_node.bindStack(&hid_stack);
    try hid_stack.registerClass(hid_dev.classDriver());
    try hid_stack.start();

    // Host brings up root port and enumerates Hub.
    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const hub_enum = try hstack.enumerateRoot();
    try std.testing.expectEqual(ch9.ClassCode.hub, hub_enum.device_desc.device_class);

    var hhub = try host_hub.HostHub.attach(&hstack, hub_enum);
    defer hhub.detach(&hstack);
    try std.testing.expectEqual(@as(u8, 4), hhub.hub_desc.num_ports);

    // Power all downstream ports -> status-change bitmap flags ports 1 & 2.
    try hhub.powerAllPorts(&hstack);
    const changes = try hhub.pollStatusChange(&hstack);
    try std.testing.expect((changes & (1 << 1)) != 0);
    try std.testing.expect((changes & (1 << 2)) != 0);

    // Scan and enumerate all downstream ports!
    const active = try hhub.scanAllPorts(&hstack);
    try std.testing.expectEqual(@as(usize, 2), active);
    try std.testing.expectEqual(@as(usize, 3), hstack.activeDeviceCount());

    const msc_addr = hhub.port_children[0];
    const hid_addr = hhub.port_children[1];
    try std.testing.expect(msc_addr != 0 and hid_addr != 0 and msc_addr != hid_addr);

    // Bind HostMsc & HostHid concurrently to the two downstream devices behind the Hub.
    var hmsc = try host_msc.HostMsc.attach(&hstack, hstack.getDeviceConst(msc_addr).?);
    defer hmsc.detach(&hstack);
    var hhid = try host_hid.HostHid.attach(&hstack, hstack.getDeviceConst(hid_addr).?);

    // Talk to MSC on Port 1: Write10 + Read10.
    var blk_tx: [512]u8 = @splat(0x5A);
    blk_tx[0] = 0xCA;
    blk_tx[511] = 0xFE;
    try hmsc.write10(&hstack, 0, 1, 1, &blk_tx);
    var blk_rx: [512]u8 = @splat(0);
    try hmsc.read10(&hstack, 0, 1, 1, &blk_rx);
    try std.testing.expectEqualSlices(u8, &blk_tx, &blk_rx);

    // Talk to HID Mouse on Port 2 simultaneously.
    try hid_dev.sendInputReport(p2_node.dcd(), &[_]u8{ 0x02, 5, @bitCast(@as(i8, -3)), 0 });
    var m_raw: [8]u8 = undefined;
    const mn = try hhid.pollInputReport(&hstack, &m_raw);
    const mouse = try host_hid.BootMouseReport.decode(m_raw[0..mn]);
    try std.testing.expectEqual(@as(u8, 0x02), mouse.buttons);
    try std.testing.expectEqual(@as(i8, 5), mouse.dx);

    // Hot-unplug Port 2 HID Mouse -> Hub notifies change -> scan detaches addr 3 while Port 1 stays alive!
    hhid.detach(&hstack);
    try hub_dev.unplugPort(root_node.dcd(), 2);
    const ch2 = try hhub.pollStatusChange(&hstack);
    try std.testing.expect((ch2 & (1 << 2)) != 0);
    const active_after = try hhub.scanAllPorts(&hstack);
    try std.testing.expectEqual(@as(usize, 1), active_after);
    try std.testing.expectEqual(@as(u7, 0), hhub.port_children[1]);
    try std.testing.expect(hstack.getDeviceConst(hid_addr) == null);
    try std.testing.expect(try hmsc.testUnitReady(&hstack, 0));
}
