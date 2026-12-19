//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Virtual-bus bulk/isochronous throughput, enumeration EIL harness, and
//! USB/IP v1.1.1 virtual-bus attach verification (RA8FW-1742).
//!
//! Note: Live external USB/IP TCP attach against a running `ra8-emulator`
//! process and Linux `vhci_hcd` kernel driver is emulator-dependent; this
//! harness validates the exact USB/IP v1.1.1 PDU attach + URB submit path
//! and sustained High-Speed Bulk & Isochronous throughput over `WireBus`.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const dev_cdc = usb.device.cdc_acm;
const dev_msc = usb.device.msc_bot;
const dev_uac2 = usb.device.uac2_audio;
const host_stack = usb.host.stack;
const host_msc = usb.host.msc;
const wire = usb.sim.wire_bus;
const usbip = usb.sim.usbip;

test "EIL Bulk Throughput: High-Speed 128 KiB MSC-BOT (512B MPS) & 64 KiB CDC-ACM with ZLP" {
    // 1. High-Speed MSC-BOT: 256 sectors * 512 bytes = 128 KiB write + readback integrity.
    {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        node.speed = .high;

        var disk = dev_msc.RamDisk(64, 512){};
        var msc_dev = dev_msc.MscBotDevice.init(.{ .bulk_mps = 512 }, disk.blockDevice());
        var cfg_buf: [64]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 1, .configuration_value = 1 });
        try msc_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{ .vendor_id = 0x045B, .product_id = 0xE101 },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(msc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();
        try std.testing.expectEqual(ch9.Speed.high, dev.speed);

        var hmsc = try host_msc.HostMsc.attach(&hstack, dev);
        defer hmsc.detach(&hstack);
        bus.resetStats();

        var tx_sector: [512]u8 = undefined;
        var rx_sector: [512]u8 = undefined;
        const total_sectors: usize = 256; // 128 KiB written + 128 KiB read = 256 KiB payload!
        for (0..total_sectors) |iter| {
            const lba: u32 = @intCast(iter % 64);
            for (&tx_sector, 0..) |*b, idx| {
                b.* = @truncate((iter * 31) +% (idx * 7) +% 0x5A);
            }
            try hmsc.write10(&hstack, 0, lba, 1, &tx_sector);
            try hmsc.read10(&hstack, 0, lba, 1, &rx_sector);
            try std.testing.expectEqualSlices(u8, &tx_sector, &rx_sector);
        }

        // Verify BusStats captured all 256 KiB payload + CBW/CSW wrappers with zero stalls.
        try std.testing.expect(bus.stats.bulk_out_bytes >= total_sectors * 512);
        try std.testing.expect(bus.stats.bulk_in_bytes >= total_sectors * 512);
        try std.testing.expectEqual(@as(u64, 0), bus.stats.stalls);
    }

    // 2. High-Speed CDC-ACM: 64 KiB bidirectional streaming including exact-MPS ZLP boundaries.
    {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();
        node.speed = .high;

        var cdc_dev = dev_cdc.CdcAcmDevice.init(.{ .bulk_mps = 512 });
        var cfg_buf: [128]u8 = undefined;
        var w = desc.DescWriter.init(&cfg_buf);
        try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
        try cdc_dev.writeDescriptors(&w);
        _ = try w.endConfig();

        var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
            .device_desc = .{
                .device_class = ch9.ClassCode.misc,
                .device_subclass = 0x02,
                .device_protocol = 0x01,
                .vendor_id = 0x045B,
                .product_id = 0xE102,
            },
            .config_desc = w.written(),
        });
        node.bindStack(&dstack);
        try dstack.registerClass(cdc_dev.classDriver());
        try dstack.start();

        var hstack = host_stack.HostStack.init(bus.hcd());
        try hstack.start();
        const dev = try hstack.enumerateRoot();
        const pipe_out = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .speed = .high,
            .ep_addr = cdc_dev.cfg.ep_out,
            .xfer_type = .bulk,
            .max_packet_size = 512,
        });
        const pipe_in = try hstack.hcd.openPipe(.{
            .dev_addr = dev.address,
            .speed = .high,
            .ep_addr = cdc_dev.cfg.ep_in,
            .xfer_type = .bulk,
            .max_packet_size = 512,
        });
        bus.resetStats();

        var pkt: [512]u8 = undefined;
        var dev_rx: [512]u8 = undefined;
        var host_rx: [512]u8 = undefined;
        const frames: usize = 128; // 128 * 512 B = 64 KiB each direction!
        for (0..frames) |f| {
            for (&pkt, 0..) |*b, idx| b.* = @truncate(f ^ idx);
            try std.testing.expectEqual(@as(usize, 512), try hstack.hcd.bulkOut(pipe_out, &pkt));
            const rn = cdc_dev.read(node.dcd(), &dev_rx);
            try std.testing.expectEqual(@as(usize, 512), rn);
            try std.testing.expectEqualSlices(u8, &pkt, &dev_rx);

            try std.testing.expectEqual(@as(usize, 512), try cdc_dev.write(node.dcd(), &dev_rx));
            try std.testing.expectEqual(@as(usize, 512), try hstack.hcd.bulkIn(pipe_in, &host_rx));
            try std.testing.expectEqualSlices(u8, &pkt, &host_rx);
            // Exact 512-byte MPS triggers terminating ZLP on IN!
            try std.testing.expectEqual(@as(usize, 0), try hstack.hcd.bulkIn(pipe_in, &host_rx));
        }

        try std.testing.expectEqual(@as(u64, frames * 512), bus.stats.bulk_out_bytes);
        try std.testing.expectEqual(@as(u64, frames * 512), bus.stats.bulk_in_bytes);
        try std.testing.expectEqual(@as(u64, frames * 2), bus.stats.bulk_in_xfers); // data + ZLP per frame
    }
}

