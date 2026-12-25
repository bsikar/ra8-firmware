//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback tests for USB Audio Class 2.0 (UAC2) (RA8FW-1739):
//! - IAD, AudioControl (bcdADC 2.00), Clock Source entity, Async Iso + Feedback descriptors
//! - Clock Source `CS_SAM_FREQ_CONTROL` (RANGE/CUR) & `CS_CLOCK_VALID_CONTROL`
//! - Feature Unit Mute & Volume RANGE/CUR controls
//! - FS 10.14 & HS 16.16 asynchronous explicit feedback tracking & Iso PCM streaming

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const uac2 = usb.device.uac2_audio;
const host_stack = usb.host.stack;
const wire = usb.sim.wire_bus;

test "UAC2 descriptors parse cleanly with Clock Source entity and Explicit Feedback EP" {
    var audio = uac2.Uac2AudioDevice.init(.{ .high_speed = true });
    var cfg_buf: [512]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = audio.interfaceCount(), .configuration_value = 1 });
    try audio.writeDescriptors(&w);
    _ = try w.endConfig();

    var iter = desc.DescIter.init(w.written());
    var found_iad = false;
    var found_clock_src = false;
    var found_async_out = false;
    var found_feedback_in = false;
    var found_mic_in = false;

    while (try iter.next()) |raw| {
        switch (raw.desc_type) {
            .interface_association => {
                const iad = try desc.IadDesc.decode(raw.bytes);
                try std.testing.expectEqual(ch9.ClassCode.audio, iad.function_class);
                try std.testing.expectEqual(uac2.uac2_protocol_version, iad.function_protocol);
                try std.testing.expectEqual(@as(u8, 3), iad.interface_count);
                found_iad = true;
            },
            .cs_interface => {
                if (raw.bytes.len >= 3 and raw.bytes[2] == uac2.AcSubtype.clock_source) {
                    const cs = try uac2.ClockSourceDesc.decode(raw.bytes);
                    try std.testing.expectEqual(audio.cfg.clock_source_id, cs.clock_id);
                    try std.testing.expectEqual(@as(u8, 0x07), cs.controls);
                    found_clock_src = true;
                }
            },
            .endpoint => {
                const ep = try desc.EndpointDesc.decode(raw.bytes);
                if (ep.address.raw == audio.cfg.ep_iso_out.raw) {
                    try std.testing.expectEqual(
                        @as(u8, @backingInt(ch9.TransferType.isochronous)) | uac2.IsoSync.asynchronous | uac2.IsoUsage.data,
                        ep.attributes,
                    );
                    found_async_out = true;
                } else if (ep.address.raw == audio.cfg.ep_fb_in.?.raw) {
                    try std.testing.expectEqual(
                        @as(u8, @backingInt(ch9.TransferType.isochronous)) | uac2.IsoSync.none | uac2.IsoUsage.feedback,
                        ep.attributes,
                    );
                    try std.testing.expectEqual(@as(u16, 4), ep.max_packet_size); // HS 16.16
                    found_feedback_in = true;
                } else if (ep.address.raw == audio.cfg.ep_iso_in.raw) {
                    found_mic_in = true;
                }
            },
            else => {},
        }
    }

    try std.testing.expect(found_iad);
    try std.testing.expect(found_clock_src);
    try std.testing.expect(found_async_out);
    try std.testing.expect(found_feedback_in);
    try std.testing.expect(found_mic_in);
}

test "UAC2 feedback fixed-point codec (FS 10.14 and HS 16.16)" {
    const fs48 = uac2.nominalFeedbackFs10_14(48000);
    try std.testing.expectEqual(@as(u32, 48 << 14), fs48);
    var fs_wire: [3]u8 = undefined;
    uac2.encodeFeedbackFs10_14(fs48, &fs_wire);
    try std.testing.expectEqual(fs48, try uac2.decodeFeedbackFs10_14(&fs_wire));

    const hs48 = uac2.nominalFeedbackHs16_16(48000);
    try std.testing.expectEqual(@as(u32, 6 << 16), hs48);
    var hs_wire: [4]u8 = undefined;
    uac2.encodeFeedbackHs16_16(hs48, &hs_wire);
    try std.testing.expectEqual(hs48, try uac2.decodeFeedbackHs16_16(&hs_wire));

    const hs44 = uac2.nominalFeedbackHs16_16(44100);
    // 44100 / 8000 = 5.5125 -> 5.5125 * 65536 = 361267
    try std.testing.expectEqual(@as(u32, 361267), hs44);
}

