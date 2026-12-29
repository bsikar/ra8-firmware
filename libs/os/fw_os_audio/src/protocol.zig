//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Versioned, zero-allocation `fw_rpc` wire protocol between `cpu0` (`fw_os`
//! UI/DAP/mini-player) and `cpu1` (`AudioDaemon`).
//!
//! Every message conforms to `fw_rpc.codec` canonical little-endian framing
//! with explicit comptime bounds (`max_len`) and zero heap allocation.

const std = @import("std");
const rpc = @import("fw_rpc");

/// Wire protocol version negotiated during RPC handshake and tagged on state payloads.
pub const protocol_version: u16 = 1;

/// Maximum `fw_rpc` request/response/event body size in bytes.
pub const max_rpc_body: usize = 384;

/// Maximum track metadata string sizes carried on the wire and in snapshots.
pub const max_title_len: usize = 64;
pub const max_artist_len: usize = 48;
pub const max_codec_name_len: usize = 16;

/// Maximum tracks packed into a single `set_queue` wire batch (use `QueueFlags.append`
/// for larger queues up to `queue.max_queue_tracks`).
pub const max_wire_batch_tracks: usize = 8;

/// Size in bytes of one serialized `QueueTrackWire` entry in `SetQueueArgs.tracks_blob`.
pub const wire_track_entry_bytes: usize = 32;

/// Maximum bytes in `SetQueueArgs.tracks_blob`.
pub const max_tracks_blob_len: usize = max_wire_batch_tracks * wire_track_entry_bytes;

/// `fw_rpc` envelope instantiated for the audio daemon protocol.
pub const Env = rpc.Envelope(max_rpc_body);

/// Capability bits carried in `fw_rpc.Hello.caps`.
/// Upper 16 bits carry `protocol_version`; lower 16 bits carry feature flags.
pub const Caps = struct {
    pub const gapless: u32 = 1 << 0;
    pub const eq_10band: u32 = 1 << 1;
    pub const crossfeed: u32 = 1 << 2;
    pub const loudness_norm: u32 = 1 << 3;
    pub const audiobook_bookmarks: u32 = 1 << 4;
    pub const desktop_amp: u32 = 1 << 5;
    pub const lock_free_snapshot: u32 = 1 << 6;

    pub const default_features: u32 =
        gapless | eq_10band | crossfeed | loudness_norm | audiobook_bookmarks | desktop_amp | lock_free_snapshot;

    pub fn pack(version: u16, features: u32) u32 {
        return (@as(u32, version) << 16) | (features & 0xFFFF);
    }

    pub fn versionOf(caps: u32) u16 {
        return @intCast(caps >> 16);
    }

    pub fn featuresOf(caps: u32) u32 {
        return caps & 0xFFFF;
    }

    pub fn isCompatible(caps: u32) bool {
        return versionOf(caps) == protocol_version;
    }
};

/// RPC method identifiers (`u16`) dispatched by `AudioDaemon`.
pub const Method = struct {
    pub const play: u16 = 0x0001;
    pub const pause: u16 = 0x0002;
    pub const stop: u16 = 0x0003;
    pub const seek: u16 = 0x0004;
    pub const next: u16 = 0x0005;
    pub const prev: u16 = 0x0006;
    pub const set_queue: u16 = 0x0007;
    pub const set_volume_db: u16 = 0x0008;
    pub const set_output_route: u16 = 0x0009;
    pub const set_amp_mode: u16 = 0x000A;
    pub const set_eq: u16 = 0x000B;
    pub const set_crossfeed: u16 = 0x000C;
    pub const set_loudness_norm: u16 = 0x000D;
    pub const get_state: u16 = 0x000E;
    pub const set_playback_modes: u16 = 0x000F;
    pub const save_bookmark: u16 = 0x0010;
    pub const restore_bookmark: u16 = 0x0011;
};

/// RPC asynchronous event topics (`u16`) pushed from `cpu1` to `cpu0`.
pub const Topic = struct {
    pub const state_event: u16 = 0x0001;
    pub const fault_event: u16 = 0x0002;
};