test "EIL Isochronous Throughput: UAC2 96 kHz stereo 512-frame continuous speaker/mic + feedback" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    node.speed = .high;

    var audio = dev_uac2.Uac2AudioDevice.init(.{
        .high_speed = true,
        .default_sample_rate = 96000,
        .iso_mps = 384,
    });
    var cfg_buf: [512]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = audio.interfaceCount(), .configuration_value = 1 });
    try audio.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{
            .device_class = ch9.ClassCode.misc,
            .device_subclass = 0x02,
            .device_protocol = 0x01,
            .vendor_id = 0x045B,
            .product_id = 0xE103,
        },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(audio.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();
    try hstack.setInterface(dev.address, audio.cfg.as_out_iface, 1);
    try hstack.setInterface(dev.address, audio.cfg.as_in_iface, 1);

    const pipe_spk = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .speed = .high,
        .ep_addr = audio.cfg.ep_iso_out,
        .xfer_type = .isochronous,
        .max_packet_size = 384,
    });
    const pipe_mic = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .speed = .high,
        .ep_addr = audio.cfg.ep_iso_in,
        .xfer_type = .isochronous,
        .max_packet_size = 384,
    });
    const pipe_fb = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .speed = .high,
        .ep_addr = audio.cfg.ep_fb_in.?,
        .xfer_type = .isochronous,
        .max_packet_size = 4,
    });
    bus.resetStats();

    var spk_tx: [384]u8 = undefined;
    var spk_rx: [384]u8 = undefined;
    var mic_rx: [384]u8 = undefined;
    var fb_raw: [4]u8 = undefined;
    const num_frames: usize = 512; // 512 * 384 B = 192 KiB each way!

    for (0..num_frames) |frame| {
        for (&spk_tx, 0..) |*b, idx| b.* = @truncate((frame * 17) +% idx);
        try std.testing.expectEqual(@as(usize, 384), try hstack.hcd.isoOut(pipe_spk, &spk_tx));
        try std.testing.expectEqual(@as(usize, 384), audio.readSpeakerPcm(node.dcd(), &spk_rx));
        try std.testing.expectEqualSlices(u8, &spk_tx, &spk_rx);

        // Echo PCM back over Microphone Iso IN.
        try std.testing.expectEqual(@as(usize, 384), try audio.writeMicPcm(node.dcd(), &spk_rx));
        try std.testing.expectEqual(@as(usize, 384), try hstack.hcd.isoIn(pipe_mic, &mic_rx));
        try std.testing.expectEqualSlices(u8, &spk_tx, &mic_rx);

        // Sample explicit feedback every 8 frames.
        if (frame % 8 == 0) {
            try audio.queueFeedback(node.dcd());
            try std.testing.expectEqual(@as(usize, 4), try hstack.hcd.isoIn(pipe_fb, &fb_raw));
            const q16 = try dev_uac2.decodeFeedbackHs16_16(&fb_raw);
            try std.testing.expect(q16 > 0);
        }
    }

    try std.testing.expectEqual(@as(u64, 0), audio.rx_overruns);
    try std.testing.expectEqual(@as(u64, num_frames), audio.rx_packets);
    try std.testing.expectEqual(@as(u64, num_frames), audio.tx_packets);
    try std.testing.expectEqual(@as(u64, num_frames / 8), audio.fb_sent_count);
    try std.testing.expectEqual(@as(u64, num_frames * 384), bus.stats.iso_out_bytes);
    try std.testing.expectEqual(@as(u64, num_frames * 384 + (num_frames / 8) * 4), bus.stats.iso_in_bytes);
}

