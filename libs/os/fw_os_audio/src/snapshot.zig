//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Lock-free SeqLock status and telemetry snapshots shared between `cpu1`
//! (`AudioDaemon`) and `cpu0` (`fw_os` persistent mini-player & DAP UI).
//!
//! `AudioStatus` aligns field-for-field with `fw_os.AudioService.AudioStatus`.

const std = @import("std");
const protocol = @import("protocol.zig");

/// Persistent mini-player and DAP audio status snapshot aligned with `fw_os`.
pub const AudioStatus = struct {
    state: protocol.PlaybackState = .stopped,
    volume_half_db: i16 = -40,
    muted: bool = false,
    route: protocol.OutputRoute = .se_3_5mm,
    amp_mode: protocol.AmpMode = .portable,
    desktop_lockout_reason: protocol.DesktopLockout = .none,
    eq_preset: protocol.EqPreset = .flat,
    eq_bands_db: [10]i8 = @splat(0),
    crossfeed_enabled: bool = false,
    loudness_norm_enabled: bool = false,
    gapless_ready: bool = false,
    shuffle: bool = false,
    repeat: protocol.RepeatMode = .off,
    position_ms: u32 = 0,
    duration_ms: u32 = 0,
    sample_rate_hz: u32 = 44_100,
    bit_depth: u8 = 16,
    codec_buf: [protocol.max_codec_name_len]u8 = @splat(0),
    codec_len: u8 = 0,
    title_buf: [protocol.max_title_len]u8 = @splat(0),
    title_len: u8 = 0,
    artist_buf: [protocol.max_artist_len]u8 = @splat(0),
    artist_len: u8 = 0,
    queue_index: u16 = 0,
    queue_len: u16 = 0,
    underrun_count: u32 = 0,

    pub fn codec(self: *const AudioStatus) []const u8 {
        return self.codec_buf[0..@min(@as(usize, self.codec_len), self.codec_buf.len)];
    }

    pub fn title(self: *const AudioStatus) []const u8 {
        return self.title_buf[0..@min(@as(usize, self.title_len), self.title_buf.len)];
    }

    pub fn artist(self: *const AudioStatus) []const u8 {
        return self.artist_buf[0..@min(@as(usize, self.artist_len), self.artist_buf.len)];
    }

    pub fn setCodecName(self: *AudioStatus, text: []const u8) void {
        const n = @min(text.len, self.codec_buf.len);
        @memcpy(self.codec_buf[0..n], text[0..n]);
        self.codec_len = @intCast(n);
    }

    pub fn setTitle(self: *AudioStatus, text: []const u8) void {
        const n = @min(text.len, self.title_buf.len);
        @memcpy(self.title_buf[0..n], text[0..n]);
        self.title_len = @intCast(n);
    }

    pub fn setArtist(self: *AudioStatus, text: []const u8) void {
        const n = @min(text.len, self.artist_buf.len);
        @memcpy(self.artist_buf[0..n], text[0..n]);
        self.artist_len = @intCast(n);
    }

    pub fn fromStateWire(wire: protocol.StateWire) AudioStatus {
        var out: AudioStatus = .{
            .state = wire.state,
            .volume_half_db = wire.volume_half_db,
            .muted = (wire.flags & protocol.StateFlags.muted) != 0,
            .route = wire.route,
            .amp_mode = wire.amp_mode,
            .desktop_lockout_reason = wire.desktop_lockout,
            .eq_preset = wire.eq_preset,
            .eq_bands_db = wire.eqBands(),
            .crossfeed_enabled = (wire.flags & protocol.StateFlags.crossfeed_enabled) != 0,
            .loudness_norm_enabled = (wire.flags & protocol.StateFlags.loudness_norm_enabled) != 0,
            .gapless_ready = (wire.flags & protocol.StateFlags.gapless_ready) != 0,
            .shuffle = (wire.flags & protocol.StateFlags.shuffle) != 0,
            .repeat = wire.repeat,
            .position_ms = wire.position_ms,
            .duration_ms = wire.duration_ms,
            .sample_rate_hz = wire.sample_rate_hz,
            .bit_depth = wire.bit_depth,
            .queue_index = wire.queue_index,
            .queue_len = wire.queue_len,
            .underrun_count = wire.underrun_count,
        };
        out.setCodecName(wire.codec.displayName());
        out.setTitle(wire.title);
        out.setArtist(wire.artist);
        return out;
    }
};

