//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for USB 2.0 Chapter 9 wire types and descriptor builders/parsers.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;

test "SetupPacket encode/decode roundtrip and field helpers" {
    const setup = ch9.SetupPacket{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
        .w_value = (@as(u16, @backingInt(ch9.DescriptorType.configuration)) << 8) | 0x02,
        .w_index = 0x0409,
        .w_length = 255,
    };
    const raw = setup.encode();
    const decoded = ch9.SetupPacket.decode(&raw);
    try std.testing.expectEqual(setup, decoded);
    try std.testing.expectEqual(ch9.Direction.in, decoded.direction());
    try std.testing.expectEqual(ch9.RequestType.standard, decoded.requestType());
    try std.testing.expectEqual(ch9.Recipient.device, decoded.recipient());
    try std.testing.expectEqual(ch9.DescriptorType.configuration, decoded.descType());
    try std.testing.expectEqual(@as(u8, 2), decoded.descIndex());
}

test "EndpointAddr helpers" {
    const ep_in = ch9.EndpointAddr.init(3, .in);
    try std.testing.expectEqual(@as(u8, 0x83), ep_in.raw);
    try std.testing.expectEqual(@as(u4, 3), ep_in.num());
    try std.testing.expect(ep_in.isIn());
    try std.testing.expect(!ep_in.isOut());

    const ep_out = ch9.EndpointAddr.init(5, .out);
    try std.testing.expectEqual(@as(u8, 0x05), ep_out.raw);
    try std.testing.expectEqual(@as(u4, 5), ep_out.num());
    try std.testing.expect(ep_out.isOut());
}

test "DeviceDesc and HubDesc encode/decode roundtrip" {
    var buf: [32]u8 = undefined;
    const dd = desc.DeviceDesc{
        .vendor_id = 0x045B,
        .product_id = 0x1234,
        .device_class = ch9.ClassCode.misc,
        .device_subclass = 0x02,
        .device_protocol = 0x01,
    };
    const n = try dd.encode(&buf);
    try std.testing.expectEqual(@as(usize, 18), n);
    const parsed = try desc.DeviceDesc.decode(buf[0..n]);
    try std.testing.expectEqual(dd, parsed);

    const hd = desc.HubDesc{ .num_ports = 4, .device_removable = 0x0002 };
    const hn = try hd.encode(&buf);
    try std.testing.expectEqual(@as(usize, 9), hn);
    const parsed_hub = try desc.HubDesc.decode(buf[0..hn]);
    try std.testing.expectEqual(@as(u8, 4), parsed_hub.num_ports);
    try std.testing.expectEqual(@as(u16, 0x0002), parsed_hub.device_removable);
}

test "DescWriter beginConfig/endConfig patches wTotalLength and DescIter walks cleanly" {
    var buf: [128]u8 = undefined;
    var w = desc.DescWriter.init(&buf);
    try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
    try w.writeInterface(.{
        .interface_number = 0,
        .num_endpoints = 1,
        .interface_class = ch9.ClassCode.hid,
        .interface_subclass = 1,
        .interface_protocol = 1,
    });
    try w.writeHid(.{ .report_desc_length = 63 });
    try w.writeEndpoint(.{
        .address = ch9.EndpointAddr.init(1, .in),
        .attributes = @backingInt(ch9.TransferType.interrupt),
        .max_packet_size = 8,
        .interval = 10,
    });
    const total = try w.endConfig();
    try std.testing.expectEqual(@as(usize, 9 + 9 + 9 + 7), total);

    var iter = desc.DescIter.init(w.written());
    const cfg_raw = (try iter.next()).?;
    const cfg = try desc.ConfigDesc.decode(cfg_raw.bytes);
    try std.testing.expectEqual(@as(u16, 34), cfg.total_length);

    const if_raw = (try iter.next()).?;
    const iface = try desc.InterfaceDesc.decode(if_raw.bytes);
    try std.testing.expectEqual(ch9.ClassCode.hid, iface.interface_class);

    const hid_raw = (try iter.next()).?;
    const hid = try desc.HidDesc.decode(hid_raw.bytes);
    try std.testing.expectEqual(@as(u16, 63), hid.report_desc_length);

    const ep_raw = (try iter.next()).?;
    const ep = try desc.EndpointDesc.decode(ep_raw.bytes);
    try std.testing.expectEqual(@as(u8, 0x81), ep.address.raw);
    try std.testing.expectEqual(ch9.TransferType.interrupt, ep.transferType());

    try std.testing.expect((try iter.next()) == null);
}

test "DescIter rejects truncated and zero-length malformed descriptors" {
    const zero_len = [_]u8{ 0, 0x04, 0, 0 };
    var it1 = desc.DescIter.init(&zero_len);
    try std.testing.expectError(error.InvalidDescriptor, it1.next());

    const truncated = [_]u8{ 9, 0x04, 0, 0 };
    var it2 = desc.DescIter.init(&truncated);
    try std.testing.expectError(error.InvalidDescriptor, it2.next());

    const dangling = [_]u8{5};
    var it3 = desc.DescIter.init(&dangling);
    try std.testing.expectError(error.InvalidDescriptor, it3.next());
}

test "String descriptor UTF-16LE roundtrip and hex MAC parser" {
    var wire: [64]u8 = undefined;
    var ascii: [32]u8 = undefined;

    const lang_n = try desc.encodeLangId(ch9.langid_en_us, &wire);
    try std.testing.expectEqual(@as(usize, 4), lang_n);

    const str_n = try desc.encodeAsciiString("RA8D2-USB", &wire);
    try std.testing.expectEqual(@as(usize, 2 + 9 * 2), str_n);
    const out_n = try desc.decodeAsciiString(wire[0..str_n], &ascii);
    try std.testing.expectEqualStrings("RA8D2-USB", ascii[0..out_n]);

    const mac = try desc.parseHexMac("02112233aAbB");
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x02, 0x11, 0x22, 0x33, 0xAA, 0xBB }, &mac);
    try std.testing.expectError(error.InvalidDescriptor, desc.parseHexMac("02112233ZZBB"));
    try std.testing.expectError(error.InvalidDescriptor, desc.parseHexMac("0211"));
}