/// Application-specific RPC refusal codes (`>= rpc.Code.first_app`).
pub const AppError = enum(u16) {
    se_hv_lockout = rpc.Code.first_app + 0,
    thermal_lockout = rpc.Code.first_app + 1,
    pd_lockout = rpc.Code.first_app + 2,
    relay_busy = rpc.Code.first_app + 3,
    hardware_fault = rpc.Code.first_app + 4,
    empty_queue = rpc.Code.first_app + 5,
    invalid_arg = rpc.Code.first_app + 6,
    bookmark_not_found = rpc.Code.first_app + 7,
    version_mismatch = rpc.Code.first_app + 8,

    pub fn toRpcCode(self: AppError) rpc.Code {
        return @fromBackingInt(@intCast(@backingInt(self)));
    }

    pub fn fromRpcCode(code: rpc.Code) ?AppError {
        return std.enums.fromInt(AppError, @backingInt(code));
    }
};

/// Playback state aligned with `fw_os.AudioService.PlaybackState`.
pub const PlaybackState = enum(u8) {
    stopped = 0,
    playing = 1,
    paused = 2,
    buffering = 3,
    faulted = 4,
};

/// Audio output route aligned with `fw_os.AudioService.OutputRoute`.
pub const OutputRoute = enum(u8) {
    se_3_5mm = 0,
    bal_4_4mm = 1,
    bluetooth = 2,
    usb_dac = 3,

    pub const bt = OutputRoute.bluetooth;
};

/// Amplifier power mode aligned with `fw_os.AudioService.AmpMode`.
pub const AmpMode = enum(u8) {
    portable = 0,
    desktop = 1,
};

/// Physical headphone amplifier rail state driven by `RouteController`.
pub const AmpRailLevel = enum(u8) {
    off = 0,
    portable_5v = 1,
    desktop_8v5 = 2,
    desktop_12v = 3,
};

/// Desktop mode lockout reason aligned with `fw_os.AudioService.DesktopLockout`.
pub const DesktopLockout = enum(u8) {
    none = 0,
    se_headphone_connected = 1,
    no_pd_power = 2,
    thermal_limit = 3,
};

/// 10-band parametric EQ preset aligned with `fw_os.AudioService.EqPreset`.
pub const EqPreset = enum(u8) {
    flat = 0,
    bass_boost = 1,
    vocal = 2,
    classical = 3,
    jazz = 4,
    rock = 5,
    custom = 6,
};

/// Headphone crossfeed profile.
pub const CrossfeedPreset = enum(u8) {
    off = 0,
    subtle = 1,
    meier = 2,
    bauer = 3,
    strong = 4,
};

/// ReplayGain / EBU R128 loudness normalization mode.
pub const LoudnessNormMode = enum(u8) {
    off = 0,
    track = 1,
    album = 2,
    ebu_r128 = 3,
};

/// Queue repeat mode aligned with `fw_os.AudioService.RepeatMode`.
pub const RepeatMode = enum(u8) {
    off = 0,
    one = 1,
    all = 2,
};

/// Active stream codec identifier.
pub const AudioCodec = enum(u8) {
    unknown = 0,
    pcm = 1,
    flac = 2,
    alac = 3,
    dsd = 4,
    mp3 = 5,
    aac = 6,
    opus = 7,
    vorbis = 8,

    pub fn displayName(self: AudioCodec) []const u8 {
        return switch (self) {
            .unknown => "UNK",
            .pcm => "PCM",
            .flac => "FLAC",
            .alac => "ALAC",
            .dsd => "DSD",
            .mp3 => "MP3",
            .aac => "AAC",
            .opus => "OPUS",
            .vorbis => "VORBIS",
        };
    }
};

/// Thermal protection tier aligned with `fw_drv_power.tmp1075` policy.
pub const ThermalTier = enum(u8) {
    normal = 0,
    warm_throttle = 1,
    hot_disable_desktop_amp = 2,
    critical_shutdown = 3,
};

/// Hardware and daemon fault bitmask (`u16`).
pub const FaultBits = struct {
    pub const none: u16 = 0;
    pub const dac_fault: u16 = 1 << 0;
    pub const relay_fault: u16 = 1 << 1;
    pub const dc_offset: u16 = 1 << 2;
    pub const amp_ocp: u16 = 1 << 3;
    pub const thermal_trip: u16 = 1 << 4;
    pub const underrun_storm: u16 = 1 << 5;
    pub const codec_error: u16 = 1 << 6;
    pub const critical_mask: u16 = dac_fault | relay_fault | dc_offset | amp_ocp | thermal_trip;
};