/// Daemon health, safety, and audio pipeline telemetry counters.
pub const TelemetrySnapshot = struct {
    frames_rendered: u64 = 0,
    underrun_count: u32 = 0,
    consecutive_underruns: u16 = 0,
    fault_count: u32 = 0,
    active_faults: u16 = protocol.FaultBits.none,
    gapless_transitions: u32 = 0,
    relay_switches: u32 = 0,
    thermal_foldbacks: u32 = 0,
    pd_foldbacks: u32 = 0,
    active_rail: protocol.AmpRailLevel = .off,
    thermal_tier: protocol.ThermalTier = .normal,
    transition_active: bool = false,
    track_id: u32 = 0,
};

/// Lock-free single-writer (`cpu1`), multi-reader (`cpu0`) SeqLock slot.
///
/// The sequence number is odd while `cpu1` is writing and even when stable.
/// Readers never block `cpu1` and retry up to `max_read_attempts` if a write
/// overlaps, guaranteeing tear-free snapshots in shared SRAM.
pub const SharedSnapshot = struct {
    pub const max_read_attempts: usize = 8;

    seq: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    status: AudioStatus = .{},
    telemetry: TelemetrySnapshot = .{},

    /// Publishes a new consistent status and telemetry pair from `cpu1`.
    pub fn publish(self: *SharedSnapshot, status: AudioStatus, telemetry: TelemetrySnapshot) void {
        const start = self.seq.load(.monotonic);
        // Odd sequence marks an active write window.
        self.seq.store(start +% 1, .release);
        self.status = status;
        self.telemetry = telemetry;
        // Even non-zero sequence publishes the complete snapshot (skip 0 on u32 wrap).
        const next_even = if (start +% 2 == 0) @as(u32, 2) else start +% 2;
        self.seq.store(next_even, .release);
    }

    /// Reads a tear-free snapshot without blocking `cpu1`.
    /// Returns `false` if no snapshot has been published yet or if a concurrent
    /// writer remained active across `max_read_attempts`.
    pub fn read(
        self: *const SharedSnapshot,
        out_status: *AudioStatus,
        out_telemetry: ?*TelemetrySnapshot,
    ) bool {
        var attempt: usize = 0;
        while (attempt < max_read_attempts) : (attempt += 1) {
            const seq1 = self.seq.load(.acquire);
            if (seq1 == 0 or (seq1 & 1) != 0) continue;

            const status_copy = self.status;
            const telemetry_copy = self.telemetry;

            const seq2 = self.seq.load(.acquire);
            if (seq1 == seq2) {
                out_status.* = status_copy;
                if (out_telemetry) |dst| dst.* = telemetry_copy;
                return true;
            }
        }
        return false;
    }

    /// Returns the monotonic completed-publish count (`seq / 2`).
    pub fn publishCount(self: *const SharedSnapshot) u32 {
        return self.seq.load(.acquire) >> 1;
    }
};

test "SharedSnapshot publish stays readable across u32 sequence wraparound" {
    var snap = SharedSnapshot{};
    snap.seq.store(std.math.maxInt(u32) - 1, .monotonic); // 0xFFFF_FFFE
    var st = AudioStatus{ .state = .playing, .volume_half_db = -12 };
    st.setTitle("WrapTest");
    snap.publish(st, .{ .frames_rendered = 777 });
    var out_st: AudioStatus = .{};
    var out_tel: TelemetrySnapshot = .{};
    try std.testing.expect(snap.read(&out_st, &out_tel));
    try std.testing.expectEqualStrings("WrapTest", out_st.title());
    try std.testing.expectEqual(@as(u64, 777), out_tel.frames_rendered);
}

const audio = @import("root.zig");

test "SharedSnapshot SeqLock rejects uninitialized and active-writer windows" {
    var slot: audio.SharedSnapshot = .{};
    var st: audio.AudioStatus = .{};
    var tel: audio.TelemetrySnapshot = .{};

    // Uninitialized slot returns false
    try std.testing.expect(!slot.read(&st, &tel));
    try std.testing.expectEqual(@as(u32, 0), slot.publishCount());

    // Published snapshot reads cleanly and increments monotonic publishCount
    var pub_status: audio.AudioStatus = .{ .state = .playing, .volume_half_db = -20 };
    pub_status.setTitle("Test Song");
    slot.publish(pub_status, .{ .gapless_transitions = 3 });
    try std.testing.expectEqual(@as(u32, 1), slot.publishCount());
    try std.testing.expect(slot.read(&st, &tel));
    try std.testing.expectEqualStrings("Test Song", st.title());
    try std.testing.expectEqual(@as(u32, 3), tel.gapless_transitions);

    // Odd sequence (simulated concurrent cpu1 writer in progress) never returns torn data
    slot.seq.store(3, .release);
    try std.testing.expect(!slot.read(&st, &tel));
}
