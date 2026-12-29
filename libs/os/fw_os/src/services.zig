//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed system services facade (`PowerService`, `ThermalService`,
//! `StorageService`, `AudioService`, `SyncService`, `OtaService`,
//! `SettingsStore`). Every hardware boundary is an optional vtable so host
//! apps and tests work out-of-the-box without mock boilerplate.

const std = @import("std");
const types = @import("types.zig");
const settings_mod = @import("settings.zig");
const bus_mod = @import("service_bus.zig");

const Error = types.Error;
const ServiceBus = bus_mod.ServiceBus;
pub const SettingsStore = settings_mod.SettingsStore;
pub const SettingsBackend = settings_mod.SettingsBackend;
pub const SettingKey = settings_mod.SettingKey;

// ---------------------------------------------------------------------------
// Power Service
// ---------------------------------------------------------------------------

pub const PowerStatus = struct {
    battery_pct: u8 = 0,
    voltage_mv: u16 = 0,
    current_ma: i16 = 0,
    charging: bool = false,
    usb_connected: bool = false,
    pd_negotiated_mv: u16 = 0,
    pd_negotiated_ma: u16 = 0,
    pd_desktop_ready: bool = false,
    cell1_mv: u16 = 0,
    cell2_mv: u16 = 0,

    pub fn eql(self: PowerStatus, other: PowerStatus) bool {
        return std.meta.eql(self, other);
    }
};

pub const PowerBackend = struct {
    ptr: *anyopaque,
    poll: ?*const fn (ptr: *anyopaque, out: *PowerStatus) bool = null,
    requestSleep: ?*const fn (ptr: *anyopaque) Error!void = null,
    setChargeLimitPct: ?*const fn (ptr: *anyopaque, pct: u8) Error!void = null,
};

pub const PowerService = struct {
    current: PowerStatus = .{},
    has_sample: bool = false,
    charge_limit_pct: u8 = 100,
    sleep_requested: bool = false,
    backend: ?PowerBackend = null,

    pub fn init(backend: ?PowerBackend) PowerService {
        return .{ .backend = backend };
    }

    pub fn isMeasured(self: *const PowerService) bool {
        return self.has_sample;
    }

    pub fn batteryPct(self: *const PowerService) ?u8 {
        if (!self.has_sample) return null;
        return @min(self.current.battery_pct, 100);
    }

    pub fn status(self: *const PowerService) PowerStatus {
        return self.current;
    }

    pub fn updateStatus(self: *PowerService, next: PowerStatus) bool {
        const first = !self.has_sample;
        self.has_sample = true;
        if (!first and self.current.eql(next)) return false;
        self.current = next;
        return true;
    }

    pub fn poll(self: *PowerService) bool {
        const be = self.backend orelse return false;
        const poll_fn = be.poll orelse return false;
        var next = self.current;
        if (!poll_fn(be.ptr, &next)) return false;
        return self.updateStatus(next);
    }

    pub fn requestSleep(self: *PowerService) Error!void {
        if (self.backend) |be| {
            if (be.requestSleep) |f| try f(be.ptr);
        }
        self.sleep_requested = true;
    }

    pub fn setChargeLimitPct(self: *PowerService, pct: u8) Error!void {
        const clamped: u8 = std.math.clamp(pct, 50, 100);
        if (self.backend) |be| {
            if (be.setChargeLimitPct) |f| try f(be.ptr, clamped);
        }
        self.charge_limit_pct = clamped;
    }
};

// ---------------------------------------------------------------------------
// Thermal Service
// ---------------------------------------------------------------------------

pub const ThermalState = enum(u8) {
    nominal = 0,
    warm = 1,
    hot = 2,
    critical = 3,
};

pub const ThermalStatus = struct {
    state: ThermalState = .nominal,
    soc_temp_c_x10: i16 = 0,
    battery_temp_c_x10: i16 = 0,
    amp_temp_c_x10: i16 = 0,
    desktop_amp_locked_out: bool = false,

    pub fn eql(self: ThermalStatus, other: ThermalStatus) bool {
        return std.meta.eql(self, other);
    }

    pub fn classify(soc_x10: i16, battery_x10: i16, amp_x10: i16) ThermalStatus {
        const peak = @max(soc_x10, @max(battery_x10, amp_x10));
        const state: ThermalState = if (peak >= 650)
            .critical
        else if (peak >= 550)
            .hot
        else if (peak >= 450)
            .warm
        else
            .nominal;
        return .{
            .state = state,
            .soc_temp_c_x10 = soc_x10,
            .battery_temp_c_x10 = battery_x10,
            .amp_temp_c_x10 = amp_x10,
            .desktop_amp_locked_out = (state == .hot or state == .critical or amp_x10 >= 550),
        };
    }
};

pub const ThermalBackend = struct {
    ptr: *anyopaque,
    poll: ?*const fn (ptr: *anyopaque, out: *ThermalStatus) bool = null,
};

