//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USB Audio Class 2.0 (UAC2 / Audio20) Device driver supporting:
//! - Audio Function IAD + UAC2 AudioControl (bcdADC 2.00) with Clock Source entity
//! - Clock Source `CS_SAM_FREQ_CONTROL` (CUR/RANGE) & `CS_CLOCK_VALID_CONTROL`
//! - Feature Unit Mute (CUR) & Volume (CUR/RANGE) controls
//! - Asynchronous Isochronous Speaker OUT with Explicit Feedback IN (FS 10.14 / HS 16.16)
//! - Isochronous Microphone IN streaming with Alt-Setting 0/1 bandwidth switching
//! Zero heap allocation, freestanding Zig.

const std = @import("std");
const ch9 = @import("../core/ch9.zig");
const desc = @import("../core/descriptor.zig");
const dcd_mod = @import("../hal/dcd.zig");
const dev_stack = @import("stack.zig");

const UsbError = ch9.UsbError;
const Dcd = dcd_mod.Dcd;

pub const uac2_protocol_version: u8 = 0x20; // AF_VERSION_02_00 / IP_VERSION_02_00

pub const Uac2Request = struct {
    pub const cur: u8 = 0x01;
    pub const range: u8 = 0x02;
};

pub const AcSubtype = struct {
    pub const header: u8 = 0x01;
    pub const input_terminal: u8 = 0x02;
    pub const output_terminal: u8 = 0x03;
    pub const feature_unit: u8 = 0x06;
    pub const clock_source: u8 = 0x0A;
    pub const clock_selector: u8 = 0x0B;
    pub const clock_multiplier: u8 = 0x0C;
};

pub const AsSubtype = struct {
    pub const as_general: u8 = 0x01;
    pub const format_type: u8 = 0x02;
};

pub const ClockSourceControl = struct {
    pub const sam_freq: u8 = 0x01;
    pub const clock_valid: u8 = 0x02;
};

pub const FeatureUnitControl = struct {
    pub const mute: u8 = 0x01;
    pub const volume: u8 = 0x02;
};

pub const AudioCategory = struct {
    pub const desktop_speaker: u8 = 0x01;
    pub const home_theater: u8 = 0x02;
    pub const microphone: u8 = 0x03;
    pub const headset: u8 = 0x04;
    pub const io_box: u8 = 0x08;
};

pub const IsoSync = struct {
    pub const none: u8 = 0x00;
    pub const asynchronous: u8 = 0x04;
    pub const adaptive: u8 = 0x08;
    pub const synchronous: u8 = 0x0C;
};

pub const IsoUsage = struct {
    pub const data: u8 = 0x00;
    pub const feedback: u8 = 0x10;
    pub const implicit_feedback_data: u8 = 0x20;
};

pub const default_supported_rates = [_]u32{ 44100, 48000, 96000, 192000 };

/// UAC2 Clock Source Descriptor (Audio20 Table 4-6, 8 bytes).
pub const ClockSourceDesc = struct {
    clock_id: u8,
    attributes: u8 = 0x03, // Internal programmable clock
    controls: u8 = 0x07, // Frequency R/W (0b11) | Validity RO (0b01 << 2)
    assoc_terminal: u8 = 0,
    i_clock_source: u8 = 0,

    pub const wire_len: usize = 8;

    pub fn encode(self: ClockSourceDesc, out: []u8) UsbError!usize {
        if (out.len < wire_len) return error.BufferTooSmall;
        out[0] = wire_len;
        out[1] = @backingInt(ch9.DescriptorType.cs_interface);
        out[2] = AcSubtype.clock_source;
        out[3] = self.clock_id;
        out[4] = self.attributes;
        out[5] = self.controls;
        out[6] = self.assoc_terminal;
        out[7] = self.i_clock_source;
        return wire_len;
    }

    pub fn decode(data: []const u8) UsbError!ClockSourceDesc {
        if (data.len < wire_len or data[0] < wire_len or
            data[1] != @backingInt(ch9.DescriptorType.cs_interface) or
            data[2] != AcSubtype.clock_source)
        {
            return error.InvalidDescriptor;
        }
        return .{
            .clock_id = data[3],
            .attributes = data[4],
            .controls = data[5],
            .assoc_terminal = data[6],
            .i_clock_source = data[7],
        };
    }
};

