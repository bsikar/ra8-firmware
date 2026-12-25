//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback integration tests for USB Device CDC-ACM & Chapter 9 EP0 control.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const cdc = usb.device.cdc_acm;
const host_stack = usb.host.stack;
const wire = usb.sim.wire_bus;

test "CDC-ACM full enumeration, line coding, DTR/RTS, SERIAL_STATE, and bulk streaming with ZLP" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var cdc_dev = cdc.CdcAcmDevice.init(.{});
    var cfg_buf: [128]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
    try cdc_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    const strings = [_][]const u8{ "RA8 Labs", "RA8 CDC-ACM", "SN-0001" };
    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{
            .device_class = ch9.ClassCode.misc,
            .device_subclass = 0x02,
            .device_protocol = 0x01,
            .vendor_id = 0x045B,
            .product_id = 0x2001,
        },
        .config_desc = w.written(),
        .strings = &strings,
        .remote_wakeup_capable = true,
    });
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();

    const enum_dev = try hstack.enumerateRoot();
    try std.testing.expectEqual(@as(u16, 0x045B), enum_dev.device_desc.vendor_id);
    try std.testing.expectEqual(@as(u16, 0x2001), enum_dev.device_desc.product_id);
    try std.testing.expectEqual(ch9.DeviceState.configured, dstack.state);
    try std.testing.expect(cdc_dev.configured);

    // String descriptor readback.
    var sbuf: [32]u8 = undefined;
    const prod_len = try hstack.getStringAscii(enum_dev.address, 2, &sbuf);
    try std.testing.expectEqualStrings("RA8 CDC-ACM", sbuf[0..prod_len]);

    // Standard GET_STATUS / SET_FEATURE(REMOTE_WAKEUP) / CLEAR_FEATURE.
    var st_buf: [2]u8 = undefined;
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.set_feature),
        .w_value = @backingInt(ch9.FeatureSelector.device_remote_wakeup),
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    const st = try hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_status),
        .w_value = 0,
        .w_index = 0,
        .w_length = 2,
    }, &st_buf);
    try std.testing.expectEqual(@as(u16, 0x0002), std.mem.readInt(u16, st[0..2], .little));

    // CDC GET_LINE_CODING default (115200 8N1) -> SET_LINE_CODING (921600 8N1) -> verify.
    var lc_raw: [7]u8 = undefined;
    const got_lc = try hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = cdc.CdcRequest.get_line_coding,
        .w_value = 0,
        .w_index = 0,
        .w_length = 7,
    }, &lc_raw);
    const lc_def = try cdc.LineCoding.decode(got_lc);
    try std.testing.expectEqual(@as(u32, 115200), lc_def.baud_rate);

    const new_lc = cdc.LineCoding{ .baud_rate = 921600, .stop_bits = 0, .parity = 0, .data_bits = 8 };
    _ = try new_lc.encode(&lc_raw);
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = cdc.CdcRequest.set_line_coding,
        .w_value = 0,
        .w_index = 0,
        .w_length = 7,
    }, &lc_raw);
    try std.testing.expectEqual(@as(u32, 921600), cdc_dev.line_coding.baud_rate);

    // Invalid line coding (data_bits=3) stalls EP0.
    lc_raw[6] = 3;
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = cdc.CdcRequest.set_line_coding,
        .w_value = 0,
        .w_index = 0,
        .w_length = 7,
    }, &lc_raw));

    // SET_CONTROL_LINE_STATE (DTR=1, RTS=1) & SEND_BREAK.
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = cdc.CdcRequest.set_control_line_state,
        .w_value = 0x0003,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expect(cdc_dev.line_state.dtr and cdc_dev.line_state.rts);

    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = cdc.CdcRequest.send_break,
        .w_value = 250,
        .w_index = 0,
        .w_length = 0,
    }, &.{});
    try std.testing.expectEqual(@as(u16, 250), cdc_dev.last_break_ms);

    // Interrupt IN SERIAL_STATE notification.
    const pipe_notif = try hstack.hcd.openPipe(.{
        .dev_addr = enum_dev.address,
        .ep_addr = cdc_dev.cfg.ep_notif,
        .xfer_type = .interrupt,
        .max_packet_size = 16,
    });
    try cdc_dev.sendSerialState(node.dcd(), 0x0003); // DCD | DSR
    var notif_rx: [16]u8 = undefined;
    const nn = try hstack.hcd.interruptIn(pipe_notif, &notif_rx);
    try std.testing.expectEqual(@as(usize, 10), nn);
    try std.testing.expectEqual(@as(u8, 0x20), notif_rx[1]);
    try std.testing.expectEqual(@as(u16, 0x0003), std.mem.readInt(u16, notif_rx[8..10], .little));

    // Bulk OUT (host -> device) and Bulk IN (device -> host, exact 64B MPS + ZLP).
    const pipe_out = try hstack.hcd.openPipe(.{
        .dev_addr = enum_dev.address,
        .ep_addr = cdc_dev.cfg.ep_out,
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });
    const pipe_in = try hstack.hcd.openPipe(.{
        .dev_addr = enum_dev.address,
        .ep_addr = cdc_dev.cfg.ep_in,
        .xfer_type = .bulk,
        .max_packet_size = 64,
    });

    const msg_out = "hello from usb host over cdc-acm!";
    _ = try hstack.hcd.bulkOut(pipe_out, msg_out);
    var dev_rx: [64]u8 = undefined;
    const rn = cdc_dev.read(node.dcd(), &dev_rx);
    try std.testing.expectEqualStrings(msg_out, dev_rx[0..rn]);

    var exact64: [64]u8 = undefined;
    for (&exact64, 0..) |*b, idx| b.* = @intCast(idx);
    try std.testing.expectEqual(@as(usize, 64), try cdc_dev.write(node.dcd(), &exact64));

    var host_rx: [64]u8 = undefined;
    const got1 = try hstack.hcd.bulkIn(pipe_in, &host_rx);
    try std.testing.expectEqual(@as(usize, 64), got1);
    try std.testing.expectEqualSlices(u8, &exact64, &host_rx);
    // Exact-MPS write must queue a trailing ZLP!
    const got_zlp = try hstack.hcd.bulkIn(pipe_in, &host_rx);
    try std.testing.expectEqual(@as(usize, 0), got_zlp);
}