pub const ThermalService = struct {
    current: ThermalStatus = .{},
    has_sample: bool = false,
    backend: ?ThermalBackend = null,

    pub fn init(backend: ?ThermalBackend) ThermalService {
        return .{ .backend = backend };
    }

    pub fn isMeasured(self: *const ThermalService) bool {
        return self.has_sample;
    }

    pub fn status(self: *const ThermalService) ThermalStatus {
        return self.current;
    }

    pub fn isDesktopAmpAllowed(self: *const ThermalService) bool {
        return !self.current.desktop_amp_locked_out and
            self.current.state != .hot and
            self.current.state != .critical;
    }

    pub fn updateStatus(self: *ThermalService, next: ThermalStatus) bool {
        const first = !self.has_sample;
        self.has_sample = true;
        if (!first and self.current.eql(next)) return false;
        self.current = next;
        return true;
    }

    pub fn poll(self: *ThermalService) bool {
        const be = self.backend orelse return false;
        const poll_fn = be.poll orelse return false;
        var next = self.current;
        if (!poll_fn(be.ptr, &next)) return false;
        return self.updateStatus(next);
    }
};

// ---------------------------------------------------------------------------
// Storage Service
// ---------------------------------------------------------------------------

pub const StorageStatus = struct {
    sd_mounted: bool = false,
    sd_total_mb: u32 = 0,
    sd_free_mb: u32 = 0,
    nor_total_kb: u32 = 0,
    nor_free_kb: u32 = 0,
    usb_msc_active: bool = false,

    pub fn eql(self: StorageStatus, other: StorageStatus) bool {
        return std.meta.eql(self, other);
    }
};

pub const StorageBackend = struct {
    ptr: *anyopaque,
    poll: ?*const fn (ptr: *anyopaque, out: *StorageStatus) bool = null,
    remountSd: ?*const fn (ptr: *anyopaque) Error!void = null,
    setUsbMsc: ?*const fn (ptr: *anyopaque, enabled: bool) Error!void = null,
};

pub const StorageService = struct {
    current: StorageStatus = .{},
    has_sample: bool = false,
    backend: ?StorageBackend = null,

    pub fn init(backend: ?StorageBackend) StorageService {
        return .{ .backend = backend };
    }

    pub fn isMeasured(self: *const StorageService) bool {
        return self.has_sample;
    }

    pub fn status(self: *const StorageService) StorageStatus {
        return self.current;
    }

    pub fn updateStatus(self: *StorageService, next: StorageStatus) bool {
        const first = !self.has_sample;
        self.has_sample = true;
        if (!first and self.current.eql(next)) return false;
        self.current = next;
        return true;
    }

    pub fn poll(self: *StorageService) bool {
        const be = self.backend orelse return false;
        const poll_fn = be.poll orelse return false;
        var next = self.current;
        if (!poll_fn(be.ptr, &next)) return false;
        return self.updateStatus(next);
    }

    pub fn remountSd(self: *StorageService) Error!void {
        if (self.backend) |be| {
            if (be.remountSd) |f| try f(be.ptr);
        }
        self.current.sd_mounted = true;
    }

    pub fn setUsbMsc(self: *StorageService, enabled: bool) Error!void {
        if (self.backend) |be| {
            if (be.setUsbMsc) |f| try f(be.ptr, enabled);
        }
        self.current.usb_msc_active = enabled;
    }
};

// ---------------------------------------------------------------------------
// Audio Service (abstract hook for `libs/os/fw_os_audio` cpu1 AudioDaemon)
// ---------------------------------------------------------------------------

pub const PlaybackState = enum(u8) {
    stopped = 0,
    playing = 1,
    paused = 2,
    buffering = 3,
    faulted = 4,
};

pub const OutputRoute = enum(u8) {
    se_3_5mm = 0,
    bal_4_4mm = 1,
    bluetooth = 2,
    usb_dac = 3,
};

pub const AmpMode = enum(u8) {
    portable = 0,
    desktop = 1,
};

pub const DesktopLockout = enum(u8) {
    none = 0,
    se_headphone_connected = 1,
    no_pd_power = 2,
    thermal_limit = 3,
};

pub const EqPreset = enum(u8) {
    flat = 0,
    bass_boost = 1,
    vocal = 2,
    classical = 3,
    jazz = 4,
    rock = 5,
    custom = 6,
};

pub const RepeatMode = enum(u8) {
    off = 0,
    one = 1,
    all = 2,
};