/// Compute nominal Full-Speed 10.14 feedback value (samples per 1 ms frame).
pub fn nominalFeedbackFs10_14(rate_hz: u32) u32 {
    const q14 = (@as(u64, rate_hz) << 14) / 1000;
    return @intCast(@min(q14, std.math.maxInt(u32)));
}

/// Compute nominal High-Speed 16.16 feedback value (samples per 125 us microframe).
pub fn nominalFeedbackHs16_16(rate_hz: u32) u32 {
    const q16 = (@as(u64, rate_hz) << 16) / 8000;
    return @intCast(@min(q16, std.math.maxInt(u32)));
}

/// Encode Full-Speed 10.14 explicit feedback value into 3 little-endian wire bytes.
pub fn encodeFeedbackFs10_14(q14: u32, out: *[3]u8) void {
    out[0] = @truncate(q14);
    out[1] = @truncate(q14 >> 8);
    out[2] = @truncate(q14 >> 16);
}

/// Decode 3-byte Full-Speed 10.14 feedback packet.
pub fn decodeFeedbackFs10_14(data: []const u8) UsbError!u32 {
    if (data.len < 3) return error.ProtocolError;
    return @as(u32, data[0]) | (@as(u32, data[1]) << 8) | (@as(u32, data[2]) << 16);
}

/// Encode High-Speed 16.16 explicit feedback value into 4 little-endian wire bytes.
pub fn encodeFeedbackHs16_16(q16: u32, out: *[4]u8) void {
    std.mem.writeInt(u32, out, q16, .little);
}

/// Decode 4-byte High-Speed 16.16 feedback packet.
pub fn decodeFeedbackHs16_16(data: []const u8) UsbError!u32 {
    if (data.len < 4) return error.ProtocolError;
    return std.mem.readInt(u32, data[0..4], .little);
}

pub const Uac2Config = struct {
    ac_iface: u8 = 0,
    as_out_iface: u8 = 1,
    as_in_iface: u8 = 2,
    enable_speaker: bool = true,
    enable_mic: bool = true,

    clock_source_id: u8 = 0x10,
    speaker_it_id: u8 = 0x01,
    feature_unit_id: u8 = 0x02,
    speaker_ot_id: u8 = 0x03,
    mic_it_id: u8 = 0x04,
    mic_ot_id: u8 = 0x05,

    ep_iso_out: ch9.EndpointAddr = ch9.EndpointAddr.init(2, .out),
    ep_fb_in: ?ch9.EndpointAddr = ch9.EndpointAddr.init(3, .in),
    ep_iso_in: ch9.EndpointAddr = ch9.EndpointAddr.init(1, .in),

    high_speed: bool = false,
    iso_mps: u16 = 384,
    channels: u8 = 2,
    subslot_size: u8 = 2,
    bit_resolution: u8 = 16,
    default_sample_rate: u32 = 48000,
    supported_rates: []const u32 = &default_supported_rates,
    category: u8 = AudioCategory.headset,
    feedback_interval: u8 = 4,

    volume_min_db256: i16 = -12800, // -50.0 dB
    volume_max_db256: i16 = 0, // 0.0 dB
    volume_res_db256: u16 = 256, // 1.0 dB
};