/// Flag bits for `SetQueueArgs.flags`.
pub const QueueFlags = struct {
    pub const replace: u8 = 0;
    pub const append: u8 = 1 << 0;
    pub const autoplay: u8 = 1 << 1;
    pub const resume_bookmark: u8 = 1 << 2;
    pub const shuffle: u8 = 1 << 3;
};

/// Flag bits for `StateWire.flags`.
pub const StateFlags = struct {
    pub const muted: u16 = 1 << 0;
    pub const crossfeed_enabled: u16 = 1 << 1;
    pub const loudness_norm_enabled: u16 = 1 << 2;
    pub const gapless_ready: u16 = 1 << 3;
    pub const shuffle: u16 = 1 << 4;
    pub const transition_active: u16 = 1 << 5;
    pub const eq_enabled: u16 = 1 << 6;
};

/// Minimum and maximum hardware DAC volume in 0.5 dB steps (-127.5 dB .. 0.0 dB).
pub const min_volume_half_db: i16 = -255;
pub const max_volume_half_db: i16 = 0;

/// Minimum and maximum 10-band EQ gain in 0.5 dB steps (-12.0 dB .. +12.0 dB).
pub const min_eq_band_half_db: i8 = -24;
pub const max_eq_band_half_db: i8 = 24;

pub const EmptyArgs = struct {
    proto_version: u16 = protocol_version,
};

pub const PlayArgs = struct {
    proto_version: u16 = protocol_version,
    /// Optional 1-based queue index override (`0` = resume/play current track).
    track_index_plus_one: u16 = 0,
};

pub const SeekArgs = struct {
    proto_version: u16 = protocol_version,
    position_ms: u32,
};

pub const PrevArgs = struct {
    proto_version: u16 = protocol_version,
    /// `0` = restart current track if >= 3 s elapsed; `1` = always jump to previous track.
    force_previous: u8 = 0,
};

/// Fixed 32-byte little-endian descriptor packed inside `SetQueueArgs.tracks_blob`.
pub const QueueTrackWire = struct {
    track_id: u32,
    book_id: u32 = 0,
    duration_ms: u32 = 0,
    cue_start_ms: u32 = 0,
    cue_end_ms: u32 = 0,
    encoder_delay_samples: u16 = 0,
    encoder_padding_samples: u16 = 0,
    sample_rate_hz: u32 = 44_100,
    bit_depth: u8 = 16,
    channels: u8 = 2,
    codec: AudioCodec = .flac,
    chapter_index: u8 = 0,

    pub fn pack(self: QueueTrackWire, out: *[wire_track_entry_bytes]u8) void {
        std.mem.writeInt(u32, out[0..4], self.track_id, .little);
        std.mem.writeInt(u32, out[4..8], self.book_id, .little);
        std.mem.writeInt(u32, out[8..12], self.duration_ms, .little);
        std.mem.writeInt(u32, out[12..16], self.cue_start_ms, .little);
        std.mem.writeInt(u32, out[16..20], self.cue_end_ms, .little);
        std.mem.writeInt(u16, out[20..22], self.encoder_delay_samples, .little);
        std.mem.writeInt(u16, out[22..24], self.encoder_padding_samples, .little);
        std.mem.writeInt(u32, out[24..28], self.sample_rate_hz, .little);
        out[28] = self.bit_depth;
        out[29] = self.channels;
        out[30] = @backingInt(self.codec);
        out[31] = self.chapter_index;
    }

    pub fn unpack(in: *const [wire_track_entry_bytes]u8) rpc.codec.Error!QueueTrackWire {
        const codec = std.enums.fromInt(AudioCodec, in[30]) orelse return error.BadTag;
        return .{
            .track_id = std.mem.readInt(u32, in[0..4], .little),
            .book_id = std.mem.readInt(u32, in[4..8], .little),
            .duration_ms = std.mem.readInt(u32, in[8..12], .little),
            .cue_start_ms = std.mem.readInt(u32, in[12..16], .little),
            .cue_end_ms = std.mem.readInt(u32, in[16..20], .little),
            .encoder_delay_samples = std.mem.readInt(u16, in[20..22], .little),
            .encoder_padding_samples = std.mem.readInt(u16, in[22..24], .little),
            .sample_rate_hz = std.mem.readInt(u32, in[24..28], .little),
            .bit_depth = in[28],
            .channels = in[29],
            .codec = codec,
            .chapter_index = in[31],
        };
    }
};