pub const AudioStatus = struct {
    state: PlaybackState = .stopped,
    volume_half_db: i16 = -40,
    muted: bool = false,
    route: OutputRoute = .se_3_5mm,
    amp_mode: AmpMode = .portable,
    desktop_lockout_reason: DesktopLockout = .none,
    eq_preset: EqPreset = .flat,
    eq_bands_db: [10]i8 = @splat(0),
    crossfeed_enabled: bool = false,
    loudness_norm_enabled: bool = false,
    gapless_ready: bool = false,
    shuffle: bool = false,
    repeat: RepeatMode = .off,
    position_ms: u32 = 0,
    duration_ms: u32 = 0,
    sample_rate_hz: u32 = 0,
    bit_depth: u8 = 0,
    codec_buf: [16]u8 = @splat(0),
    codec_len: u8 = 0,
    title_buf: [64]u8 = @splat(0),
    title_len: u8 = 0,
    artist_buf: [48]u8 = @splat(0),
    artist_len: u8 = 0,
    queue_index: u16 = 0,
    queue_len: u16 = 0,
    underrun_count: u32 = 0,

    pub fn codec(self: *const AudioStatus) []const u8 {
        return self.codec_buf[0..self.codec_len];
    }

    pub fn title(self: *const AudioStatus) []const u8 {
        return self.title_buf[0..self.title_len];
    }

    pub fn artist(self: *const AudioStatus) []const u8 {
        return self.artist_buf[0..self.artist_len];
    }

    pub fn setCodec(self: *AudioStatus, s: []const u8) void {
        const n: usize = @min(s.len, self.codec_buf.len);
        @memcpy(self.codec_buf[0..n], s[0..n]);
        self.codec_len = @intCast(n);
    }

    pub fn setTitle(self: *AudioStatus, s: []const u8) void {
        const n: usize = @min(s.len, self.title_buf.len);
        @memcpy(self.title_buf[0..n], s[0..n]);
        self.title_len = @intCast(n);
    }

    pub fn setArtist(self: *AudioStatus, s: []const u8) void {
        const n: usize = @min(s.len, self.artist_buf.len);
        @memcpy(self.artist_buf[0..n], s[0..n]);
        self.artist_len = @intCast(n);
    }

    pub fn eql(self: *const AudioStatus, other: *const AudioStatus) bool {
        return std.meta.eql(self.*, other.*);
    }
};

pub const AudioBackend = struct {
    ptr: *anyopaque,
    play: ?*const fn (ptr: *anyopaque) Error!void = null,
    pause: ?*const fn (ptr: *anyopaque) Error!void = null,
    stop: ?*const fn (ptr: *anyopaque) Error!void = null,
    seekMs: ?*const fn (ptr: *anyopaque, position_ms: u32) Error!void = null,
    next: ?*const fn (ptr: *anyopaque) Error!void = null,
    prev: ?*const fn (ptr: *anyopaque) Error!void = null,
    setVolumeHalfDb: ?*const fn (ptr: *anyopaque, half_db: i16) Error!void = null,
    setMuted: ?*const fn (ptr: *anyopaque, muted: bool) Error!void = null,
    setOutputRoute: ?*const fn (ptr: *anyopaque, route: OutputRoute) Error!void = null,
    setAmpMode: ?*const fn (ptr: *anyopaque, mode: AmpMode) Error!void = null,
    setEq: ?*const fn (ptr: *anyopaque, preset: EqPreset, bands_db: [10]i8) Error!void = null,
    setCrossfeed: ?*const fn (ptr: *anyopaque, enabled: bool) Error!void = null,
    setLoudnessNorm: ?*const fn (ptr: *anyopaque, enabled: bool) Error!void = null,
    setShuffle: ?*const fn (ptr: *anyopaque, enabled: bool) Error!void = null,
    setRepeat: ?*const fn (ptr: *anyopaque, mode: RepeatMode) Error!void = null,
    pollStatus: ?*const fn (ptr: *anyopaque, out: *AudioStatus) bool = null,
};

