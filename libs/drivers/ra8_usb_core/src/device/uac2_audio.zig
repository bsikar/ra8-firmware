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

    /// Initialize in-place without materializing a ~9.3 KiB struct value on stack.
    pub fn initInPlace(self: *Uac2AudioDevice, cfg: Uac2Config) void {
        self.cfg = cfg;
        self.configured = false;
        self.speaker_active = false;
        self.mic_active = false;
        self.clock_valid = true;
        self.sample_rate_hz = cfg.default_sample_rate;
        self.muted = false;
        self.volume_db256 = -1536;
        @memset(&self.rx_ring, 0);
        self.rx_head = 0;
        self.rx_tail = 0;
        self.rx_len = 0;
        @memset(&self.rx_pkt, 0);
        self.rx_armed = false;
        self.rx_packets = 0;
        self.rx_overruns = 0;
        @memset(&self.tx_ring, 0);
        self.tx_head = 0;
        self.tx_tail = 0;
        self.tx_len = 0;
        @memset(&self.tx_pkt, 0);
        self.tx_busy = false;
        self.tx_packets = 0;
        @memset(&self.fb_pkt, 0);
        self.fb_busy = false;
        self.fb_sent_count = 0;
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

test {
    _ = device_uac2_tests;
}

const device_uac2_tests = struct {
    const usb = @import("../root.zig");
    const uac2 = usb.device.uac2_audio;
    const host_stack = usb.host.stack;
    const wire = usb.sim.wire_bus;

    test "UAC2 descriptors parse cleanly with Clock Source entity and Explicit Feedback EP" {
        var audio: uac2.Uac2AudioDevice = undefined;
        audio.initInPlace(.{ .high_speed = true });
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

        var audio: uac2.Uac2AudioDevice = undefined;
        audio.initInPlace(.{ .high_speed = true });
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

    test "Uac2AudioDevice.initInPlace resets dirty storage identically to init" {
        const cfg: uac2.Uac2Config = .{ .high_speed = true, .default_sample_rate = 96000 };
        const ref = uac2.Uac2AudioDevice.init(cfg);
        var dev: uac2.Uac2AudioDevice = undefined;
        @memset(std.mem.asBytes(&dev), 0xC3);
        dev.initInPlace(cfg);
        try std.testing.expectEqualDeep(ref, dev);
    }
};
