//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Device Audio Class 1.0 (UAC 1.0) supporting Speaker (Iso OUT) and
//! Microphone (Iso IN) PCM streaming, alt-setting 0/1 bandwidth switching,
//! Feature Unit Mute/Volume controls, and Endpoint Sampling Frequency control.
//! Zero heap allocation.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");
const dev_stack = @import("stack.zig");

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;

pub const UacRequest = struct {
    pub const set_cur: u8 = 0x01;
    pub const get_cur: u8 = 0x81;
    pub const get_min: u8 = 0x82;
    pub const get_max: u8 = 0x83;
    pub const get_res: u8 = 0x84;
};

pub const FeatureControl = struct {
    pub const mute: u8 = 0x01;
    pub const volume: u8 = 0x02;
};

pub const EpControl = struct {
    pub const sampling_freq: u8 = 0x01;
};

pub const UacConfig = struct {
    ac_iface: u8 = 0,
    as_out_iface: u8 = 1, // Speaker (Iso OUT)
    as_in_iface: u8 = 2, // Microphone (Iso IN)
    feature_unit_id: u8 = 2,
    ep_iso_out: ch9.EndpointAddr = ch9.EndpointAddr.init(2, .out),
    ep_iso_in: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),
    iso_mps: u16 = 192, // 48 kHz * 2 ch * 2 bytes / 1000 ms
    channels: u8 = 2,
    bit_resolution: u8 = 16,
    default_sample_rate: u32 = 48000,
    volume_min_db256: i16 = -12800, // -50.0 dB
    volume_max_db256: i16 = 0, // 0.0 dB
    volume_res_db256: i16 = 256, // 1.0 dB
};