pub const AudioService = struct {
    pub const MIN_VOLUME_HALF_DB: i16 = -160; // -80.0 dB
    pub const MAX_VOLUME_HALF_DB: i16 = 0; // 0.0 dB

    current: AudioStatus = .{},
    has_sample: bool = false,
    backend: ?AudioBackend = null,
    dirty_event: bool = false,

    pub fn init(backend: ?AudioBackend) AudioService {
        return .{ .backend = backend };
    }

    pub fn isMeasured(self: *const AudioService) bool {
        return self.has_sample;
    }

    pub fn status(self: *const AudioService) AudioStatus {
        return self.current;
    }

    /// True when a track is playing or paused and warrants the persistent mini-player bar.
    pub fn isMiniPlayerActive(self: *const AudioService) bool {
        return self.current.state == .playing or
            self.current.state == .paused or
            self.current.state == .buffering;
    }

    pub fn setTrackMeta(
        self: *AudioService,
        title_str: []const u8,
        artist_str: []const u8,
        codec_str: []const u8,
        sample_rate_hz: u32,
        bit_depth: u8,
        duration_ms: u32,
    ) void {
        self.current.setTitle(title_str);
        self.current.setArtist(artist_str);
        self.current.setCodec(codec_str);
        self.current.sample_rate_hz = sample_rate_hz;
        self.current.bit_depth = bit_depth;
        self.current.duration_ms = duration_ms;
        self.has_sample = true;
        self.dirty_event = true;
    }

    pub fn play(self: *AudioService) Error!void {
        if (self.backend) |be| {
            if (be.play) |f| try f(be.ptr);
        }
        self.current.state = .playing;
        self.has_sample = true;
        self.dirty_event = true;
    }

    pub fn pause(self: *AudioService) Error!void {
        if (self.backend) |be| {
            if (be.pause) |f| try f(be.ptr);
        }
        if (self.current.state == .playing or self.current.state == .buffering) {
            self.current.state = .paused;
            self.has_sample = true;
            self.dirty_event = true;
        }
    }

    pub fn togglePlayPause(self: *AudioService) Error!void {
        if (self.current.state == .playing) {
            try self.pause();
        } else {
            try self.play();
        }
    }

    pub fn stop(self: *AudioService) Error!void {
        if (self.backend) |be| {
            if (be.stop) |f| try f(be.ptr);
        }
        self.current.state = .stopped;
        self.current.position_ms = 0;
        self.dirty_event = true;
    }

    pub fn seekMs(self: *AudioService, position_ms: u32) Error!void {
        const clamped = if (self.current.duration_ms > 0)
            @min(position_ms, self.current.duration_ms)
        else
            position_ms;
        if (self.backend) |be| {
            if (be.seekMs) |f| try f(be.ptr, clamped);
        }
        self.current.position_ms = clamped;
        self.dirty_event = true;
    }

    pub fn next(self: *AudioService) Error!void {
        if (self.backend) |be| {
            if (be.next) |f| try f(be.ptr);
        }
        if (self.current.queue_len > 0) {
            self.current.queue_index = @intCast((@as(u32, self.current.queue_index) + 1) % self.current.queue_len);
        }
        self.current.position_ms = 0;
        self.dirty_event = true;
    }

    pub fn prev(self: *AudioService) Error!void {
        if (self.backend) |be| {
            if (be.prev) |f| try f(be.ptr);
        }
        if (self.current.queue_len > 0) {
            self.current.queue_index = if (self.current.queue_index == 0)
                self.current.queue_len - 1
            else
                self.current.queue_index - 1;
        }
        self.current.position_ms = 0;
        self.dirty_event = true;
    }

    pub fn setVolumeHalfDb(self: *AudioService, half_db: i16) Error!void {
        const clamped: i16 = std.math.clamp(half_db, MIN_VOLUME_HALF_DB, MAX_VOLUME_HALF_DB);
        if (self.backend) |be| {
            if (be.setVolumeHalfDb) |f| try f(be.ptr, clamped);
        }
        self.current.volume_half_db = clamped;
        self.dirty_event = true;
    }

    pub fn adjustVolumeHalfDb(self: *AudioService, delta_half_db: i16) Error!void {
        const sum: i32 = @as(i32, self.current.volume_half_db) + @as(i32, delta_half_db);
        const clamped: i16 = @intCast(std.math.clamp(sum, MIN_VOLUME_HALF_DB, MAX_VOLUME_HALF_DB));
        try self.setVolumeHalfDb(clamped);
    }

    pub fn setMuted(self: *AudioService, muted: bool) Error!void {
        if (self.backend) |be| {
            if (be.setMuted) |f| try f(be.ptr, muted);
        }
        self.current.muted = muted;
        self.has_sample = true;
        self.dirty_event = true;
    }

    pub fn setOutputRoute(self: *AudioService, route: OutputRoute) Error!void {
        // Switching to SE 3.5mm automatically drops desktop amp mode to portable.
        if (route == .se_3_5mm and self.current.amp_mode == .desktop) {
            if (self.backend) |be| {
                if (be.setAmpMode) |f| try f(be.ptr, .portable);
            }
            self.current.amp_mode = .portable;
            self.current.desktop_lockout_reason = .se_headphone_connected;
        }
        if (self.backend) |be| {
            if (be.setOutputRoute) |f| try f(be.ptr, route);
        }
        self.current.route = route;
        self.has_sample = true;
        self.dirty_event = true;
    }

    /// Guarded amp mode switch enforcing hardware safety lockouts before
    /// delegating to `cpu1` AudioDaemon.
    pub fn setAmpModeGuarded(
        self: *AudioService,
        mode: AmpMode,
        power: PowerStatus,
        thermal: ThermalStatus,
    ) Error!void {
        if (mode == .desktop) {
            if (self.current.route == .se_3_5mm) {
                self.current.desktop_lockout_reason = .se_headphone_connected;
                self.dirty_event = true;
                return Error.DesktopModeLockedOut;
            }
            if (!power.pd_desktop_ready) {
                self.current.desktop_lockout_reason = .no_pd_power;
                self.dirty_event = true;
                return Error.DesktopModeLockedOut;
            }
            if (thermal.desktop_amp_locked_out or thermal.state == .hot or thermal.state == .critical) {
                self.current.desktop_lockout_reason = .thermal_limit;
                self.dirty_event = true;
                return Error.DesktopModeLockedOut;
            }
        }
        if (self.backend) |be| {
            if (be.setAmpMode) |f| try f(be.ptr, mode);
        }
        self.current.amp_mode = mode;
        self.current.desktop_lockout_reason = .none;
        self.dirty_event = true;
    }

    /// Convenience unguarded call (still blocks desktop on 3.5mm SE).
    pub fn setAmpMode(self: *AudioService, mode: AmpMode) Error!void {
        if (mode == .desktop and self.current.route == .se_3_5mm) {
            self.current.desktop_lockout_reason = .se_headphone_connected;
            self.dirty_event = true;
            return Error.DesktopModeLockedOut;
        }
        if (self.backend) |be| {
            if (be.setAmpMode) |f| try f(be.ptr, mode);
        }
        self.current.amp_mode = mode;
        self.current.desktop_lockout_reason = .none;
        self.dirty_event = true;
    }

    pub fn setEq(self: *AudioService, preset: EqPreset, bands_db: [10]i8) Error!void {
        var clamped: [10]i8 = undefined;
        for (bands_db, 0..) |b, i| {
            clamped[i] = std.math.clamp(b, -12, 12);
        }
        if (self.backend) |be| {
            if (be.setEq) |f| try f(be.ptr, preset, clamped);
        }
        self.current.eq_preset = preset;
        self.current.eq_bands_db = clamped;
        self.dirty_event = true;
    }

    pub fn setCrossfeed(self: *AudioService, enabled: bool) Error!void {
        if (self.backend) |be| {
            if (be.setCrossfeed) |f| try f(be.ptr, enabled);
        }
        self.current.crossfeed_enabled = enabled;
        self.dirty_event = true;
    }

    pub fn setLoudnessNorm(self: *AudioService, enabled: bool) Error!void {
        if (self.backend) |be| {
            if (be.setLoudnessNorm) |f| try f(be.ptr, enabled);
        }
        self.current.loudness_norm_enabled = enabled;
        self.dirty_event = true;
    }

    pub fn setShuffle(self: *AudioService, enabled: bool) Error!void {
        if (self.backend) |be| {
            if (be.setShuffle) |f| try f(be.ptr, enabled);
        }
        self.current.shuffle = enabled;
        self.dirty_event = true;
    }

    pub fn setRepeat(self: *AudioService, mode: RepeatMode) Error!void {
        if (self.backend) |be| {
            if (be.setRepeat) |f| try f(be.ptr, mode);
        }
        self.current.repeat = mode;
        self.dirty_event = true;
    }

    /// Enforce live power/thermal safety lockouts (auto-downgrades desktop mode
    /// to portable if PD drops or thermal trip fires).
    pub fn enforceSafety(self: *AudioService, power: PowerStatus, thermal: ThermalStatus) bool {
        if (self.current.amp_mode != .desktop) return false;
        const reason: DesktopLockout = if (self.current.route == .se_3_5mm)
            .se_headphone_connected
        else if (!power.pd_desktop_ready)
            .no_pd_power
        else if (thermal.desktop_amp_locked_out or thermal.state == .hot or thermal.state == .critical)
            .thermal_limit
        else
            return false;

        if (self.backend) |be| {
            if (be.setAmpMode) |f| f(be.ptr, .portable) catch {};
        }
        self.current.amp_mode = .portable;
        self.current.desktop_lockout_reason = reason;
        self.dirty_event = true;
        return true;
    }

    pub fn poll(self: *AudioService) bool {
        var changed = self.dirty_event;
        self.dirty_event = false;
        if (self.backend) |be| {
            if (be.pollStatus) |poll_fn| {
                var next_st = self.current;
                if (poll_fn(be.ptr, &next_st)) {
                    const first = !self.has_sample;
                    self.has_sample = true;
                    if (first or !self.current.eql(&next_st)) {
                        self.current = next_st;
                        changed = true;
                    }
                }
            }
        }
        return changed;
    }
};