/// Zero-allocation UAC 2.0 Audio Device class driver.
pub const Uac2AudioDevice = struct {
    pub const pcm_ring_cap: usize = 4096;
    pub const max_iso_pkt: usize = 512;

    cfg: Uac2Config,
    configured: bool = false,
    speaker_active: bool = false,
    mic_active: bool = false,

    clock_valid: bool = true,
    sample_rate_hz: u32,
    muted: bool = false,
    volume_db256: i16 = -1536, // -6.0 dB

    rx_ring: [pcm_ring_cap]u8 = @splat(0),
    rx_head: usize = 0,
    rx_tail: usize = 0,
    rx_len: usize = 0,
    rx_pkt: [max_iso_pkt]u8 = @splat(0),
    rx_armed: bool = false,
    rx_packets: u64 = 0,
    rx_overruns: u64 = 0,

    tx_ring: [pcm_ring_cap]u8 = @splat(0),
    tx_head: usize = 0,
    tx_tail: usize = 0,
    tx_len: usize = 0,
    tx_pkt: [max_iso_pkt]u8 = @splat(0),
    tx_busy: bool = false,
    tx_packets: u64 = 0,

    fb_pkt: [4]u8 = @splat(0),
    fb_busy: bool = false,
    fb_sent_count: u64 = 0,

    pub fn init(cfg: Uac2Config) Uac2AudioDevice {
        return .{
            .cfg = cfg,
            .sample_rate_hz = cfg.default_sample_rate,
        };
    }

    pub fn initInPlace(self: *Uac2AudioDevice, cfg: Uac2Config) void {
        self.* = .{
            .cfg = cfg,
            .sample_rate_hz = cfg.default_sample_rate,
        };
    }

    pub fn classDriver(self: *Uac2AudioDevice) dev_stack.ClassDriver {
        return .{ .ptr = self, .vtable = &vtable };
    }

    pub fn interfaceCount(self: *const Uac2AudioDevice) u8 {
        var n: u8 = 1;
        if (self.cfg.enable_speaker) n += 1;
        if (self.cfg.enable_mic) n += 1;
        return n;
    }

    pub fn isSupportedRate(self: *const Uac2AudioDevice, rate: u32) bool {
        for (self.cfg.supported_rates) |r| {
            if (r == rate) return true;
        }
        return false;
    }

    /// Compute feedback fixed-point value adjusted proportionally by speaker ring fill.
    /// Returns FS 10.14 when `!cfg.high_speed`, HS 16.16 when `cfg.high_speed`.
    pub fn computeFeedbackValue(self: *const Uac2AudioDevice) u32 {
        const nom = if (self.cfg.high_speed)
            nominalFeedbackHs16_16(self.sample_rate_hz)
        else
            nominalFeedbackFs10_14(self.sample_rate_hz);

        // Proportional adjustment relative to 50% watermark, clamped to +/-1% of nominal.
        const half: i64 = @intCast(pcm_ring_cap / 2);
        const fill: i64 = @intCast(self.rx_len);
        const err_bytes: i64 = half - fill; // positive when draining -> ask host for slightly faster rate
        const max_delta: i64 = @max(@as(i64, 1), @divTrunc(@as(i64, nom), 100));
        const raw_delta: i64 = @divTrunc(err_bytes * max_delta, half);
        const delta = std.math.clamp(raw_delta, -max_delta, max_delta);
        const adjusted: i64 = @as(i64, nom) + delta;
        return @intCast(@max(@as(i64, 1), adjusted));
    }

    /// Queue an explicit asynchronous feedback packet on `ep_fb_in`.
    pub fn queueFeedback(self: *Uac2AudioDevice, dcd: Dcd) UsbError!void {
        const ep_fb = self.cfg.ep_fb_in orelse return error.NotSupported;
        if (!self.speaker_active) return error.InvalidState;
        if (self.fb_busy) return error.Busy;
        const val = self.computeFeedbackValue();
        self.fb_busy = true;
        errdefer self.fb_busy = false;
        if (self.cfg.high_speed) {
            encodeFeedbackHs16_16(val, &self.fb_pkt);
            try dcd.queueIn(ep_fb, self.fb_pkt[0..4]);
        } else {
            encodeFeedbackFs10_14(val, self.fb_pkt[0..3]);
            try dcd.queueIn(ep_fb, self.fb_pkt[0..3]);
        }
    }

    /// Emit complete UAC 2.0 IAD, AudioControl (Header, Clock Source, Terminals, Feature Unit),
    /// and AudioStreaming (Speaker Async Iso OUT + Feedback IN, Mic Iso IN) descriptors.
    pub fn writeDescriptors(self: *const Uac2AudioDevice, w: *desc.DescWriter) UsbError!void {
        const num_ifaces = self.interfaceCount();
        try w.writeIad(.{
            .first_interface = self.cfg.ac_iface,
            .interface_count = num_ifaces,
            .function_class = ch9.ClassCode.audio,
            .function_subclass = 0x00,
            .function_protocol = uac2_protocol_version,
        });

        // Audio Control Interface (bInterfaceSubClass = 0x01 AUDIOCONTROL, bInterfaceProtocol = 0x20)
        try w.writeInterface(.{
            .interface_number = self.cfg.ac_iface,
            .alternate_setting = 0,
            .num_endpoints = 0,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x01,
            .interface_protocol = uac2_protocol_version,
        });

        const fu_len: u16 = 6 + (@as(u16, self.cfg.channels) + 1) * 4;
        if (self.cfg.enable_speaker and fu_len > 255) return error.InvalidDescriptor;
        var ac_total: u16 = 9 + ClockSourceDesc.wire_len;
        if (self.cfg.enable_speaker) ac_total += 17 + fu_len + 12;
        if (self.cfg.enable_mic) ac_total += 17 + 12;

        // UAC2 CS AC Header Descriptor (9 bytes, Audio20 Table 4-5)
        const ac_hdr = [_]u8{
            9,
            @backingInt(ch9.DescriptorType.cs_interface),
            AcSubtype.header,
            0x00,
            0x02, // bcdADC = 0x0200
            self.cfg.category,
            @truncate(ac_total),
            @truncate(ac_total >> 8),
            0x00, // bmControls
        };
        try w.writeRaw(&ac_hdr);

        // Clock Source Entity Descriptor (8 bytes)
        var clk_buf: [ClockSourceDesc.wire_len]u8 = undefined;
        const clk_desc = ClockSourceDesc{ .clock_id = self.cfg.clock_source_id };
        _ = try clk_desc.encode(&clk_buf);
        try w.writeRaw(&clk_buf);

        const ch_cfg: u32 = if (self.cfg.channels >= 2) 0x00000003 else 0x00000001; // FL|FR or FL
        if (self.cfg.enable_speaker) {
            // Speaker Input Terminal (USB Streaming 0x0101, 17 bytes, Audio20 Table 4-9)
            try self.writeInputTerminal(w, self.cfg.speaker_it_id, 0x0101, ch_cfg);
            // Feature Unit (Mute R/W + Volume R/W on master channel 0, Audio20 Table 4-13)
            try self.writeFeatureUnit(w);
            // Speaker Output Terminal (Speaker 0x0301, 12 bytes, Audio20 Table 4-10)
            try self.writeOutputTerminal(w, self.cfg.speaker_ot_id, 0x0301, self.cfg.feature_unit_id);
        }
        if (self.cfg.enable_mic) {
            // Mic Input Terminal (Microphone 0x0201, 17 bytes)
            try self.writeInputTerminal(w, self.cfg.mic_it_id, 0x0201, ch_cfg);
            // Mic Output Terminal (USB Streaming 0x0101, 12 bytes)
            try self.writeOutputTerminal(w, self.cfg.mic_ot_id, 0x0101, self.cfg.mic_it_id);
        }

        if (self.cfg.enable_speaker) {
            try self.writeSpeakerAsIface(w, ch_cfg);
        }
        if (self.cfg.enable_mic) {
            try self.writeMicAsIface(w, ch_cfg);
        }
    }

    fn writeInputTerminal(
        self: *const Uac2AudioDevice,
        w: *desc.DescWriter,
        term_id: u8,
        term_type: u16,
        ch_cfg: u32,
    ) UsbError!void {
        var buf: [17]u8 = @splat(0);
        buf[0] = 17;
        buf[1] = @backingInt(ch9.DescriptorType.cs_interface);
        buf[2] = AcSubtype.input_terminal;
        buf[3] = term_id;
        std.mem.writeInt(u16, buf[4..6], term_type, .little);
        buf[6] = 0; // bAssocTerminal
        buf[7] = self.cfg.clock_source_id;
        buf[8] = self.cfg.channels;
        std.mem.writeInt(u32, buf[9..13], ch_cfg, .little);
        buf[13] = 0; // iChannelNames
        std.mem.writeInt(u16, buf[14..16], 0, .little); // bmControls
        buf[16] = 0; // iTerminal
        try w.writeRaw(&buf);
    }

    fn writeOutputTerminal(
        self: *const Uac2AudioDevice,
        w: *desc.DescWriter,
        term_id: u8,
        term_type: u16,
        source_id: u8,
    ) UsbError!void {
        var buf: [12]u8 = @splat(0);
        buf[0] = 12;
        buf[1] = @backingInt(ch9.DescriptorType.cs_interface);
        buf[2] = AcSubtype.output_terminal;
        buf[3] = term_id;
        std.mem.writeInt(u16, buf[4..6], term_type, .little);
        buf[6] = 0; // bAssocTerminal
        buf[7] = source_id;
        buf[8] = self.cfg.clock_source_id;
        std.mem.writeInt(u16, buf[9..11], 0, .little); // bmControls
        buf[11] = 0; // iTerminal
        try w.writeRaw(&buf);
    }

    fn writeFeatureUnit(self: *const Uac2AudioDevice, w: *desc.DescWriter) UsbError!void {
        const ch_entries: usize = @as(usize, self.cfg.channels) + 1;
        const total_len: usize = 6 + ch_entries * 4;
        if (total_len > 255) return error.InvalidDescriptor;
        var hdr = [_]u8{
            @intCast(total_len),
            @backingInt(ch9.DescriptorType.cs_interface),
            AcSubtype.feature_unit,
            self.cfg.feature_unit_id,
            self.cfg.speaker_it_id,
        };
        try w.writeRaw(&hdr);
        // Master channel 0: Mute R/W (0b11 << 0) | Volume R/W (0b11 << 2) = 0x0000000F
        var master: [4]u8 = undefined;
        std.mem.writeInt(u32, &master, 0x0000000F, .little);
        try w.writeRaw(&master);
        const zero4 = [_]u8{ 0, 0, 0, 0 };
        for (0..self.cfg.channels) |_| {
            try w.writeRaw(&zero4);
        }
        try w.writeRaw(&[_]u8{0}); // iFeature
    }

    fn writeAsCommonDescs(self: *const Uac2AudioDevice, w: *desc.DescWriter, term_link: u8, ch_cfg: u32) UsbError!void {
        // UAC2 CS AS_GENERAL (16 bytes, Audio20 Table 4-20)
        var as_gen: [16]u8 = @splat(0);
        as_gen[0] = 16;
        as_gen[1] = @backingInt(ch9.DescriptorType.cs_interface);
        as_gen[2] = AsSubtype.as_general;
        as_gen[3] = term_link;
        as_gen[4] = 0x00; // bmControls
        as_gen[5] = 0x01; // bFormatType = FORMAT_TYPE_I
        std.mem.writeInt(u32, as_gen[6..10], 0x00000001, .little); // bmFormats = PCM
        as_gen[10] = self.cfg.channels;
        std.mem.writeInt(u32, as_gen[11..15], ch_cfg, .little);
        as_gen[15] = 0; // iChannelNames
        try w.writeRaw(&as_gen);

        // UAC2 CS FORMAT_TYPE_I (6 bytes, Audio20 Format Spec Table 2-2)
        const fmt = [_]u8{
            6,
            @backingInt(ch9.DescriptorType.cs_interface),
            AsSubtype.format_type,
            0x01, // FORMAT_TYPE_I
            self.cfg.subslot_size,
            self.cfg.bit_resolution,
        };
        try w.writeRaw(&fmt);
    }

    fn writeSpeakerAsIface(self: *const Uac2AudioDevice, w: *desc.DescWriter, ch_cfg: u32) UsbError!void {
        // Alt 0: zero-bandwidth idle interface.
        try w.writeInterface(.{
            .interface_number = self.cfg.as_out_iface,
            .alternate_setting = 0,
            .num_endpoints = 0,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x02,
            .interface_protocol = uac2_protocol_version,
        });
        // Alt 1: active streaming (1 data EP + optional explicit feedback IN EP).
        const ep_count: u8 = if (self.cfg.ep_fb_in != null) 2 else 1;
        try w.writeInterface(.{
            .interface_number = self.cfg.as_out_iface,
            .alternate_setting = 1,
            .num_endpoints = ep_count,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x02,
            .interface_protocol = uac2_protocol_version,
        });
        try self.writeAsCommonDescs(w, self.cfg.speaker_it_id, ch_cfg);

        const sync_attr: u8 = if (self.cfg.ep_fb_in != null) IsoSync.asynchronous else IsoSync.synchronous;
        try w.writeEndpoint(.{
            .address = self.cfg.ep_iso_out,
            .attributes = @as(u8, @backingInt(ch9.TransferType.isochronous)) | sync_attr | IsoUsage.data,
            .max_packet_size = self.cfg.iso_mps,
            .interval = 1,
        });
        // UAC2 CS AS Audio Data Endpoint Descriptor (8 bytes, Audio20 Table 4-34)
        const cs_ep = [_]u8{ 8, @backingInt(ch9.DescriptorType.cs_endpoint), 0x01, 0x00, 0x00, 0x00, 0x00, 0x00 };
        try w.writeRaw(&cs_ep);

        if (self.cfg.ep_fb_in) |ep_fb| {
            try w.writeEndpoint(.{
                .address = ep_fb,
                .attributes = @as(u8, @backingInt(ch9.TransferType.isochronous)) | IsoSync.none | IsoUsage.feedback,
                .max_packet_size = if (self.cfg.high_speed) 4 else 3,
                .interval = self.cfg.feedback_interval,
            });
        }
    }

    fn writeMicAsIface(self: *const Uac2AudioDevice, w: *desc.DescWriter, ch_cfg: u32) UsbError!void {
        try w.writeInterface(.{
            .interface_number = self.cfg.as_in_iface,
            .alternate_setting = 0,
            .num_endpoints = 0,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x02,
            .interface_protocol = uac2_protocol_version,
        });
        try w.writeInterface(.{
            .interface_number = self.cfg.as_in_iface,
            .alternate_setting = 1,
            .num_endpoints = 1,
            .interface_class = ch9.ClassCode.audio,
            .interface_subclass = 0x02,
            .interface_protocol = uac2_protocol_version,
        });
        try self.writeAsCommonDescs(w, self.cfg.mic_ot_id, ch_cfg);
        try w.writeEndpoint(.{
            .address = self.cfg.ep_iso_in,
            .attributes = @as(u8, @backingInt(ch9.TransferType.isochronous)) | IsoSync.asynchronous | IsoUsage.data,
            .max_packet_size = self.cfg.iso_mps,
            .interval = 1,
        });
        const cs_ep = [_]u8{ 8, @backingInt(ch9.DescriptorType.cs_endpoint), 0x01, 0x00, 0x00, 0x00, 0x00, 0x00 };
        try w.writeRaw(&cs_ep);
    }

    /// Read PCM samples received from the host (speaker playback path).
    pub fn readSpeakerPcm(self: *Uac2AudioDevice, dcd: Dcd, out: []u8) usize {
        var count: usize = 0;
        while (count < out.len and self.rx_len > 0) : (count += 1) {
            out[count] = self.rx_ring[self.rx_head];
            self.rx_head = (self.rx_head + 1) % pcm_ring_cap;
            self.rx_len -= 1;
        }
        const mps: usize = @min(@as(usize, self.cfg.iso_mps), max_iso_pkt);
        if (self.speaker_active and !self.rx_armed and mps > 0 and (pcm_ring_cap - self.rx_len) >= mps) {
            self.armSpeakerRx(dcd);
        }
        return count;
    }

    /// Queue PCM samples for capture to the host (microphone path).
    pub fn writeMicPcm(self: *Uac2AudioDevice, dcd: Dcd, pcm: []const u8) UsbError!usize {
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

    fn armSpeakerRx(self: *Uac2AudioDevice, dcd: Dcd) void {
        const mps: usize = @min(@as(usize, self.cfg.iso_mps), max_iso_pkt);
        if (mps == 0) {
            self.rx_armed = false;
            return;
        }
        if (dcd.queueOut(self.cfg.ep_iso_out, self.rx_pkt[0..mps])) {
            self.rx_armed = true;
        } else |_| {
            self.rx_armed = false;
        }
    }

    fn pumpMicTx(self: *Uac2AudioDevice, dcd: Dcd) UsbError!void {
        if (self.tx_busy or !self.mic_active or self.tx_len == 0) return;
        const mps: usize = @min(@as(usize, self.cfg.iso_mps), max_iso_pkt);
        if (mps == 0) return;
        const chunk = @min(self.tx_len, mps);
        for (0..chunk) |i| {
            self.tx_pkt[i] = self.tx_ring[self.tx_head];
            self.tx_head = (self.tx_head + 1) % pcm_ring_cap;
        }
        self.tx_len -= chunk;
        self.tx_busy = true;
        errdefer self.tx_busy = false;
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

    fn fromCtx(ctx: *anyopaque) *Uac2AudioDevice {
        return @ptrCast(@alignCast(ctx));
    }

    fn vtOnConfigure(ctx: *anyopaque, _: Dcd, _: u8) UsbError!void {
        const self = fromCtx(ctx);
        self.configured = true;
        self.speaker_active = false;
        self.mic_active = false;
        self.fb_busy = false;
    }

    fn vtOnDeconfigure(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.speaker_active = false;
        self.mic_active = false;
        self.rx_armed = false;
        self.tx_busy = false;
        self.fb_busy = false;
    }

    fn vtOnReset(ctx: *anyopaque, _: Dcd) void {
        const self = fromCtx(ctx);
        self.configured = false;
        self.speaker_active = false;
        self.mic_active = false;
        self.sample_rate_hz = self.cfg.default_sample_rate;
        self.rx_head = 0;
        self.rx_tail = 0;
        self.rx_len = 0;
        self.rx_armed = false;
        self.tx_head = 0;
        self.tx_tail = 0;
        self.tx_len = 0;
        self.tx_busy = false;
        self.fb_busy = false;
    }

    fn vtOnSetInterface(ctx: *anyopaque, dcd: Dcd, iface: u8, alt: u8) UsbError!bool {
        const self = fromCtx(ctx);
        if (self.cfg.enable_speaker and iface == self.cfg.as_out_iface) {
            self.speaker_active = (alt == 1);
            self.rx_armed = false;
            self.fb_busy = false;
            if (self.speaker_active) {
                self.armSpeakerRx(dcd);
            }
            return true;
        }
        if (self.cfg.enable_mic and iface == self.cfg.as_in_iface) {
            self.mic_active = (alt == 1);
            self.tx_busy = false;
            if (self.mic_active) try self.pumpMicTx(dcd);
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
        if (setup.requestType() != .class or setup.recipient() != .interface) return .unhandled;
        const iface_id: u8 = @truncate(setup.w_index & 0xFF);
        if (iface_id != self.cfg.ac_iface) return .unhandled;

        const entity_id: u8 = @truncate(setup.w_index >> 8);
        const ctrl_sel: u8 = @truncate(setup.w_value >> 8);

        if (entity_id == self.cfg.clock_source_id) {
            return self.handleClockSourceSetup(setup, ctrl_sel, resp_buf);
        }
        if (self.cfg.enable_speaker and entity_id == self.cfg.feature_unit_id) {
            return self.handleFeatureUnitSetup(setup, ctrl_sel, resp_buf);
        }
        return .stall;
    }

    fn handleClockSourceSetup(
        self: *Uac2AudioDevice,
        setup: ch9.SetupPacket,
        ctrl_sel: u8,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        switch (ctrl_sel) {
            ClockSourceControl.sam_freq => {
                if (setup.b_request == Uac2Request.cur) {
                    if (setup.direction() == .out and setup.w_length == 4) {
                        return .{ .recv_out = 4 };
                    }
                    if (setup.direction() == .in and setup.w_length >= 4 and resp_buf.len >= 4) {
                        std.mem.writeInt(u32, resp_buf[0..4], self.sample_rate_hz, .little);
                        return .{ .send_in = resp_buf[0..4] };
                    }
                    return .stall;
                }
                if (setup.b_request == Uac2Request.range and setup.direction() == .in) {
                    const n_rates = self.cfg.supported_rates.len;
                    if (n_rates > std.math.maxInt(u16)) return .stall;
                    const body_bytes = std.math.mul(usize, n_rates, 12) catch return .stall;
                    const total = std.math.add(usize, 2, body_bytes) catch return .stall;
                    if (total > resp_buf.len) return .stall;
                    std.mem.writeInt(u16, resp_buf[0..2], @intCast(n_rates), .little);
                    for (self.cfg.supported_rates, 0..) |rate, idx| {
                        const off = 2 + idx * 12;
                        std.mem.writeInt(u32, resp_buf[off..][0..4], rate, .little);
                        std.mem.writeInt(u32, resp_buf[off + 4 ..][0..4], rate, .little);
                        std.mem.writeInt(u32, resp_buf[off + 8 ..][0..4], 0, .little);
                    }
                    return .{ .send_in = resp_buf[0..total] };
                }
                return .stall;
            },
            ClockSourceControl.clock_valid => {
                if (setup.b_request == Uac2Request.cur and setup.direction() == .in and
                    setup.w_length >= 1 and resp_buf.len >= 1)
                {
                    resp_buf[0] = if (self.clock_valid) 1 else 0;
                    return .{ .send_in = resp_buf[0..1] };
                }
                return .stall;
            },
            else => return .stall,
        }
    }

    fn handleFeatureUnitSetup(
        self: *Uac2AudioDevice,
        setup: ch9.SetupPacket,
        ctrl_sel: u8,
        resp_buf: []u8,
    ) dev_stack.ControlAction {
        switch (ctrl_sel) {
            FeatureUnitControl.mute => {
                if (setup.b_request != Uac2Request.cur) return .stall;
                if (setup.direction() == .out and setup.w_length == 1) {
                    return .{ .recv_out = 1 };
                }
                if (setup.direction() == .in and setup.w_length >= 1 and resp_buf.len >= 1) {
                    resp_buf[0] = if (self.muted) 1 else 0;
                    return .{ .send_in = resp_buf[0..1] };
                }
                return .stall;
            },
            FeatureUnitControl.volume => {
                if (setup.b_request == Uac2Request.cur) {
                    if (setup.direction() == .out and setup.w_length == 2) {
                        return .{ .recv_out = 2 };
                    }
                    if (setup.direction() == .in and setup.w_length >= 2 and resp_buf.len >= 2) {
                        std.mem.writeInt(i16, resp_buf[0..2], self.volume_db256, .little);
                        return .{ .send_in = resp_buf[0..2] };
                    }
                    return .stall;
                }
                if (setup.b_request == Uac2Request.range and setup.direction() == .in and resp_buf.len >= 8) {
                    std.mem.writeInt(u16, resp_buf[0..2], 1, .little);
                    std.mem.writeInt(i16, resp_buf[2..4], self.cfg.volume_min_db256, .little);
                    std.mem.writeInt(i16, resp_buf[4..6], self.cfg.volume_max_db256, .little);
                    std.mem.writeInt(u16, resp_buf[6..8], self.cfg.volume_res_db256, .little);
                    return .{ .send_in = resp_buf[0..8] };
                }
                return .stall;
            },
            else => return .stall,
        }
    }

    fn vtOnControlOutData(
        ctx: *anyopaque,
        _: Dcd,
        setup: ch9.SetupPacket,
        data: []const u8,
    ) dev_stack.ControlOutResult {
        const self = fromCtx(ctx);
        const iface_id: u8 = @truncate(setup.w_index & 0xFF);
        if (iface_id != self.cfg.ac_iface) return .stall;
        const entity_id: u8 = @truncate(setup.w_index >> 8);
        const ctrl_sel: u8 = @truncate(setup.w_value >> 8);

        if (entity_id == self.cfg.clock_source_id and ctrl_sel == ClockSourceControl.sam_freq and data.len == 4) {
            const rate = std.mem.readInt(u32, data[0..4], .little);
            if (!self.isSupportedRate(rate)) return .stall;
            self.sample_rate_hz = rate;
            return .ack;
        }
        if (self.cfg.enable_speaker and entity_id == self.cfg.feature_unit_id) {
            if (ctrl_sel == FeatureUnitControl.mute and data.len == 1) {
                self.muted = (data[0] != 0);
                return .ack;
            }
            if (ctrl_sel == FeatureUnitControl.volume and data.len == 2) {
                const v = std.mem.readInt(i16, data[0..2], .little);
                const lo = @min(self.cfg.volume_min_db256, self.cfg.volume_max_db256);
                const hi = @max(self.cfg.volume_min_db256, self.cfg.volume_max_db256);
                self.volume_db256 = std.math.clamp(v, lo, hi);
                return .ack;
            }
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
        if (self.cfg.enable_speaker and ep_addr.raw == self.cfg.ep_iso_out.raw) {
            self.rx_armed = false;
            if (status == .ok) {
                self.rx_packets +|= 1;
                const n = @min(bytes, self.rx_pkt.len);
                for (self.rx_pkt[0..n]) |b| {
                    if (self.rx_len >= pcm_ring_cap) {
                        self.rx_overruns +|= 1;
                        break;
                    }
                    self.rx_ring[self.rx_tail] = b;
                    self.rx_tail = (self.rx_tail + 1) % pcm_ring_cap;
                    self.rx_len += 1;
                }
            }
            const mps: usize = @min(@as(usize, self.cfg.iso_mps), max_iso_pkt);
            if (self.speaker_active and mps > 0 and (pcm_ring_cap - self.rx_len) >= mps) {
                self.armSpeakerRx(dcd);
            }
        } else if (self.cfg.enable_mic and ep_addr.raw == self.cfg.ep_iso_in.raw) {
            self.tx_busy = false;
            if (status == .ok) {
                self.tx_packets +|= 1;
                self.pumpMicTx(dcd) catch {};
            }
        } else if (self.cfg.ep_fb_in) |ep_fb| {
            if (ep_addr.raw == ep_fb.raw) {
                self.fb_busy = false;
                if (status == .ok) {
                    self.fb_sent_count +|= 1;
                }
            }
        }
    }
};