/// Zero-allocation UAC 1.0 Audio Device class driver.
pub const UacAudioDevice = struct {
    pub const pcm_ring_cap: usize = 2048;
    pub const max_iso_pkt: usize = 256;

    cfg: UacConfig,
    configured: bool = false,
    speaker_active: bool = false,
    mic_active: bool = false,

    muted: bool = false,
    volume_db256: i16 = -1536, // -6.0 dB
    sample_rate_hz: u32,

    rx_ring: [pcm_ring_cap]u8 = @splat(0),
    rx_head: usize = 0,
    rx_tail: usize = 0,
    rx_len: usize = 0,
    rx_pkt: [max_iso_pkt]u8 = @splat(0),
    rx_armed: bool = false,

    tx_ring: [pcm_ring_cap]u8 = @splat(0),
    tx_head: usize = 0,
    tx_tail: usize = 0,
    tx_len: usize = 0,
    tx_pkt: [max_iso_pkt]u8 = @splat(0),
    tx_busy: bool = false,

    pub fn init(cfg: UacConfig) UacAudioDevice {
        return .{
            .cfg = cfg,
            .sample_rate_hz = cfg.default_sample_rate,
        };
    }

    /// Initialize in-place without materializing a ~4.6 KiB struct value on stack.
    pub fn initInPlace(self: *UacAudioDevice, cfg: UacConfig) void {
        self.cfg = cfg;
        self.configured = false;
        self.speaker_active = false;
        self.mic_active = false;
        self.muted = false;
        self.volume_db256 = -1536;
        self.sample_rate_hz = cfg.default_sample_rate;
        @memset(&self.rx_ring, 0);
        self.rx_head = 0;
        self.rx_tail = 0;
        self.rx_len = 0;
        @memset(&self.rx_pkt, 0);
        self.rx_armed = false;
        @memset(&self.tx_ring, 0);
        self.tx_head = 0;
        self.tx_tail = 0;
        self.tx_len = 0;
        @memset(&self.tx_pkt, 0);
        self.tx_busy = false;
    }

    pub fn classDriver(self: *UacAudioDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn isSupportedRate(rate: u32) bool {
        return switch (rate) {
            8000, 16000, 44100, 48000, 96000 => true,
            else => false,
        };
    }

    /// Emit full UAC 1.0 Audio Control + Speaker AS + Microphone AS descriptors.
    pub fn writeDescriptors(self: *const UacAudioDevice, w: *desc.DescWriter) UsbError!void {
        // Audio Control Interface (bInterfaceSubClass = 0x01 AUDIOCONTROL)
        try w.writeInterface(.{
            .interface_number = self.cfg.ac_iface,
            .alternate_setting = 0,
            .num_endpoints = 0,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x01,
            .interface_protocol = 0x00,
        });
        const spk_it_id: u8 = 1;
        const fu_id: u8 = if (self.cfg.feature_unit_id == 0 or self.cfg.feature_unit_id == 1 or self.cfg.feature_unit_id == 3 or self.cfg.feature_unit_id == 4 or self.cfg.feature_unit_id == 5) 2 else self.cfg.feature_unit_id;
        const spk_ot_id: u8 = 3;
        const mic_it_id: u8 = 4;
        const mic_ot_id: u8 = 5;
        // CS AC Interface Header (10 bytes, 2 streaming interfaces + speaker IT/FU/OT + mic IT/OT)
        const ac_total: u16 = 10 + 12 + 9 + 9 + 12 + 9;
        const ac_hdr = [_]u8{
            10, 0x24, 0x01, // CS_INTERFACE, HEADER
            0x00,                 0x01, // bcdADC 1.00
            @truncate(ac_total),  @truncate(ac_total >> 8),
            2,                    self.cfg.as_out_iface,
            self.cfg.as_in_iface,
        };
        try w.writeRaw(&ac_hdr);
        // Input Terminal (ID 1: USB Streaming -> Speaker)
        const it_desc = [_]u8{ 12, 0x24, 0x02, spk_it_id, 0x01, 0x01, 0, self.cfg.channels, 0x03, 0x00, 0, 0 };
        try w.writeRaw(&it_desc);
        // Feature Unit (ID 2: Mute + Volume on master channel)
        const fu_desc = [_]u8{ 9, 0x24, 0x06, fu_id, spk_it_id, 1, 0x03, 0x00, 0 };
        try w.writeRaw(&fu_desc);
        // Output Terminal (ID 3: Speaker)
        const ot_desc = [_]u8{ 9, 0x24, 0x03, spk_ot_id, 0x01, 0x03, 0, fu_id, 0 };
        try w.writeRaw(&ot_desc);
        // Input Terminal (ID 4: Microphone 0x0201)
        const mic_it_desc = [_]u8{ 12, 0x24, 0x02, mic_it_id, 0x01, 0x02, 0, self.cfg.channels, 0x03, 0x00, 0, 0 };
        try w.writeRaw(&mic_it_desc);
        // Output Terminal (ID 5: USB Streaming 0x0101 <- Microphone IT)
        const mic_ot_desc = [_]u8{ 9, 0x24, 0x03, mic_ot_id, 0x01, 0x01, 0, mic_it_id, 0 };
        try w.writeRaw(&mic_ot_desc);

        // Speaker Streaming Interface: Alt 0 (zero bandwidth) + Alt 1 (active Iso OUT)
        try self.writeStreamingIface(w, self.cfg.as_out_iface, spk_it_id, self.cfg.ep_iso_out);
        // Microphone Streaming Interface: Alt 0 (zero bandwidth) + Alt 1 (active Iso IN)
        try self.writeStreamingIface(w, self.cfg.as_in_iface, mic_ot_id, self.cfg.ep_iso_in);
    }

    fn writeStreamingIface(
        self: *const UacAudioDevice,
        w: *desc.DescWriter,
        iface_num: u8,
        terminal_link: u8,
        ep_addr: ch9.EndpointAddr,
    ) UsbError!void {
        try w.writeInterface(.{
            .interface_number = iface_num,
            .alternate_setting = 0,
            .num_endpoints = 0,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x02, // AUDIOSTREAMING
            .interface_protocol = 0x00,
        });
        try w.writeInterface(.{
            .interface_number = iface_num,
            .alternate_setting = 1,
            .num_endpoints = 1,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x02,
            .interface_protocol = 0x00,
        });
        // CS AS General (PCM = 0x0001)
        const as_gen = [_]u8{ 7, 0x24, 0x01, terminal_link, 1, 0x01, 0x00 };
        try w.writeRaw(&as_gen);
        // CS AS Format Type I (1 discrete sample rate = default_sample_rate)
        const sr = self.cfg.default_sample_rate;
        const fmt_desc = [_]u8{
            11,                0x24,                        0x02,                    0x01,
            self.cfg.channels, self.cfg.bit_resolution / 8, self.cfg.bit_resolution, 1,
            @truncate(sr),     @truncate(sr >> 8),          @truncate(sr >> 16),
        };
        try w.writeRaw(&fmt_desc);
        try w.writeAudioEndpoint(.{
            .address = ep_addr,
            .attributes = @as(u8, @backingInt(ch9.TransferType.isochronous)) | 0x0C, // Synchronous
            .max_packet_size = self.cfg.iso_mps,
            .interval = 1,
        }, 0, 0);
        // CS AS Audio Data Endpoint Descriptor (sampling frequency control bit 0)
        const cs_ep = [_]u8{ 7, 0x25, 0x01, 0x01, 0x00, 0x00, 0x00 };
        try w.writeRaw(&cs_ep);
    }

    /// Read PCM samples received from the host (speaker playback path).
    pub fn readSpeakerPcm(self: *UacAudioDevice, dcd: Dcd, out: []u8) usize {
        var count: usize = 0;
        while (count < out.len and self.rx_len > 0) : (count += 1) {
            out[count] = self.rx_ring[self.rx_head];
            self.rx_head = (self.rx_head + 1) % pcm_ring_cap;
            self.rx_len -= 1;
        }
        if (self.speaker_active and !self.rx_armed and (pcm_ring_cap - self.rx_len) >= self.cfg.iso_mps) {
            self.armSpeakerRx(dcd);
        }
        return count;
    }

    /// Queue PCM samples for capture to the host (microphone path).
    pub fn writeMicPcm(self: *UacAudioDevice, dcd: Dcd, pcm: []const u8) UsbError!usize {
        if (!self.mic_active) return error.InvalidState;
        var written: usize = 0;
        for (pcm) |b| {
            if (self.tx_len >= pcm_ring_cap) break;
            self.tx_ring[self.tx_tail] = b;
            self.tx_tail = (self.tx_tail + 1) % pcm_ring_cap;
            self.tx_len += 1;
            written += 1;
        }
        try self.pumpMicTx(dcd);
        return written;
    }

    fn armSpeakerRx(self: *UacAudioDevice, dcd: Dcd) void {
        const mps: usize = @min(@as(usize, self.cfg.iso_mps), max_iso_pkt);
        if (dcd.queueOut(self.cfg.ep_iso_out, self.rx_pkt[0..mps])) {
            self.rx_armed = true;
        } else |_| {
            self.rx_armed = false;
        }
    }

    fn pumpMicTx(self: *UacAudioDevice, dcd: Dcd) UsbError!void {
        if (self.tx_busy or !self.mic_active or self.tx_len == 0) return;
        const mps: usize = @min(@as(usize, self.cfg.iso_mps), max_iso_pkt);
        const chunk = @min(self.tx_len, mps);
        for (0..chunk) |i| {
            self.tx_pkt[i] = self.tx_ring[self.tx_head];
            self.tx_head = (self.tx_head + 1) % pcm_ring_cap;
        }
        self.tx_len -= chunk;
        self.tx_busy = true;
        try dcd.queueIn(self.cfg.ep_iso_in, self.tx_pkt[0..chunk]);
    }

    const vtable = dev_stack.ClassDriver.VTable{
        .onConfigure = vtOnConfigure,
        .onDeconfigure = vtOnDeconfigure,
        .onReset = vtOnReset,
        .onSetInterface = vtOnSetInterface,
        .onControlSetup = vtOnControlSetup,
        .onControlOutData = vtOnControlOutData,
        .onXferComplete = vtOnXferComplete,
    };

    fn fromCtx(ctx: *anyopaque) *UacAudioDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(ctx: *anyopaque, _: Dcd, _: u8) UsbError!void {
        const self = fromCtx(ctx);
        self.configured = true;
        self.speaker_active = false;
        self.mic_active = false;
    }

    fn vtOnDeconfigure(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.speaker_active = false;
        self.mic_active = false;
        self.rx_armed = false;
        self.tx_busy = false;
    }

    fn vtOnReset(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.speaker_active = false;
        self.mic_active = false;
        self.rx_armed = false;
        self.tx_busy = false;
        self.rx_head = 0;
        self.rx_tail = 0;
        self.rx_len = 0;
        self.tx_head = 0;
        self.tx_tail = 0;
        self.tx_len = 0;
    }

    fn vtOnSetInterface(ctx: *anyopaque, dcd: Dcd, iface: u8, alt: u8) UsbError!bool {
        const self = fromCtx(ctx);
        if (iface == self.cfg.as_out_iface) {
            self.speaker_active = (alt == 1);
            self.rx_armed = false;
            if (self.speaker_active) self.armSpeakerRx(dcd);
            return true;
        }
        if (iface == self.cfg.as_in_iface) {
            self.mic_active = (alt == 1);
            self.tx_busy = false;
            return true;
        }
        return false;
    }

    fn vtOnControlSetup(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        const self = fromCtx(ctx);
        if (setup.requestType() != .class) return .unhandled;

        // Feature Unit requests target AC interface (low byte of wIndex) + entity ID (high byte).
        if (setup.recipient() == .interface) {
            const iface_id: u8 = @truncate(setup.w_index & 0xFF);
            const entity_id: u8 = @truncate(setup.w_index >> 8);
            if (iface_id != self.cfg.ac_iface or entity_id != self.cfg.feature_unit_id) return .unhandled;

            const ctrl_sel: u8 = @truncate(setup.w_value >> 8);
            switch (ctrl_sel) {
                FeatureControl.mute => {
                    if (setup.b_request == UacRequest.set_cur and setup.direction() == .out and setup.w_length == 1) {
                        return .{ .recv_out = 1 };
                    }
                    if (setup.b_request == UacRequest.get_cur and setup.direction() == .in and setup.w_length >= 1 and resp_buf.len >= 1) {
                        resp_buf[0] = if (self.muted) 1 else 0;
                        return .{ .send_in = resp_buf[0..1] };
                    }
                    return .stall;
                },
                FeatureControl.volume => {
                    if (setup.b_request == UacRequest.set_cur and setup.direction() == .out and setup.w_length == 2) {
                        return .{ .recv_out = 2 };
                    }
                    if (setup.direction() != .in or setup.w_length < 2 or resp_buf.len < 2) return .stall;
                    const val: i16 = switch (setup.b_request) {
                        UacRequest.get_cur => self.volume_db256,
                        UacRequest.get_min => self.cfg.volume_min_db256,
                        UacRequest.get_max => self.cfg.volume_max_db256,
                        UacRequest.get_res => self.cfg.volume_res_db256,
                        else => return .stall,
                    };
                    std.mem.writeInt(i16, resp_buf[0..2], val, .little);
                    return .{ .send_in = resp_buf[0..2] };
                },
                else => return .stall,
            }
        }

        // Sampling frequency control targets Iso IN / OUT endpoint.
        if (setup.recipient() == .endpoint) {
            const ep_raw: u8 = @truncate(setup.w_index & 0xFF);
            if (ep_raw != self.cfg.ep_iso_in.raw and ep_raw != self.cfg.ep_iso_out.raw) return .unhandled;
            const ctrl_sel: u8 = @truncate(setup.w_value >> 8);
            if (ctrl_sel != EpControl.sampling_freq) return .stall;
            if (setup.b_request == UacRequest.set_cur and setup.direction() == .out and setup.w_length == 3) {
                return .{ .recv_out = 3 };
            }
            if (setup.b_request == UacRequest.get_cur and setup.direction() == .in and setup.w_length >= 3 and resp_buf.len >= 3) {
                resp_buf[0] = @truncate(self.sample_rate_hz);
                resp_buf[1] = @truncate(self.sample_rate_hz >> 8);
                resp_buf[2] = @truncate(self.sample_rate_hz >> 16);
                return .{ .send_in = resp_buf[0..3] };
            }
            return .stall;
        }
        return .unhandled;
    }

    fn vtOnControlOutData(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        data: []const u8,
    ) dev_stack.ControlOutResult {
        const self = fromCtx(ctx);
        const ctrl_sel: u8 = @truncate(setup.w_value >> 8);
        if (setup.recipient() == .interface) {
            if (ctrl_sel == FeatureControl.mute and data.len == 1) {
                self.muted = (data[0] != 0);
                return .ack;
            }
            if (ctrl_sel == FeatureControl.volume and data.len == 2) {
                const v = std.mem.readInt(i16, data[0..2], .little);
                self.volume_db256 = std.math.clamp(v, self.cfg.volume_min_db256, self.cfg.volume_max_db256);
                return .ack;
            }
        } else if (setup.recipient() == .endpoint and ctrl_sel == EpControl.sampling_freq and data.len == 3) {
            const rate: u32 = @as(u32, data[0]) | (@as(u32, data[1]) << 8) | (@as(u32, data[2]) << 16);
            if (!isSupportedRate(rate)) return .stall;
            self.sample_rate_hz = rate;
            return .ack;
        }
        return .stall;
    }

    fn vtOnXferComplete(
        ctx: *anyopaque,
        dcd: Dcd,
        ep_addr: ch9.EndpointAddr,
        status: ch9.XferStatus,
        bytes: usize,
    ) void {
        const self = fromCtx(ctx);
        if (ep_addr.raw == self.cfg.ep_iso_out.raw) {
            self.rx_armed = false;
            if (status == .ok) {
                const n = @min(bytes, self.rx_pkt.len);
                for (self.rx_pkt[0..n]) |b| {
                    if (self.rx_len >= pcm_ring_cap) break;
                    self.rx_ring[self.rx_tail] = b;
                    self.rx_tail = (self.rx_tail + 1) % pcm_ring_cap;
                    self.rx_len += 1;
                }
            }
            if (self.speaker_active and (pcm_ring_cap - self.rx_len) >= self.cfg.iso_mps) {
                self.armSpeakerRx(dcd);
            }
        } else if (ep_addr.raw == self.cfg.ep_iso_in.raw) {
            self.tx_busy = false;
            if (status == .ok) {
                self.pumpMicTx(dcd) catch {};
            }
        }
    }
};

test {
    _ = device_uac_tests;
}

const device_uac_tests = struct {
    const usb = @import("../root.zig");
    const uac = usb.device.uac_audio;
    const host_stack = usb.host.stack;
    const wire = usb.sim.wire_bus;

    test "UAC 1.0 Audio: Feature Unit Mute/Volume, Sample Rate, Alt-Setting, and Iso PCM Streaming" {
        var bus = wire.WireBus.init();
        const node = bus.rootNode();

        var audio_dev: uac.UacAudioDevice = undefined;
        audio_dev.initInPlace(.{});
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
        var audio_dev: uac.UacAudioDevice = undefined;
        audio_dev.initInPlace(.{});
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

    test "UacAudioDevice.initInPlace resets dirty storage identically to init" {
        const cfg: uac.UacConfig = .{ .default_sample_rate = 44100, .ac_iface = 3 };
        const ref = uac.UacAudioDevice.init(cfg);
        var dev: uac.UacAudioDevice = undefined;
        @memset(std.mem.asBytes(&dev), 0x5A);
        dev.initInPlace(cfg);
        try std.testing.expectEqualDeep(ref, dev);
    }
};