// ---------------------------------------------------------------------------
// Sync Service
// ---------------------------------------------------------------------------

pub const SyncState = enum(u8) {
    idle = 0,
    connecting = 1,
    syncing = 2,
    complete = 3,
    failed = 4,
};

pub const SyncStatus = struct {
    state: SyncState = .idle,
    progress_pct: u8 = 0,
    items_synced: u16 = 0,
    last_error_code: u16 = 0,

    pub fn eql(self: SyncStatus, other: SyncStatus) bool {
        return std.meta.eql(self, other);
    }
};

pub const SyncBackend = struct {
    ptr: *anyopaque,
    triggerSync: ?*const fn (ptr: *anyopaque) Error!void = null,
    cancelSync: ?*const fn (ptr: *anyopaque) Error!void = null,
    pollStatus: ?*const fn (ptr: *anyopaque, out: *SyncStatus) bool = null,
};

pub const SyncService = struct {
    current: SyncStatus = .{},
    backend: ?SyncBackend = null,
    dirty_event: bool = false,

    pub fn init(backend: ?SyncBackend) SyncService {
        return .{ .backend = backend };
    }

    pub fn status(self: *const SyncService) SyncStatus {
        return self.current;
    }

    pub fn triggerSync(self: *SyncService) Error!void {
        if (self.backend) |be| {
            if (be.triggerSync) |f| try f(be.ptr);
        }
        self.current.state = .syncing;
        self.current.progress_pct = 0;
        self.dirty_event = true;
    }

    pub fn cancelSync(self: *SyncService) Error!void {
        if (self.backend) |be| {
            if (be.cancelSync) |f| try f(be.ptr);
        }
        self.current.state = .idle;
        self.dirty_event = true;
    }

    pub fn poll(self: *SyncService) bool {
        var changed = self.dirty_event;
        self.dirty_event = false;
        if (self.backend) |be| {
            if (be.pollStatus) |poll_fn| {
                var next_st = self.current;
                if (poll_fn(be.ptr, &next_st) and !self.current.eql(next_st)) {
                    self.current = next_st;
                    changed = true;
                }
            }
        }
        return changed;
    }
};

// ---------------------------------------------------------------------------
// OTA Service
// ---------------------------------------------------------------------------

pub const OtaState = enum(u8) {
    idle = 0,
    checking = 1,
    available = 2,
    downloading = 3,
    verifying = 4,
    ready_to_reboot = 5,
    applying = 6,
    failed = 7,
};