pub const SetQueueArgs = struct {
    proto_version: u16 = protocol_version,
    flags: u8 = QueueFlags.replace,
    repeat: RepeatMode = .off,
    start_index: u16 = 0,
    shuffle_seed: u32 = 0,
    tracks_blob: []const u8,

    pub const max_len = .{ .tracks_blob = max_tracks_blob_len };
};

pub const SetVolumeDbArgs = struct {
    proto_version: u16 = protocol_version,
    /// Target volume in 0.5 dB steps (`-255..0`).
    volume_half_db: i16,
    /// `0` = unmuted, `1` = muted, `2` = keep current mute state.
    mute_action: u8 = 2,
};

pub const SetOutputRouteArgs = struct {
    proto_version: u16 = protocol_version,
    route: OutputRoute,
};

pub const SetAmpModeArgs = struct {
    proto_version: u16 = protocol_version,
    mode: AmpMode,
};

pub const SetEqArgs = struct {
    proto_version: u16 = protocol_version,
    enabled: u8,
    preset: EqPreset,
    b0: i8 = 0,
    b1: i8 = 0,
    b2: i8 = 0,
    b3: i8 = 0,
    b4: i8 = 0,
    b5: i8 = 0,
    b6: i8 = 0,
    b7: i8 = 0,
    b8: i8 = 0,
    b9: i8 = 0,

    pub fn fromBands(enabled: bool, preset: EqPreset, bands: [10]i8) SetEqArgs {
        return .{
            .enabled = if (enabled) 1 else 0,
            .preset = preset,
            .b0 = bands[0],
            .b1 = bands[1],
            .b2 = bands[2],
            .b3 = bands[3],
            .b4 = bands[4],
            .b5 = bands[5],
            .b6 = bands[6],
            .b7 = bands[7],
            .b8 = bands[8],
            .b9 = bands[9],
        };
    }

    pub fn toBands(self: SetEqArgs) [10]i8 {
        return .{ self.b0, self.b1, self.b2, self.b3, self.b4, self.b5, self.b6, self.b7, self.b8, self.b9 };
    }
};

pub const SetCrossfeedArgs = struct {
    proto_version: u16 = protocol_version,
    enabled: u8,
    preset: CrossfeedPreset,
};

pub const SetLoudnessNormArgs = struct {
    proto_version: u16 = protocol_version,
    mode: LoudnessNormMode,
    /// Preamp adjustment in tenths of a dB (`-120..+120`).
    preamp_tenth_db: i16 = 0,
};

pub const SetPlaybackModesArgs = struct {
    proto_version: u16 = protocol_version,
    /// `0` = off, `1` = on, `2` = unchanged.
    shuffle_action: u8 = 2,
    repeat: RepeatMode = .off,
    /// `1` = apply `repeat`, `0` = keep existing repeat mode.
    apply_repeat: u8 = 1,
    shuffle_seed: u32 = 0,
};

pub const SaveBookmarkArgs = struct {
    proto_version: u16 = protocol_version,
    book_id: u32,
    position_ms: u32,
    chapter_index: u16 = 0,
    speed_x100: u16 = 100,
};

pub const RestoreBookmarkArgs = struct {
    proto_version: u16 = protocol_version,
    book_id: u32,
};

pub const BookmarkReply = struct {
    proto_version: u16 = protocol_version,
    book_id: u32,
    position_ms: u32,
    chapter_index: u16,
    speed_x100: u16,
};

