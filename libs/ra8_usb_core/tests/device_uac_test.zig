//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-loopback integration tests for USB Device UAC 1.0 Audio:
//! alt-setting switching, Mute/Volume Feature Unit, Sampling Frequency control,
//! and Speaker (Iso OUT) / Microphone (Iso IN) PCM streaming.

const std = @import("std");
const usb = @import("ra8_usb_core");
const ch9 = usb.ch9;
const desc = usb.descriptor;
const dev_stack = usb.device.stack;
const uac = usb.device.uac_audio;
const host_stack = usb.host.stack;
const wire = usb.sim.wire_bus;

test "UAC 1.0 Audio: Feature Unit Mute/Volume, Sample Rate, Alt-Setting, and Iso PCM Streaming" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();

    var audio_dev = uac.UacAudioDevice.init(.{});
    var cfg_buf: [256]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 3, .configuration_value = 1 });
    try audio_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x045B, .product_id = 0x2006 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(audio_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();
    try std.testing.expect(audio_dev.configured);
    try std.testing.expect(!audio_dev.speaker_active);
    try std.testing.expect(!audio_dev.mic_active);

    // Feature Unit Mute SET_CUR / GET_CUR.
    const fu_index: u16 = (@as(u16, audio_dev.cfg.feature_unit_id) << 8) | audio_dev.cfg.ac_iface;
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = uac.UacRequest.set_cur,
        .w_value = @as(u16, uac.FeatureControl.mute) << 8,
        .w_index = fu_index,
        .w_length = 1,
    }, &[_]u8{1});
    var mute_buf: [1]u8 = .{0};
    _ = try hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = uac.UacRequest.get_cur,
        .w_value = @as(u16, uac.FeatureControl.mute) << 8,
        .w_index = fu_index,
        .w_length = 1,
    }, &mute_buf);
    try std.testing.expectEqual(@as(u8, 1), mute_buf[0]);
    try std.testing.expect(audio_dev.muted);

    // Feature Unit Volume GET_MIN/MAX/RES & SET_CUR.
    var vol_raw: [2]u8 = undefined;
    _ = try hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = uac.UacRequest.get_min,
        .w_value = @as(u16, uac.FeatureControl.volume) << 8,
        .w_index = fu_index,
        .w_length = 2,
    }, &vol_raw);
    try std.testing.expectEqual(audio_dev.cfg.volume_min_db256, std.mem.readInt(i16, &vol_raw, .little));

    std.mem.writeInt(i16, &vol_raw, -512, .little);
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = uac.UacRequest.set_cur,
        .w_value = @as(u16, uac.FeatureControl.volume) << 8,
        .w_index = fu_index,
        .w_length = 2,
    }, &vol_raw);
    try std.testing.expectEqual(@as(i16, -512), audio_dev.volume_db256);

    // Endpoint Sampling Frequency control: valid 44100 Hz succeeds, invalid 12345 Hz stalls.
    const sr_44100 = [_]u8{ 0x44, 0xAC, 0x00 };
    try hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .endpoint),
        .b_request = uac.UacRequest.set_cur,
        .w_value = @as(u16, uac.EpControl.sampling_freq) << 8,
        .w_index = audio_dev.cfg.ep_iso_out.raw,
        .w_length = 3,
    }, &sr_44100);
    try std.testing.expectEqual(@as(u32, 44100), audio_dev.sample_rate_hz);

    const sr_bad = [_]u8{ 0x39, 0x30, 0x00 }; // 12345 Hz
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .endpoint),
        .b_request = uac.UacRequest.set_cur,
        .w_value = @as(u16, uac.EpControl.sampling_freq) << 8,
        .w_index = audio_dev.cfg.ep_iso_out.raw,
        .w_length = 3,
    }, &sr_bad));

    // Switch Speaker (iface 1) and Mic (iface 2) to Alt-Setting 1 -> endpoints active!
    try hstack.setInterface(enum_dev.address, audio_dev.cfg.as_out_iface, 1);
    try hstack.setInterface(enum_dev.address, audio_dev.cfg.as_in_iface, 1);
    try std.testing.expect(audio_dev.speaker_active);
    try std.testing.expect(audio_dev.mic_active);

    const pipe_spk = try hstack.hcd.openPipe(.{
        .dev_addr = enum_dev.address,
        .ep_addr = audio_dev.cfg.ep_iso_out,
        .xfer_type = .isochronous,
        .max_packet_size = audio_dev.cfg.iso_mps,
    });
    const pipe_mic = try hstack.hcd.openPipe(.{
        .dev_addr = enum_dev.address,
        .ep_addr = audio_dev.cfg.ep_iso_in,
        .xfer_type = .isochronous,
        .max_packet_size = audio_dev.cfg.iso_mps,
    });

    // Stream Speaker PCM (Host -> Device) and verify.
    var spk_pcm: [64]u8 = undefined;
    for (&spk_pcm, 0..) |*b, i| b.* = @truncate(i * 3);
    _ = try hstack.hcd.isoOut(pipe_spk, &spk_pcm);
    var dev_spk_rx: [64]u8 = @splat(0);
    const spk_n = audio_dev.readSpeakerPcm(node.dcd(), &dev_spk_rx);
    try std.testing.expectEqual(@as(usize, 64), spk_n);
    try std.testing.expectEqualSlices(u8, &spk_pcm, &dev_spk_rx);

    // Stream Mic PCM (Device -> Host) and verify.
    var mic_pcm: [64]u8 = undefined;
    for (&mic_pcm, 0..) |*b, i| b.* = @truncate(0xF0 -% i);
    _ = try audio_dev.writeMicPcm(node.dcd(), &mic_pcm);
    var host_mic_rx: [64]u8 = @splat(0);
    const mic_n = try hstack.hcd.isoIn(pipe_mic, &host_mic_rx);
    try std.testing.expectEqual(@as(usize, 64), mic_n);
    try std.testing.expectEqualSlices(u8, &mic_pcm, &host_mic_rx);

    // Return to Alt-Setting 0 deactivates streaming.
    try hstack.setInterface(enum_dev.address, audio_dev.cfg.as_out_iface, 0);
    try std.testing.expect(!audio_dev.speaker_active);
}