pub const OtaStatus = struct {
    state: OtaState = .idle,
    progress_pct: u8 = 0,
    current_version: [16]u8 = @splat(0),
    current_version_len: u8 = 0,
    available_version: [16]u8 = @splat(0),
    available_version_len: u8 = 0,
    last_error_code: u16 = 0,

    pub fn currentVersion(self: *const OtaStatus) []const u8 {
        return self.current_version[0..self.current_version_len];
    }

    pub fn availableVersion(self: *const OtaStatus) []const u8 {
        return self.available_version[0..self.available_version_len];
    }

    pub fn setCurrentVersion(self: *OtaStatus, s: []const u8) void {
        const n: usize = @min(s.len, self.current_version.len);
        @memcpy(self.current_version[0..n], s[0..n]);
        self.current_version_len = @intCast(n);
    }

    pub fn setAvailableVersion(self: *OtaStatus, s: []const u8) void {
        const n: usize = @min(s.len, self.available_version.len);
        @memcpy(self.available_version[0..n], s[0..n]);
        self.available_version_len = @intCast(n);
    }

    pub fn eql(self: *const OtaStatus, other: *const OtaStatus) bool {
        return std.meta.eql(self.*, other.*);
    }
};

pub const OtaBackend = struct {
    ptr: *anyopaque,
    checkUpdate: ?*const fn (ptr: *anyopaque) Error!void = null,
    startUpdate: ?*const fn (ptr: *anyopaque) Error!void = null,
    applyAndReboot: ?*const fn (ptr: *anyopaque) Error!void = null,
    pollStatus: ?*const fn (ptr: *anyopaque, out: *OtaStatus) bool = null,
};

pub const OtaService = struct {
    current: OtaStatus = .{},
    backend: ?OtaBackend = null,
    dirty_event: bool = false,

    pub fn init(backend: ?OtaBackend) OtaService {
        var st = OtaStatus{};
        st.setCurrentVersion("0.1.0");
        return .{ .current = st, .backend = backend };
    }

    pub fn status(self: *const OtaService) OtaStatus {
        return self.current;
    }

    pub fn checkUpdate(self: *OtaService) Error!void {
        if (self.backend) |be| {
            if (be.checkUpdate) |f| try f(be.ptr);
        }
        self.current.state = .checking;
        self.dirty_event = true;
    }

    pub fn startUpdate(self: *OtaService) Error!void {
        if (self.backend) |be| {
            if (be.startUpdate) |f| try f(be.ptr);
        }
        self.current.state = .downloading;
        self.current.progress_pct = 0;
        self.dirty_event = true;
    }

    pub fn applyAndReboot(self: *OtaService) Error!void {
        if (self.backend) |be| {
            if (be.applyAndReboot) |f| try f(be.ptr);
        }
        self.current.state = .applying;
        self.dirty_event = true;
    }

    pub fn poll(self: *OtaService) bool {
        var changed = self.dirty_event;
        self.dirty_event = false;
        if (self.backend) |be| {
            if (be.pollStatus) |poll_fn| {
                var next_st = self.current;
                if (poll_fn(be.ptr, &next_st) and !self.current.eql(&next_st)) {
                    self.current = next_st;
                    changed = true;
                }
            }
        }
        return changed;
    }
};

// ---------------------------------------------------------------------------
// Unified Services Facade
// ---------------------------------------------------------------------------

pub const ServicesConfig = struct {
    power_backend: ?PowerBackend = null,
    thermal_backend: ?ThermalBackend = null,
    storage_backend: ?StorageBackend = null,
    audio_backend: ?AudioBackend = null,
    sync_backend: ?SyncBackend = null,
    ota_backend: ?OtaBackend = null,
    settings_backend: ?SettingsBackend = null,
};

pub const Services = struct {
    power: PowerService,
    thermal: ThermalService,
    storage: StorageService,
    audio: AudioService,
    sync: SyncService,
    ota: OtaService,
    settings: SettingsStore,

    pub fn init(cfg: ServicesConfig) Services {
        return .{
            .power = PowerService.init(cfg.power_backend),
            .thermal = ThermalService.init(cfg.thermal_backend),
            .storage = StorageService.init(cfg.storage_backend),
            .audio = AudioService.init(cfg.audio_backend),
            .sync = SyncService.init(cfg.sync_backend),
            .ota = OtaService.init(cfg.ota_backend),
            .settings = SettingsStore.init(cfg.settings_backend),
        };
    }

    /// Poll all service backends, enforce desktop amp power/thermal safety,
    /// and publish change events onto `bus`.
    pub fn pollAll(self: *Services, bus: *ServiceBus) u16 {
        var published: u16 = 0;

        if (self.power.poll()) {
            if (bus.publish(.{ .power_changed = self.power.status() })) published += 1;
        }
        if (self.thermal.poll()) {
            if (bus.publish(.{ .thermal_changed = self.thermal.status() })) published += 1;
        }
        if (self.storage.poll()) {
            if (bus.publish(.{ .storage_changed = self.storage.status() })) published += 1;
        }

        _ = self.audio.enforceSafety(self.power.status(), self.thermal.status());

        if (self.audio.poll()) {
            if (bus.publish(.{ .audio_changed = self.audio.status() })) published += 1;
        }
        if (self.sync.poll()) {
            if (bus.publish(.{ .sync_progress = self.sync.status() })) published += 1;
        }
        if (self.ota.poll()) {
            if (bus.publish(.{ .ota_changed = self.ota.status() })) published += 1;
        }
        return published;
    }
};