/// Compact state payload returned by `get_state` / control commands and pushed
/// asynchronously on `Topic.state_event`.
pub const StateWire = struct {
    proto_version: u16 = protocol_version,
    state: PlaybackState,
    route: OutputRoute,
    amp_mode: AmpMode,
    active_rail: AmpRailLevel,
    desktop_lockout: DesktopLockout,
    eq_preset: EqPreset,
    crossfeed_preset: CrossfeedPreset,
    loudness_mode: LoudnessNormMode,
    repeat: RepeatMode,
    codec: AudioCodec,
    bit_depth: u8,
    flags: u16,
    fault_bits: u16,
    volume_half_db: i16,
    queue_index: u16,
    queue_len: u16,
    track_id: u32,
    position_ms: u32,
    duration_ms: u32,
    sample_rate_hz: u32,
    underrun_count: u32,
    gapless_transitions: u32,
    eq_b0: i8,
    eq_b1: i8,
    eq_b2: i8,
    eq_b3: i8,
    eq_b4: i8,
    eq_b5: i8,
    eq_b6: i8,
    eq_b7: i8,
    eq_b8: i8,
    eq_b9: i8,
    title: []const u8,
    artist: []const u8,

    pub const max_len = .{
        .title = max_title_len,
        .artist = max_artist_len,
    };

    pub fn eqBands(self: StateWire) [10]i8 {
        return .{
            self.eq_b0, self.eq_b1, self.eq_b2, self.eq_b3, self.eq_b4,
            self.eq_b5, self.eq_b6, self.eq_b7, self.eq_b8, self.eq_b9,
        };
    }
};

/// Immediate fault/lockout telemetry event emitted on `Topic.fault_event`.
pub const FaultEventWire = struct {
    proto_version: u16 = protocol_version,
    fault_bits: u16,
    desktop_lockout: DesktopLockout,
    thermal_tier: ThermalTier,
    active_rail: AmpRailLevel,
    underrun_count: u32,
    fault_count: u32,
};

pub fn encodeMessage(comptime T: type, value: T, out: []u8) rpc.codec.Error![]const u8 {
    return rpc.codec.encode(T, value, out);
}

pub fn decodeMessage(comptime T: type, bytes: []const u8) rpc.codec.Error!T {
    return rpc.codec.decode(T, bytes);
}

comptime {
    std.debug.assert(rpc.codec.maxSize(SetQueueArgs) <= max_rpc_body);
    std.debug.assert(rpc.codec.maxSize(StateWire) <= max_rpc_body);
    std.debug.assert(rpc.codec.maxSize(FaultEventWire) <= max_rpc_body);
    std.debug.assert(rpc.codec.maxSize(SetEqArgs) <= max_rpc_body);
    std.debug.assert(rpc.codec.maxSize(BookmarkReply) <= max_rpc_body);
}

test "capability version packing and compatibility" {
    const caps = proto.Caps.pack(proto.protocol_version, proto.Caps.default_features);
    try std.testing.expectEqual(proto.protocol_version, proto.Caps.versionOf(caps));
    try std.testing.expectEqual(proto.Caps.default_features, proto.Caps.featuresOf(caps));
    try std.testing.expect(proto.Caps.isCompatible(caps));

    const older = proto.Caps.pack(proto.protocol_version + 1, proto.Caps.gapless);
    try std.testing.expect(!proto.Caps.isCompatible(older));
}