test "UAC2 full wire-loopback: Clock Source RANGE/CUR, Feature Unit, Async Feedback, Iso PCM" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    node.speed = .high;

    var audio = uac2.Uac2AudioDevice.init(.{ .high_speed = true });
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
            .product_id = 0x2020,
        },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(audio.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const dev = try hstack.enumerateRoot();
    try std.testing.expect(audio.configured);

    // 1. Clock Source RANGE GET: 4 discrete rates (44.1, 48, 96, 192 kHz).
    const cs_index: u16 = (@as(u16, audio.cfg.clock_source_id) << 8) | audio.cfg.ac_iface;
    var range_buf: [64]u8 = undefined;
    const range_got = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = uac2.Uac2Request.range,
        .w_value = @as(u16, uac2.ClockSourceControl.sam_freq) << 8,
        .w_index = cs_index,
        .w_length = @intCast(range_buf.len),
    }, &range_buf);
    try std.testing.expectEqual(@as(usize, 2 + 4 * 12), range_got.len);
    try std.testing.expectEqual(@as(u16, 4), std.mem.readInt(u16, range_got[0..2], .little));
    try std.testing.expectEqual(@as(u32, 44100), std.mem.readInt(u32, range_got[2..6], .little));
    try std.testing.expectEqual(@as(u32, 192000), std.mem.readInt(u32, range_got[38..42], .little));

    // 2. Clock Source CUR SET -> 96000 Hz, read back, and verify unsupported rate stalls.
    var rate_raw: [4]u8 = undefined;
    std.mem.writeInt(u32, &rate_raw, 96000, .little);
    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = uac2.Uac2Request.cur,
        .w_value = @as(u16, uac2.ClockSourceControl.sam_freq) << 8,
        .w_index = cs_index,
        .w_length = 4,
    }, &rate_raw);
    var rate_rd: [4]u8 = undefined;
    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = uac2.Uac2Request.cur,
        .w_value = @as(u16, uac2.ClockSourceControl.sam_freq) << 8,
        .w_index = cs_index,
        .w_length = 4,
    }, &rate_rd);
    try std.testing.expectEqual(@as(u32, 96000), std.mem.readInt(u32, &rate_rd, .little));

    std.mem.writeInt(u32, &rate_raw, 32000, .little);
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = uac2.Uac2Request.cur,
        .w_value = @as(u16, uac2.ClockSourceControl.sam_freq) << 8,
        .w_index = cs_index,
        .w_length = 4,
    }, &rate_raw));

    // 3. Clock Source CLOCK_VALID GET -> 1.
    var valid_buf: [1]u8 = .{0};
    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = uac2.Uac2Request.cur,
        .w_value = @as(u16, uac2.ClockSourceControl.clock_valid) << 8,
        .w_index = cs_index,
        .w_length = 1,
    }, &valid_buf);
    try std.testing.expectEqual(@as(u8, 1), valid_buf[0]);

    // 4. Feature Unit Mute CUR + Volume RANGE/CUR.
    const fu_index: u16 = (@as(u16, audio.cfg.feature_unit_id) << 8) | audio.cfg.ac_iface;
    var vol_range: [8]u8 = undefined;
    _ = try hstack.hcd.controlIn(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = uac2.Uac2Request.range,
        .w_value = @as(u16, uac2.FeatureUnitControl.volume) << 8,
        .w_index = fu_index,
        .w_length = 8,
    }, &vol_range);
    try std.testing.expectEqual(@as(u16, 1), std.mem.readInt(u16, vol_range[0..2], .little));
    try std.testing.expectEqual(audio.cfg.volume_min_db256, std.mem.readInt(i16, vol_range[2..4], .little));
    try std.testing.expectEqual(audio.cfg.volume_max_db256, std.mem.readInt(i16, vol_range[4..6], .little));

    var vol_set: [2]u8 = undefined;
    std.mem.writeInt(i16, &vol_set, -768, .little);
    try hstack.hcd.controlOut(dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = uac2.Uac2Request.cur,
        .w_value = @as(u16, uac2.FeatureUnitControl.volume) << 8,
        .w_index = fu_index,
        .w_length = 2,
    }, &vol_set);
    try std.testing.expectEqual(@as(i16, -768), audio.volume_db256);

    // 5. Switch Speaker & Mic interfaces to Alt 1 -> stream PCM + verify Explicit Feedback IN.
    try hstack.setInterface(dev.address, audio.cfg.as_out_iface, 1);
    try hstack.setInterface(dev.address, audio.cfg.as_in_iface, 1);
    try std.testing.expect(audio.speaker_active and audio.mic_active);

    const pipe_spk = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .ep_addr = audio.cfg.ep_iso_out,
        .xfer_type = .isochronous,
        .max_packet_size = audio.cfg.iso_mps,
    });
    const pipe_fb = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .ep_addr = audio.cfg.ep_fb_in.?,
        .xfer_type = .isochronous,
        .max_packet_size = 4,
    });
    const pipe_mic = try hstack.hcd.openPipe(.{
        .dev_addr = dev.address,
        .ep_addr = audio.cfg.ep_iso_in,
        .xfer_type = .isochronous,
        .max_packet_size = audio.cfg.iso_mps,
    });

    // Empty ring -> feedback requests slightly ABOVE nominal (96 kHz HS = 12 << 16).
    try audio.queueFeedback(node.dcd());
    var fb_raw: [4]u8 = undefined;
    const fb_n = try hstack.hcd.isoIn(pipe_fb, &fb_raw);
    try std.testing.expectEqual(@as(usize, 4), fb_n);
    const fb_low_fill = try uac2.decodeFeedbackHs16_16(fb_raw[0..fb_n]);
    const nom96 = uac2.nominalFeedbackHs16_16(96000);
    try std.testing.expect(fb_low_fill > nom96);

    // Push 3072 bytes (above 50% of 4096 ring) -> feedback requests slightly BELOW nominal.
    var pcm_blk: [384]u8 = undefined;
    for (&pcm_blk, 0..) |*b, i| b.* = @truncate(i ^ 0xA5);
    for (0..8) |_| {
        const sent = try hstack.hcd.isoOut(pipe_spk, &pcm_blk);
        try std.testing.expectEqual(@as(usize, 384), sent);
    }
    try audio.queueFeedback(node.dcd());
    const fb_n2 = try hstack.hcd.isoIn(pipe_fb, &fb_raw);
    const fb_high_fill = try uac2.decodeFeedbackHs16_16(fb_raw[0..fb_n2]);
    try std.testing.expect(fb_high_fill < nom96);
    try std.testing.expectEqual(@as(u64, 2), audio.fb_sent_count);

    // Verify Speaker PCM integrity & Mic Iso IN capture.
    var spk_rd: [384]u8 = undefined;
    try std.testing.expectEqual(@as(usize, 384), audio.readSpeakerPcm(node.dcd(), &spk_rd));
    try std.testing.expectEqualSlices(u8, &pcm_blk, &spk_rd);

    const mic_tx = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    _ = try audio.writeMicPcm(node.dcd(), &mic_tx);
    var mic_rx: [16]u8 = undefined;
    const mic_n = try hstack.hcd.isoIn(pipe_mic, &mic_rx);
    try std.testing.expectEqualSlices(u8, &mic_tx, mic_rx[0..mic_n]);

    // Switching Speaker back to Alt 0 unconfigures ISO endpoints cleanly.
    try hstack.setInterface(dev.address, audio.cfg.as_out_iface, 0);
    try std.testing.expect(!audio.speaker_active);
    try std.testing.expect(!dstack.isEndpointConfigured(audio.cfg.ep_iso_out));
    try std.testing.expect(!dstack.isEndpointConfigured(audio.cfg.ep_fb_in.?));
}