test "AudioService controls, clamping, and desktop amp safety lockouts" {
    var audio = os.AudioService.init(null);
    audio.current.queue_len = 3;
    audio.setTrackMeta("So What", "Miles Davis", "FLAC", 96000, 24, 562_000);
    try testing.expectEqualStrings("So What", audio.status().title());
    try testing.expectEqualStrings("Miles Davis", audio.status().artist());
    try testing.expectEqualStrings("FLAC", audio.status().codec());

    try audio.play();
    try testing.expect(audio.isMiniPlayerActive());
    try audio.seekMs(999_999);
    try testing.expectEqual(@as(u32, 562_000), audio.status().position_ms);

    try audio.next();
    try testing.expectEqual(@as(u16, 1), audio.status().queue_index);
    try audio.prev();
    try testing.expectEqual(@as(u16, 0), audio.status().queue_index);
    try audio.prev();
    try testing.expectEqual(@as(u16, 2), audio.status().queue_index);

    // 0.5 dB volume step clamping [-160, 0].
    try audio.setVolumeHalfDb(50);
    try testing.expectEqual(@as(i16, 0), audio.status().volume_half_db);
    try audio.setVolumeHalfDb(-300);
    try testing.expectEqual(@as(i16, -160), audio.status().volume_half_db);
    try audio.adjustVolumeHalfDb(10);
    try testing.expectEqual(@as(i16, -150), audio.status().volume_half_db);

    // 10-band EQ clamping [-12, +12].
    try audio.setEq(.custom, .{ 20, -20, 3, 0, -2, 1, 0, 4, 5, 6 });
    try testing.expectEqual(@as(i8, 12), audio.status().eq_bands_db[0]);
    try testing.expectEqual(@as(i8, -12), audio.status().eq_bands_db[1]);
    try audio.setCrossfeed(true);
    try audio.setLoudnessNorm(true);
    try testing.expect(audio.status().crossfeed_enabled);
    try testing.expect(audio.status().loudness_norm_enabled);

    // Desktop amp safety lockouts:
    const pd_ready = os.PowerStatus{ .pd_desktop_ready = true, .pd_negotiated_mv = 15000 };
    const no_pd = os.PowerStatus{ .pd_desktop_ready = false };
    const nominal = os.ThermalStatus.classify(320, 290, 330);
    const hot = os.ThermalStatus.classify(400, 350, 580);

    // 1. Blocked on 3.5mm SE even with PD & nominal thermal.
    try testing.expectError(os.Error.DesktopModeLockedOut, audio.setAmpModeGuarded(.desktop, pd_ready, nominal));
    try testing.expectEqual(os.DesktopLockout.se_headphone_connected, audio.status().desktop_lockout_reason);

    // 2. Switch to 4.4mm balanced, blocked without PD power.
    try audio.setOutputRoute(.bal_4_4mm);
    try testing.expectError(os.Error.DesktopModeLockedOut, audio.setAmpModeGuarded(.desktop, no_pd, nominal));
    try testing.expectEqual(os.DesktopLockout.no_pd_power, audio.status().desktop_lockout_reason);

    // 3. Blocked when thermal is hot.
    try testing.expectError(os.Error.DesktopModeLockedOut, audio.setAmpModeGuarded(.desktop, pd_ready, hot));
    try testing.expectEqual(os.DesktopLockout.thermal_limit, audio.status().desktop_lockout_reason);

    // 4. Allowed on 4.4mm balanced + PD ready + nominal thermal.
    try audio.setAmpModeGuarded(.desktop, pd_ready, nominal);
    try testing.expectEqual(os.AmpMode.desktop, audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.none, audio.status().desktop_lockout_reason);

    // 5. Live PD disconnect automatically drops desktop -> portable via enforceSafety!
    try testing.expect(audio.enforceSafety(no_pd, nominal));
    try testing.expectEqual(os.AmpMode.portable, audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.no_pd_power, audio.status().desktop_lockout_reason);

    // 6. Re-enable desktop, then switching route to 3.5mm SE forces portable immediately.
    try audio.setAmpModeGuarded(.desktop, pd_ready, nominal);
    try audio.setOutputRoute(.se_3_5mm);
    try testing.expectEqual(os.AmpMode.portable, audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.se_headphone_connected, audio.status().desktop_lockout_reason);
}