test "all RPC command payloads round-trip cleanly via fw_rpc codec" {
    var buf: [proto.max_rpc_body]u8 = undefined;

    {
        const play: proto.PlayArgs = .{ .track_index_plus_one = 3 };
        const enc = try proto.encodeMessage(proto.PlayArgs, play, &buf);
        const dec = try proto.decodeMessage(proto.PlayArgs, enc);
        try std.testing.expectEqual(play, dec);
    }
    {
        const seek: proto.SeekArgs = .{ .position_ms = 123_456 };
        const enc = try proto.encodeMessage(proto.SeekArgs, seek, &buf);
        const dec = try proto.decodeMessage(proto.SeekArgs, enc);
        try std.testing.expectEqual(seek, dec);
    }
    {
        const prev: proto.PrevArgs = .{ .force_previous = 1 };
        const enc = try proto.encodeMessage(proto.PrevArgs, prev, &buf);
        const dec = try proto.decodeMessage(proto.PrevArgs, enc);
        try std.testing.expectEqual(prev, dec);
    }
    {
        const vol: proto.SetVolumeDbArgs = .{ .volume_half_db = -35, .mute_action = 0 };
        const enc = try proto.encodeMessage(proto.SetVolumeDbArgs, vol, &buf);
        const dec = try proto.decodeMessage(proto.SetVolumeDbArgs, enc);
        try std.testing.expectEqual(vol, dec);
    }
    {
        const route: proto.SetOutputRouteArgs = .{ .route = .bal_4_4mm };
        const enc = try proto.encodeMessage(proto.SetOutputRouteArgs, route, &buf);
        const dec = try proto.decodeMessage(proto.SetOutputRouteArgs, enc);
        try std.testing.expectEqual(route, dec);
    }
    {
        const amp: proto.SetAmpModeArgs = .{ .mode = .desktop };
        const enc = try proto.encodeMessage(proto.SetAmpModeArgs, amp, &buf);
        const dec = try proto.decodeMessage(proto.SetAmpModeArgs, enc);
        try std.testing.expectEqual(amp, dec);
    }
    {
        const bands = [10]i8{ 4, 2, 0, -2, -4, 0, 2, 4, 6, 3 };
        const eq = proto.SetEqArgs.fromBands(true, .custom, bands);
        const enc = try proto.encodeMessage(proto.SetEqArgs, eq, &buf);
        const dec = try proto.decodeMessage(proto.SetEqArgs, enc);
        try std.testing.expectEqual(eq, dec);
        try std.testing.expectEqualSlices(i8, &bands, &dec.toBands());
    }
    {
        const cf: proto.SetCrossfeedArgs = .{ .enabled = 1, .preset = .meier };
        const enc = try proto.encodeMessage(proto.SetCrossfeedArgs, cf, &buf);
        const dec = try proto.decodeMessage(proto.SetCrossfeedArgs, enc);
        try std.testing.expectEqual(cf, dec);
    }
    {
        const ln: proto.SetLoudnessNormArgs = .{ .mode = .ebu_r128, .preamp_tenth_db = -15 };
        const enc = try proto.encodeMessage(proto.SetLoudnessNormArgs, ln, &buf);
        const dec = try proto.decodeMessage(proto.SetLoudnessNormArgs, enc);
        try std.testing.expectEqual(ln, dec);
    }
    {
        const bm: proto.SaveBookmarkArgs = .{
            .book_id = 42,
            .position_ms = 987_654,
            .chapter_index = 7,
            .speed_x100 = 125,
        };
        const enc = try proto.encodeMessage(proto.SaveBookmarkArgs, bm, &buf);
        const dec = try proto.decodeMessage(proto.SaveBookmarkArgs, enc);
        try std.testing.expectEqual(bm, dec);
    }
}

test "SetQueueArgs and packed QueueTrackWire batch round-trip" {
    const items = [_]proto.QueueTrackWire{
        .{
            .track_id = 101,
            .duration_ms = 240_000,
            .cue_start_ms = 0,
            .cue_end_ms = 240_000,
            .encoder_delay_samples = 576,
            .encoder_padding_samples = 1152,
            .sample_rate_hz = 96_000,
            .bit_depth = 24,
            .channels = 2,
            .codec = .flac,
        },
        .{
            .track_id = 102,
            .book_id = 77,
            .duration_ms = 1_800_000,
            .sample_rate_hz = 48_000,
            .bit_depth = 16,
            .channels = 1,
            .codec = .opus,
            .chapter_index = 3,
        },
    };
    var blob: [items.len * proto.wire_track_entry_bytes]u8 = undefined;
    for (items, 0..) |item, i| {
        item.pack(blob[i * proto.wire_track_entry_bytes ..][0..proto.wire_track_entry_bytes]);
    }

    const args: proto.SetQueueArgs = .{
        .flags = proto.QueueFlags.autoplay | proto.QueueFlags.resume_bookmark,
        .repeat = .all,
        .start_index = 1,
        .shuffle_seed = 0x1234_5678,
        .tracks_blob = &blob,
    };

    var wire_buf: [proto.max_rpc_body]u8 = undefined;
    const encoded = try proto.encodeMessage(proto.SetQueueArgs, args, &wire_buf);
    const decoded = try proto.decodeMessage(proto.SetQueueArgs, encoded);

    try std.testing.expectEqual(args.flags, decoded.flags);
    try std.testing.expectEqual(args.repeat, decoded.repeat);
    try std.testing.expectEqual(args.start_index, decoded.start_index);
    try std.testing.expectEqual(args.shuffle_seed, decoded.shuffle_seed);
    try std.testing.expectEqual(blob.len, decoded.tracks_blob.len);

    const t0 = try proto.QueueTrackWire.unpack(decoded.tracks_blob[0..proto.wire_track_entry_bytes]);
    const t1 = try proto.QueueTrackWire.unpack(decoded.tracks_blob[proto.wire_track_entry_bytes..][0..proto.wire_track_entry_bytes]);
    try std.testing.expectEqual(items[0], t0);
    try std.testing.expectEqual(items[1], t1);

    // Invalid codec tag inside packed wire entry is rejected cleanly.
    var bad_entry = blob[0..proto.wire_track_entry_bytes].*;
    bad_entry[30] = 0xFE;
    try std.testing.expectError(error.BadTag, proto.QueueTrackWire.unpack(&bad_entry));
}