test "UAC2 hardening: feedback clamp, >61-ch descriptor guard, inverted volume clamp, and DCD error unwedge" {
    // 1. Extreme sample rates saturate u32 cleanly instead of panicking in @intCast.
    try std.testing.expectEqual(std.math.maxInt(u32), uac2.nominalFeedbackFs10_14(std.math.maxInt(u32)));
    try std.testing.expectEqual(std.math.maxInt(u32), uac2.nominalFeedbackHs16_16(std.math.maxInt(u32)));

    // 2. Feature unit with >61 channels (>255 byte descriptor) fails cleanly with InvalidDescriptor.
    const bad_ch = uac2.Uac2AudioDevice.init(.{ .channels = 64, .enable_speaker = true });
    var raw_desc: [512]u8 = undefined;
    var dw = usb.descriptor.DescWriter.init(&raw_desc);
    try std.testing.expectError(error.InvalidDescriptor, bad_ch.writeDescriptors(&dw));

    // 3. Inverted volume bounds never panic in clamp, and speaker-disabled device stalls FU OUT data.
    const FailingDcd = struct {
        fn init(_: *anyopaque) ch9.UsbError!void {}
        fn deinit(_: *anyopaque) void {}
        fn attach(_: *anyopaque, _: bool) ch9.UsbError!void {}
        fn getSpeed(_: *anyopaque) ch9.Speed {
            return .full;
        }
        fn setAddress(_: *anyopaque, _: u7) ch9.UsbError!void {}
        fn configureEndpoint(_: *anyopaque, _: ch9.EndpointConfig) ch9.UsbError!void {}
        fn unconfigureEndpoint(_: *anyopaque, _: ch9.EndpointAddr) ch9.UsbError!void {}
        fn stallEndpoint(_: *anyopaque, _: ch9.EndpointAddr) ch9.UsbError!void {}
        fn clearStall(_: *anyopaque, _: ch9.EndpointAddr) ch9.UsbError!void {}
        fn isStalled(_: *anyopaque, _: ch9.EndpointAddr) bool {
            return false;
        }
        fn queueIn(_: *anyopaque, _: ch9.EndpointAddr, _: []const u8) ch9.UsbError!void {
            return error.Busy;
        }
        fn queueOut(_: *anyopaque, _: ch9.EndpointAddr, _: []u8) ch9.UsbError!void {
            return error.Busy;
        }
        fn ep0Send(_: *anyopaque, _: []const u8) ch9.UsbError!void {}
        fn ep0Receive(_: *anyopaque, _: []u8) ch9.UsbError!void {}
        fn ep0StatusAck(_: *anyopaque) ch9.UsbError!void {}
        fn ep0Stall(_: *anyopaque) ch9.UsbError!void {}
        fn remoteWakeup(_: *anyopaque) ch9.UsbError!void {}
        fn pollEvent(_: *anyopaque) ?usb.dcd.DcdEvent {
            return null;
        }
        fn dcd(self: *@This()) usb.dcd.Dcd {
            return .{
                .ptr = self,
                .vtable = &.{
                    .init = init,
                    .deinit = deinit,
                    .attach = attach,
                    .getSpeed = getSpeed,
                    .setAddress = setAddress,
                    .configureEndpoint = configureEndpoint,
                    .unconfigureEndpoint = unconfigureEndpoint,
                    .stallEndpoint = stallEndpoint,
                    .clearStall = clearStall,
                    .isStalled = isStalled,
                    .queueIn = queueIn,
                    .queueOut = queueOut,
                    .ep0Send = ep0Send,
                    .ep0Receive = ep0Receive,
                    .ep0StatusAck = ep0StatusAck,
                    .ep0Stall = ep0Stall,
                    .remoteWakeup = remoteWakeup,
                    .pollEvent = pollEvent,
                },
            };
        }
    };
    var fail_dcd = FailingDcd{};

    // queueFeedback / writeMicPcm DCD error must NOT leave fb_busy / tx_busy wedged true.
    var dev = uac2.Uac2AudioDevice.init(.{
        .volume_min_db256 = 0,
        .volume_max_db256 = -6400, // intentionally inverted
    });
    dev.speaker_active = true;
    dev.mic_active = true;
    try std.testing.expectError(error.Busy, dev.queueFeedback(fail_dcd.dcd()));
    try std.testing.expect(!dev.fb_busy);
    try std.testing.expectError(error.Busy, dev.writeMicPcm(fail_dcd.dcd(), "ABCD"));
    try std.testing.expect(!dev.tx_busy);

    // Control OUT volume with inverted min/max clamps safely without panic.
    const drv = dev.classDriver();
    const vol_setup = ch9.SetupPacket{
        .bm_request_type = 0x21,
        .b_request = uac2.Uac2Request.cur,
        .w_value = @as(u16, uac2.FeatureUnitControl.volume) << 8,
        .w_index = (@as(u16, dev.cfg.feature_unit_id) << 8) | dev.cfg.ac_iface,
        .w_length = 2,
    };
    var vol_bytes: [2]u8 = undefined;
    std.mem.writeInt(i16, &vol_bytes, 1000, .little);
    try std.testing.expectEqual(usb.device.stack.ControlOutResult.ack, drv.vtable.onControlOutData(drv.ptr, fail_dcd.dcd(), vol_setup, &vol_bytes));
    try std.testing.expectEqual(@as(i16, 0), dev.volume_db256);

    // Wrong interface or speaker disabled stalls FU OUT data cleanly.
    var mic_only = uac2.Uac2AudioDevice.init(.{ .enable_speaker = false, .enable_mic = true, .iso_mps = 0 });
    const mic_drv = mic_only.classDriver();
    try std.testing.expectEqual(usb.device.stack.ControlOutResult.stall, mic_drv.vtable.onControlOutData(mic_drv.ptr, fail_dcd.dcd(), vol_setup, &vol_bytes));
    mic_only.speaker_active = true;
    var pcm_out: [8]u8 = @splat(0);
    try std.testing.expectEqual(@as(usize, 0), mic_only.readSpeakerPcm(fail_dcd.dcd(), &pcm_out));
    try std.testing.expect(!mic_only.rx_armed);
}