test "Services pollAll polls backends, enforces thermal desktop trip, and publishes bus events" {
    const MockHW = struct {
        power: os.PowerStatus = .{ .battery_pct = 92, .pd_desktop_ready = true },
        thermal: os.ThermalStatus = os.ThermalStatus.classify(340, 310, 350),
        storage: os.StorageStatus = .{ .sd_mounted = true, .sd_total_mb = 65536, .sd_free_mb = 42000 },

        fn pollPower(raw: *anyopaque, out: *os.PowerStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            out.* = self.power;
            return true;
        }
        fn pollThermal(raw: *anyopaque, out: *os.ThermalStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            out.* = self.thermal;
            return true;
        }
        fn pollStorage(raw: *anyopaque, out: *os.StorageStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            out.* = self.storage;
            return true;
        }
    };

    var hw = MockHW{};
    var services = os.Services.init(.{
        .power_backend = .{ .ptr = @ptrCast(&hw), .poll = MockHW.pollPower },
        .thermal_backend = .{ .ptr = @ptrCast(&hw), .poll = MockHW.pollThermal },
        .storage_backend = .{ .ptr = @ptrCast(&hw), .poll = MockHW.pollStorage },
    });
    var bus = os.ServiceBus.init();

    // First poll observes power, thermal, and storage updates.
    const n1 = services.pollAll(&bus);
    try testing.expectEqual(@as(u16, 3), n1);
    _ = bus.drain();

    // Enable desktop amp on 4.4mm BAL while cool & PD ready.
    try services.audio.setOutputRoute(.bal_4_4mm);
    try services.audio.setAmpModeGuarded(.desktop, services.power.status(), services.thermal.status());
    _ = services.pollAll(&bus);
    _ = bus.drain();

    // Amp overheats -> pollAll automatically trips desktop mode back to portable & emits thermal + audio events!
    hw.thermal = os.ThermalStatus.classify(420, 360, 600);
    const n2 = services.pollAll(&bus);
    try testing.expectEqual(@as(u16, 2), n2);
    try testing.expectEqual(os.AmpMode.portable, services.audio.status().amp_mode);
    try testing.expectEqual(os.DesktopLockout.thermal_limit, services.audio.status().desktop_lockout_reason);
    try testing.expect(!services.thermal.isDesktopAmpAllowed());

    // Sync & OTA state transitions.
    try services.sync.triggerSync();
    try testing.expectEqual(os.SyncState.syncing, services.sync.status().state);
    try services.sync.cancelSync();
    try testing.expectEqual(os.SyncState.idle, services.sync.status().state);

    try services.ota.checkUpdate();
    try testing.expectEqual(os.OtaState.checking, services.ota.status().state);
    try services.ota.startUpdate();
    try testing.expectEqual(os.OtaState.downloading, services.ota.status().state);
    try services.ota.applyAndReboot();
    try testing.expectEqual(os.OtaState.applying, services.ota.status().state);
}

test "AudioBackend vtable delegation and Power/Storage control hooks" {
    const AudioMock = struct {
        plays: u32 = 0,
        pauses: u32 = 0,
        last_vol: i16 = 0,
        last_route: os.OutputRoute = .se_3_5mm,
        last_amp: os.AmpMode = .portable,
        polls: u32 = 0,

        fn play(raw: *anyopaque) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.plays += 1;
        }
        fn pause(raw: *anyopaque) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.pauses += 1;
        }
        fn setVol(raw: *anyopaque, v: i16) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.last_vol = v;
        }
        fn setRoute(raw: *anyopaque, r: os.OutputRoute) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.last_route = r;
        }
        fn setAmp(raw: *anyopaque, m: os.AmpMode) os.Error!void {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.last_amp = m;
        }
        fn poll(raw: *anyopaque, out: *os.AudioStatus) bool {
            const self: *@This() = @ptrCast(@alignCast(raw));
            self.polls += 1;
            out.position_ms = self.polls * 1000;
            return true;
        }
    };

    var mock = AudioMock{};
    var audio = os.AudioService.init(.{
        .ptr = @ptrCast(&mock),
        .play = AudioMock.play,
        .pause = AudioMock.pause,
        .setVolumeHalfDb = AudioMock.setVol,
        .setOutputRoute = AudioMock.setRoute,
        .setAmpMode = AudioMock.setAmp,
        .pollStatus = AudioMock.poll,
    });

    try audio.play();
    try audio.pause();
    try audio.setVolumeHalfDb(-25);
    try audio.setOutputRoute(.bal_4_4mm);
    try audio.setAmpMode(.desktop);
    try testing.expect(audio.poll());

    try testing.expectEqual(@as(u32, 1), mock.plays);
    try testing.expectEqual(@as(u32, 1), mock.pauses);
    try testing.expectEqual(@as(i16, -25), mock.last_vol);
    try testing.expectEqual(os.OutputRoute.bal_4_4mm, mock.last_route);
    try testing.expectEqual(os.AmpMode.desktop, mock.last_amp);
    try testing.expectEqual(@as(u32, 1000), audio.status().position_ms);

    // Power & Storage control methods clamp and update state cleanly.
    var pwr = os.PowerService.init(null);
    try pwr.setChargeLimitPct(20);
    try testing.expectEqual(@as(u8, 50), pwr.charge_limit_pct);
    try pwr.requestSleep();
    try testing.expect(pwr.sleep_requested);

    var stor = os.StorageService.init(null);
    try stor.remountSd();
    try stor.setUsbMsc(true);
    try testing.expect(stor.status().sd_mounted);
    try testing.expect(stor.status().usb_msc_active);
}

const testing = std.testing;
const os = @import("fw_os.zig");
