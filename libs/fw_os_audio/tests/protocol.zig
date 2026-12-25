//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os_audio.protocol`: canonical `fw_rpc` wire
//! encode/decode round-trips, capability version checks, and refusal cases.

const std = @import("std");
const audio = @import("fw_os_audio");
const proto = audio.protocol;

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