test "StateWire and FaultEventWire round-trip and AudioStatus projection" {
    const state_wire: proto.StateWire = .{
        .state = .playing,
        .route = .bal_4_4mm,
        .amp_mode = .desktop,
        .active_rail = .desktop_12v,
        .desktop_lockout = .none,
        .eq_preset = .jazz,
        .crossfeed_preset = .bauer,
        .loudness_mode = .album,
        .repeat = .all,
        .codec = .flac,
        .bit_depth = 24,
        .flags = proto.StateFlags.crossfeed_enabled |
            proto.StateFlags.loudness_norm_enabled |
            proto.StateFlags.gapless_ready |
            proto.StateFlags.shuffle,
        .fault_bits = proto.FaultBits.none,
        .volume_half_db = -24,
        .queue_index = 2,
        .queue_len = 12,
        .track_id = 555,
        .position_ms = 45_100,
        .duration_ms = 312_000,
        .sample_rate_hz = 192_000,
        .underrun_count = 1,
        .gapless_transitions = 4,
        .eq_b0 = 2,
        .eq_b1 = 1,
        .eq_b2 = 0,
        .eq_b3 = -1,
        .eq_b4 = 0,
        .eq_b5 = 1,
        .eq_b6 = 2,
        .eq_b7 = 1,
        .eq_b8 = 0,
        .eq_b9 = -2,
        .title = "Kind of Blue",
        .artist = "Miles Davis",
    };

    var wire_buf: [proto.max_rpc_body]u8 = undefined;
    const enc = try proto.encodeMessage(proto.StateWire, state_wire, &wire_buf);
    const dec = try proto.decodeMessage(proto.StateWire, enc);
    try std.testing.expectEqualStrings("Kind of Blue", dec.title);
    try std.testing.expectEqualStrings("Miles Davis", dec.artist);
    try std.testing.expectEqual(@as(u32, 192_000), dec.sample_rate_hz);

    const status = audio.AudioStatus.fromStateWire(dec);
    try std.testing.expectEqual(proto.PlaybackState.playing, status.state);
    try std.testing.expectEqual(proto.OutputRoute.bal_4_4mm, status.route);
    try std.testing.expectEqual(proto.AmpMode.desktop, status.amp_mode);
    try std.testing.expectEqualStrings("FLAC", status.codec());
    try std.testing.expectEqualStrings("Kind of Blue", status.title());
    try std.testing.expectEqualStrings("Miles Davis", status.artist());
    try std.testing.expect(status.gapless_ready);
    try std.testing.expect(status.crossfeed_enabled);
    try std.testing.expect(status.loudness_norm_enabled);
    try std.testing.expect(status.shuffle);
    try std.testing.expectEqual(@as(i8, 2), status.eq_bands_db[0]);
    try std.testing.expectEqual(@as(i8, -2), status.eq_bands_db[9]);

    const fault: proto.FaultEventWire = .{
        .fault_bits = proto.FaultBits.thermal_trip,
        .desktop_lockout = .thermal_limit,
        .thermal_tier = .hot_disable_desktop_amp,
        .active_rail = .portable_5v,
        .underrun_count = 3,
        .fault_count = 1,
    };
    const f_enc = try proto.encodeMessage(proto.FaultEventWire, fault, &wire_buf);
    const f_dec = try proto.decodeMessage(proto.FaultEventWire, f_enc);
    try std.testing.expectEqual(fault, f_dec);
}

test "AppError round-trips through fw_rpc Code space" {
    const errs = [_]proto.AppError{
        .se_hv_lockout,
        .thermal_lockout,
        .pd_lockout,
        .relay_busy,
        .hardware_fault,
        .empty_queue,
        .invalid_arg,
        .bookmark_not_found,
        .version_mismatch,
    };
    for (errs) |e| {
        const code = e.toRpcCode();
        try std.testing.expectEqual(e, proto.AppError.fromRpcCode(code).?);
    }
}

const audio = @import("root.zig");
const proto = @This();