test "adversarial UAC 1.0: wrong direction and undersized w_length/resp_buf stall cleanly" {
    var bus = wire.WireBus.init();
    const node = bus.rootNode();
    var audio_dev = uac.UacAudioDevice.init(.{});
    var cfg_buf: [256]u8 = undefined;
    var w = desc.DescWriter.init(&cfg_buf);
    try w.beginConfig(.{ .num_interfaces = 3, .configuration_value = 1 });
    try audio_dev.writeDescriptors(&w);
    _ = try w.endConfig();

    var dstack = dev_stack.DeviceStack.init(node.dcd(), .{
        .device_desc = .{ .vendor_id = 0x1209, .product_id = 0x4552 },
        .config_desc = w.written(),
    });
    node.bindStack(&dstack);
    try dstack.registerClass(audio_dev.classDriver());
    try dstack.start();

    var hstack = host_stack.HostStack.init(bus.hcd());
    try hstack.start();
    const enum_dev = try hstack.enumerateRoot();

    // Volume GET_CUR with undersized w_length=1 must STALL.
    var small: [1]u8 = undefined;
    try std.testing.expectError(error.Stalled, hstack.hcd.controlIn(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.in, .class, .interface),
        .b_request = uac.UacRequest.get_cur,
        .w_value = (@as(u16, uac.FeatureControl.volume) << 8),
        .w_index = (@as(u16, audio_dev.cfg.feature_unit_id) << 8) | audio_dev.cfg.ac_iface,
        .w_length = 1,
    }, &small));

    // Mute GET_CUR sent as OUT must STALL.
    try std.testing.expectError(error.Stalled, hstack.hcd.controlOut(enum_dev.address, 64, .{
        .bm_request_type = ch9.makeRequestType(.out, .class, .interface),
        .b_request = uac.UacRequest.get_cur,
        .w_value = (@as(u16, uac.FeatureControl.mute) << 8),
        .w_index = (@as(u16, audio_dev.cfg.feature_unit_id) << 8) | audio_dev.cfg.ac_iface,
        .w_length = 1,
    }, &[_]u8{1}));
}