test "EIL USB/IP v1.1.1 virtual-bus attach, DEVLIST, IMPORT, and Control/Bulk URB submit" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var cdc_dev = dev_cdc.CdcAcmDevice.init(.{});
    var cfg_buf: [128]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 2, .configuration_value = 1 });
    try cdc_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{
            .device_class = ch9.ClassCode.misc,
            .device_subclass = 0x02,
            .device_protocol = 0x01,
            .vendor_id = 0x045B,
            .product_id = 0xE142,
        },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(cdc_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();

    var srv = usbip.VirtualUsbipServer.init(&hstack, dev.address, "1-1");
    var req_buf: [256]u8 = @splat(0);
    var rep_buf: [512]u8 = @splat(0);

    // 1. OP_REQ_DEVLIST -> OP_REP_DEVLIST with VID/PID/num_interfaces.
    _ = try (usbip.OpHeader{ .code = usbip.OpCode.req_devlist }).encode(req_buf[0..8]);
    const dl_n = try srv.handleOpDevlist(req_buf[0..8], &rep_buf);
    try std.testing.expectEqual(@as(usize, 8 + 4 + usbip.UsbIpDeviceInfo.wire_len), dl_n);
    const dl_hdr = try usbip.OpHeader.decode(rep_buf[0..8]);
    try std.testing.expectEqual(usbip.OpCode.rep_devlist, dl_hdr.code);
    try std.testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, rep_buf[8..12], .big));
    const info = try usbip.UsbIpDeviceInfo.decode(rep_buf[12 .. 12 + usbip.UsbIpDeviceInfo.wire_len]);
    try std.testing.expectEqual(@as(u16, 0x045B), info.id_vendor);
    try std.testing.expectEqual(@as(u16, 0xE142), info.id_product);
    try std.testing.expectEqual(@as(u8, 2), info.num_interfaces);

    // 2. OP_REQ_IMPORT("1-1") -> OP_REP_IMPORT succeeds (unknown busid returns status=1).
    _ = try (usbip.OpHeader{ .code = usbip.OpCode.req_import }).encode(req_buf[0..8]);
    @memset(req_buf[8..40], 0);
    @memcpy(req_buf[8..11], "9-9");
    const bad_imp = try srv.handleOpImport(req_buf[0..40], &rep_buf);
    try std.testing.expectEqual(@as(usize, 8), bad_imp);
    try std.testing.expectEqual(@as(u32, 1), (try usbip.OpHeader.decode(rep_buf[0..8])).status);

    @memset(req_buf[8..40], 0);
    @memcpy(req_buf[8..11], "1-1");
    const ok_imp = try srv.handleOpImport(req_buf[0..40], &rep_buf);
    try std.testing.expectEqual(@as(usize, 8 + usbip.UsbIpDeviceInfo.wire_len), ok_imp);
    try std.testing.expect(srv.imported);

    // 3. USBIP_CMD_SUBMIT: Control IN GET_DESCRIPTOR(Device) -> 18-byte descriptor.
    const get_dev = ch9.SetupPacket{
        .bm_request_type = ch9.makeRequestType(.in, .standard, .device),
        .b_request = @backingInt(ch9.StandardRequest.get_descriptor),
        .w_value = @as(u16, @backingInt(ch9.DescriptorType.device)) << 8,
        .w_index = 0,
        .w_length = 18,
    };
    _ = try (usbip.CmdSubmit{
        .seqnum = 1,
        .direction = 1,
        .ep = 0,
        .transfer_buffer_length = 18,
        .setup = get_dev.encode(),
    }).encode(req_buf[0..48]);
    const ctrl_n = try srv.handleCmdSubmit(req_buf[0..48], .control, &rep_buf);
    try std.testing.expectEqual(@as(usize, 48 + 18), ctrl_n);
    const ctrl_ret = try usbip.RetSubmit.decode(rep_buf[0..48]);
    try std.testing.expectEqual(@as(i32, 0), ctrl_ret.status);
    try std.testing.expectEqual(@as(u32, 18), ctrl_ret.actual_length);
    const parsed_dd = try desc.DeviceDesc.decode(rep_buf[48 .. 48 + 18]);
    try std.testing.expectEqual(@as(u16, 0xE142), parsed_dd.product_id);

    // 4. USBIP_CMD_SUBMIT: Bulk OUT -> CDC RX, then CDC TX -> Bulk IN over USB/IP PDUs!
    const msg = "usbip-virtual-bus-ok";
    _ = try (usbip.CmdSubmit{
        .seqnum = 2,
        .direction = 0,
        .ep = cdc_dev.cfg.ep_out.num(),
        .transfer_buffer_length = msg.len,
    }).encode(req_buf[0..48]);
    @memcpy(req_buf[48 .. 48 + msg.len], msg);
    const out_n = try srv.handleCmdSubmit(req_buf[0 .. 48 + msg.len], .bulk, &rep_buf);
    try std.testing.expectEqual(@as(usize, 48), out_n);
    try std.testing.expectEqual(@as(u32, msg.len), (try usbip.RetSubmit.decode(rep_buf[0..48])).actual_length);

    var cdc_rx: [32]u8 = undefined;
    try std.testing.expectEqualStrings(msg, cdc_rx[0..cdc_dev.read(node.dcd(), &cdc_rx)]);

    _ = try cdc_dev.write(node.dcd(), "usbip-reply");
    _ = try (usbip.CmdSubmit{
        .seqnum = 3,
        .direction = 1,
        .ep = cdc_dev.cfg.ep_in.num(),
        .transfer_buffer_length = 32,
    }).encode(req_buf[0..48]);
    const in_n = try srv.handleCmdSubmit(req_buf[0..48], .bulk, &rep_buf);
    const in_ret = try usbip.RetSubmit.decode(rep_buf[0..48]);
    try std.testing.expectEqual(@as(i32, 0), in_ret.status);
    try std.testing.expectEqual(@as(usize, 48 + 11), in_n);
    try std.testing.expectEqualStrings("usbip-reply", rep_buf[48 .. 48 + in_ret.actual_length]);
    try std.testing.expectEqual(@as(u64, 3), srv.submitted_urbs);
}
