//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pluggable freestanding service traits (vtable interfaces) decoupling the UI
//! shell from platform filesystems, book engines, audio pipelines, Wi-Fi/OPDS,
//! OTA, and system power/security services.

const std = @import("std");
const canvas_mod = @import("canvas.zig");

pub const ThemeMode = canvas_mod.ThemeMode;

pub const BookFormat = enum(u8) {
    epub,
    pdf,
    cbz,
    rabook,
    unknown,

    pub fn badge(self: BookFormat) []const u8 {
        return switch (self) {
            .epub => "EPUB",
            .pdf => "PDF",
            .cbz => "CBZ",
            .rabook => "RAB",
            .unknown => "FILE",
        };
    }

    pub fn color(self: BookFormat) canvas_mod.Color {
        return switch (self) {
            .epub => .accent_blue,
            .pdf => .accent_red,
            .cbz => .accent_purple,
            .rabook => .accent_teal,
            .unknown => .paper_muted,
        };
    }
};

pub const RefreshMode = enum(u8) {
    fast,
    balanced,
    quality,

    pub fn label(self: RefreshMode) []const u8 {
        return switch (self) {
            .fast => "Fast",
            .balanced => "Balanced",
            .quality => "Quality",
        };
    }

    pub fn next(self: RefreshMode) RefreshMode {
        return switch (self) {
            .fast => .balanced,
            .balanced => .quality,
            .quality => .fast,
        };
    }
};

pub const SleepTimeout = enum(u8) {
    min_1,
    min_5,
    min_15,
    never,

    pub fn label(self: SleepTimeout) []const u8 {
        return switch (self) {
            .min_1 => "1 min",
            .min_5 => "5 min",
            .min_15 => "15 min",
            .never => "Never",
        };
    }

    pub fn next(self: SleepTimeout) SleepTimeout {
        return switch (self) {
            .min_1 => .min_5,
            .min_5 => .min_15,
            .min_15 => .never,
            .never => .min_1,
        };
    }
};

pub const SystemInfo = struct {
    hour: u8 = 9,
    minute: u8 = 41,
    battery_pct: u8 = 84,
    charging: bool = false,
    wifi_bars: u8 = 3,
    wifi_connected: bool = true,
    brightness_pct: u8 = 65,
    theme: ThemeMode = .light,
    refresh_mode: RefreshMode = .balanced,
    sleep_timeout: SleepTimeout = .min_5,
    passcode_enabled: bool = true,
    locked: bool = false,
    firmware_version: []const u8 = "0.9.0",
};

pub const SystemService = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        getInfo: *const fn (ptr: *anyopaque) SystemInfo,
        setBrightness: *const fn (ptr: *anyopaque, pct: u8) void,
        setTheme: *const fn (ptr: *anyopaque, theme: ThemeMode) void,
        setRefreshMode: *const fn (ptr: *anyopaque, mode: RefreshMode) void,
        setSleepTimeout: *const fn (ptr: *anyopaque, timeout: SleepTimeout) void,
        setPasscodeEnabled: *const fn (ptr: *anyopaque, enabled: bool) void,
        verifyPasscode: *const fn (ptr: *anyopaque, pin: []const u8) bool,
        setLocked: *const fn (ptr: *anyopaque, locked: bool) void,
    };

    pub fn getInfo(self: SystemService) SystemInfo {
        return self.vtable.getInfo(self.ptr);
    }
    pub fn setBrightness(self: SystemService, pct: u8) void {
        self.vtable.setBrightness(self.ptr, pct);
    }
    pub fn setTheme(self: SystemService, theme: ThemeMode) void {
        self.vtable.setTheme(self.ptr, theme);
    }
    pub fn setRefreshMode(self: SystemService, mode: RefreshMode) void {
        self.vtable.setRefreshMode(self.ptr, mode);
    }
    pub fn setSleepTimeout(self: SystemService, timeout: SleepTimeout) void {
        self.vtable.setSleepTimeout(self.ptr, timeout);
    }
    pub fn setPasscodeEnabled(self: SystemService, enabled: bool) void {
        self.vtable.setPasscodeEnabled(self.ptr, enabled);
    }
    pub fn verifyPasscode(self: SystemService, pin: []const u8) bool {
        return self.vtable.verifyPasscode(self.ptr, pin);
    }
    pub fn setLocked(self: SystemService, locked: bool) void {
        self.vtable.setLocked(self.ptr, locked);
    }
};

pub const FsEntry = struct {
    name: []const u8,
    path: []const u8,
    is_dir: bool,
    size_kb: u32,
    book_format: BookFormat = .unknown,
    is_audio: bool = false,
};

pub const StorageStats = struct {
    used_mb: u32 = 0,
    total_mb: u32 = 1024,
};

pub const FsService = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        currentPath: *const fn (ptr: *anyopaque) []const u8,
        entryCount: *const fn (ptr: *anyopaque) usize,
        getEntry: *const fn (ptr: *anyopaque, index: usize) ?FsEntry,
        enterDir: *const fn (ptr: *anyopaque, name: []const u8) bool,
        goParent: *const fn (ptr: *anyopaque) bool,
        storageStats: *const fn (ptr: *anyopaque) StorageStats,
    };

    pub fn currentPath(self: FsService) []const u8 {
        return self.vtable.currentPath(self.ptr);
    }
    pub fn entryCount(self: FsService) usize {
        return self.vtable.entryCount(self.ptr);
    }
    pub fn getEntry(self: FsService, index: usize) ?FsEntry {
        return self.vtable.getEntry(self.ptr, index);
    }
    pub fn enterDir(self: FsService, name: []const u8) bool {
        return self.vtable.enterDir(self.ptr, name);
    }
    pub fn goParent(self: FsService) bool {
        return self.vtable.goParent(self.ptr);
    }
    pub fn storageStats(self: FsService) StorageStats {
        return self.vtable.storageStats(self.ptr);
    }
};

pub const BookMeta = struct {
    id: u16,
    title: []const u8,
    author: []const u8,
    format: BookFormat,
    page_cur: u16,
    page_total: u16,
    progress_pct: u8,
    favorite: bool,
    recent_rank: u16,
};

pub const LibraryService = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        bookCount: *const fn (ptr: *anyopaque) usize,
        getBook: *const fn (ptr: *anyopaque, index: usize) ?BookMeta,
        lastOpenedBookId: *const fn (ptr: *anyopaque) ?u16,
        toggleFavorite: *const fn (ptr: *anyopaque, book_id: u16) bool,
        markOpened: *const fn (ptr: *anyopaque, book_id: u16) void,
    };

    pub fn bookCount(self: LibraryService) usize {
        return self.vtable.bookCount(self.ptr);
    }
    pub fn getBook(self: LibraryService, index: usize) ?BookMeta {
        return self.vtable.getBook(self.ptr, index);
    }
    pub fn lastOpenedBookId(self: LibraryService) ?u16 {
        return self.vtable.lastOpenedBookId(self.ptr);
    }
    pub fn toggleFavorite(self: LibraryService, book_id: u16) bool {
        return self.vtable.toggleFavorite(self.ptr, book_id);
    }
    pub fn markOpened(self: LibraryService, book_id: u16) void {
        self.vtable.markOpened(self.ptr, book_id);
    }
};

pub const TocEntry = struct {
    title: []const u8,
    page: u16,
    depth: u8,
};

pub const SearchHit = struct {
    page: u16,
    snippet: []const u8,
};

pub const Highlight = struct {
    id: u16,
    page: u16,
    excerpt: []const u8,
    color_idx: u8,
};

pub const DictEntry = struct {
    word: []const u8,
    phonetic: []const u8,
    definition: []const u8,
};

pub const BookPageView = struct {
    book_id: u16,
    title: []const u8,
    author: []const u8,
    chapter: []const u8,
    format: BookFormat,
    page_cur: u16,
    page_total: u16,
    zoom_pct: u16,
    body: []const u8,
    featured_word: []const u8,
};

pub const BookService = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        openBook: *const fn (ptr: *anyopaque, book_id: u16) bool,
        openPath: *const fn (ptr: *anyopaque, path: []const u8) bool,
        currentPage: *const fn (ptr: *anyopaque) ?BookPageView,
        nextPage: *const fn (ptr: *anyopaque) bool,
        prevPage: *const fn (ptr: *anyopaque) bool,
        jumpToPage: *const fn (ptr: *anyopaque, page: u16) bool,
        setZoom: *const fn (ptr: *anyopaque, zoom_pct: u16) u16,
        tocCount: *const fn (ptr: *anyopaque) usize,
        getToc: *const fn (ptr: *anyopaque, index: usize) ?TocEntry,
        search: *const fn (ptr: *anyopaque, query: []const u8, out: []SearchHit) usize,
        highlightCount: *const fn (ptr: *anyopaque) usize,
        getHighlight: *const fn (ptr: *anyopaque, index: usize) ?Highlight,
        addHighlight: *const fn (ptr: *anyopaque, page: u16, excerpt: []const u8, color_idx: u8) bool,
        removeHighlight: *const fn (ptr: *anyopaque, id: u16) bool,
        lookupWord: *const fn (ptr: *anyopaque, word: []const u8) ?DictEntry,
    };

    pub fn openBook(self: BookService, book_id: u16) bool {
        return self.vtable.openBook(self.ptr, book_id);
    }
    pub fn openPath(self: BookService, path: []const u8) bool {
        return self.vtable.openPath(self.ptr, path);
    }
    pub fn currentPage(self: BookService) ?BookPageView {
        return self.vtable.currentPage(self.ptr);
    }
    pub fn nextPage(self: BookService) bool {
        return self.vtable.nextPage(self.ptr);
    }
    pub fn prevPage(self: BookService) bool {
        return self.vtable.prevPage(self.ptr);
    }
    pub fn jumpToPage(self: BookService, page: u16) bool {
        return self.vtable.jumpToPage(self.ptr, page);
    }
    pub fn setZoom(self: BookService, zoom_pct: u16) u16 {
        return self.vtable.setZoom(self.ptr, zoom_pct);
    }
    pub fn tocCount(self: BookService) usize {
        return self.vtable.tocCount(self.ptr);
    }
    pub fn getToc(self: BookService, index: usize) ?TocEntry {
        return self.vtable.getToc(self.ptr, index);
    }
    pub fn search(self: BookService, query: []const u8, out: []SearchHit) usize {
        return self.vtable.search(self.ptr, query, out);
    }
    pub fn highlightCount(self: BookService) usize {
        return self.vtable.highlightCount(self.ptr);
    }
    pub fn getHighlight(self: BookService, index: usize) ?Highlight {
        return self.vtable.getHighlight(self.ptr, index);
    }
    pub fn addHighlight(self: BookService, page: u16, excerpt: []const u8, color_idx: u8) bool {
        return self.vtable.addHighlight(self.ptr, page, excerpt, color_idx);
    }
    pub fn removeHighlight(self: BookService, id: u16) bool {
        return self.vtable.removeHighlight(self.ptr, id);
    }
    pub fn lookupWord(self: BookService, word: []const u8) ?DictEntry {
        return self.vtable.lookupWord(self.ptr, word);
    }
};

pub const PlaybackState = enum(u8) {
    stopped,
    playing,
    paused,

    pub fn label(self: PlaybackState) []const u8 {
        return switch (self) {
            .stopped => "STOP",
            .playing => "PLAY",
            .paused => "PAUSE",
        };
    }
};

pub const RepeatMode = enum(u8) {
    off,
    one,
    all,

    pub fn label(self: RepeatMode) []const u8 {
        return switch (self) {
            .off => "OFF",
            .one => "ONE",
            .all => "ALL",
        };
    }

    pub fn next(self: RepeatMode) RepeatMode {
        return switch (self) {
            .off => .all,
            .all => .one,
            .one => .off,
        };
    }
};

pub const ReplayGainMode = enum(u8) {
    off,
    track,
    album,

    pub fn label(self: ReplayGainMode) []const u8 {
        return switch (self) {
            .off => "Off",
            .track => "Track",
            .album => "Album",
        };
    }

    pub fn next(self: ReplayGainMode) ReplayGainMode {
        return switch (self) {
            .off => .track,
            .track => .album,
            .album => .off,
        };
    }
};

pub const EqPreset = enum(u8) {
    flat,
    bass,
    vocal,
    classical,
    rock,

    pub fn label(self: EqPreset) []const u8 {
        return switch (self) {
            .flat => "Flat",
            .bass => "Bass",
            .vocal => "Vocal",
            .classical => "Classic",
            .rock => "Rock",
        };
    }

    pub fn next(self: EqPreset) EqPreset {
        return switch (self) {
            .flat => .bass,
            .bass => .vocal,
            .vocal => .classical,
            .classical => .rock,
            .rock => .flat,
        };
    }

    pub fn bands(self: EqPreset) [10]i8 {
        return switch (self) {
            .flat => .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
            .bass => .{ 6, 5, 4, 2, 0, -1, 0, 1, 2, 2 },
            .vocal => .{ -2, -1, 1, 3, 5, 4, 2, 1, 0, -1 },
            .classical => .{ 3, 2, 1, 0, -1, 0, 1, 2, 3, 4 },
            .rock => .{ 4, 3, 1, -1, -2, 0, 2, 4, 5, 4 },
        };
    }
};

pub const eq_band_labels = [10][]const u8{
    "31", "62", "125", "250", "500", "1k", "2k", "4k", "8k", "16k",
};

pub const TrackMeta = struct {
    id: u16,
    title: []const u8,
    artist: []const u8,
    album: []const u8,
    codec: []const u8,
    bitrate_kbps: u16,
    sample_rate_hz: u32,
    duration_sec: u16,
};

pub const AudioStatus = struct {
    state: PlaybackState,
    track: TrackMeta,
    position_sec: u16,
    volume_pct: u8,
    shuffle: bool,
    repeat: RepeatMode,
    replay_gain: ReplayGainMode,
    preamp_db: i8,
    eq_bands: [10]i8,
    eq_preset: EqPreset,
    queue_index: u16,
};

pub const AudioService = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        status: *const fn (ptr: *anyopaque) AudioStatus,
        playPause: *const fn (ptr: *anyopaque) void,
        nextTrack: *const fn (ptr: *anyopaque) void,
        prevTrack: *const fn (ptr: *anyopaque) void,
        seekDelta: *const fn (ptr: *anyopaque, delta_sec: i16) void,
        setVolume: *const fn (ptr: *anyopaque, volume_pct: u8) void,
        toggleShuffle: *const fn (ptr: *anyopaque) void,
        cycleRepeat: *const fn (ptr: *anyopaque) void,
        queueCount: *const fn (ptr: *anyopaque) usize,
        getQueueTrack: *const fn (ptr: *anyopaque, index: usize) ?TrackMeta,
        playQueueIndex: *const fn (ptr: *anyopaque, index: usize) bool,
        playPath: *const fn (ptr: *anyopaque, path: []const u8) bool,
        artistCount: *const fn (ptr: *anyopaque) usize,
        getArtist: *const fn (ptr: *anyopaque, index: usize) ?[]const u8,
        albumCount: *const fn (ptr: *anyopaque, artist_idx: usize) usize,
        getAlbum: *const fn (ptr: *anyopaque, artist_idx: usize, album_idx: usize) ?[]const u8,
        albumTrackCount: *const fn (ptr: *anyopaque, artist_idx: usize, album_idx: usize) usize,
        getAlbumTrack: *const fn (ptr: *anyopaque, artist_idx: usize, album_idx: usize, track_idx: usize) ?TrackMeta,
        playTrackId: *const fn (ptr: *anyopaque, track_id: u16) bool,
        setEqBand: *const fn (ptr: *anyopaque, band: usize, db: i8) void,
        applyEqPreset: *const fn (ptr: *anyopaque, preset: EqPreset) void,
        cycleReplayGain: *const fn (ptr: *anyopaque) void,
        adjustPreamp: *const fn (ptr: *anyopaque, delta_db: i8) void,
    };

    pub fn status(self: AudioService) AudioStatus {
        return self.vtable.status(self.ptr);
    }
    pub fn playPause(self: AudioService) void {
        self.vtable.playPause(self.ptr);
    }
    pub fn nextTrack(self: AudioService) void {
        self.vtable.nextTrack(self.ptr);
    }
    pub fn prevTrack(self: AudioService) void {
        self.vtable.prevTrack(self.ptr);
    }
    pub fn seekDelta(self: AudioService, delta_sec: i16) void {
        self.vtable.seekDelta(self.ptr, delta_sec);
    }
    pub fn setVolume(self: AudioService, volume_pct: u8) void {
        self.vtable.setVolume(self.ptr, volume_pct);
    }
    pub fn toggleShuffle(self: AudioService) void {
        self.vtable.toggleShuffle(self.ptr);
    }
    pub fn cycleRepeat(self: AudioService) void {
        self.vtable.cycleRepeat(self.ptr);
    }
    pub fn queueCount(self: AudioService) usize {
        return self.vtable.queueCount(self.ptr);
    }
    pub fn getQueueTrack(self: AudioService, index: usize) ?TrackMeta {
        return self.vtable.getQueueTrack(self.ptr, index);
    }
    pub fn playQueueIndex(self: AudioService, index: usize) bool {
        return self.vtable.playQueueIndex(self.ptr, index);
    }
    pub fn playPath(self: AudioService, path: []const u8) bool {
        return self.vtable.playPath(self.ptr, path);
    }
    pub fn artistCount(self: AudioService) usize {
        return self.vtable.artistCount(self.ptr);
    }
    pub fn getArtist(self: AudioService, index: usize) ?[]const u8 {
        return self.vtable.getArtist(self.ptr, index);
    }
    pub fn albumCount(self: AudioService, artist_idx: usize) usize {
        return self.vtable.albumCount(self.ptr, artist_idx);
    }
    pub fn getAlbum(self: AudioService, artist_idx: usize, album_idx: usize) ?[]const u8 {
        return self.vtable.getAlbum(self.ptr, artist_idx, album_idx);
    }
    pub fn albumTrackCount(self: AudioService, artist_idx: usize, album_idx: usize) usize {
        return self.vtable.albumTrackCount(self.ptr, artist_idx, album_idx);
    }
    pub fn getAlbumTrack(self: AudioService, artist_idx: usize, album_idx: usize, track_idx: usize) ?TrackMeta {
        return self.vtable.getAlbumTrack(self.ptr, artist_idx, album_idx, track_idx);
    }
    pub fn playTrackId(self: AudioService, track_id: u16) bool {
        return self.vtable.playTrackId(self.ptr, track_id);
    }
    pub fn setEqBand(self: AudioService, band: usize, db: i8) void {
        self.vtable.setEqBand(self.ptr, band, db);
    }
    pub fn applyEqPreset(self: AudioService, preset: EqPreset) void {
        self.vtable.applyEqPreset(self.ptr, preset);
    }
    pub fn cycleReplayGain(self: AudioService) void {
        self.vtable.cycleReplayGain(self.ptr);
    }
    pub fn adjustPreamp(self: AudioService, delta_db: i8) void {
        self.vtable.adjustPreamp(self.ptr, delta_db);
    }
};

pub const WifiNetwork = struct {
    ssid: []const u8,
    rssi_bars: u8,
    secured: bool,
    connected: bool,
};

pub const OpdsBook = struct {
    id: u16,
    title: []const u8,
    author: []const u8,
    format: BookFormat,
    size_kb: u32,
    downloaded: bool,
};

pub const SyncStatus = struct {
    wifi_ip: []const u8,
    connected_ssid: []const u8,
    scanning: bool,
    sync_in_progress: bool,
    sync_progress_pct: u8,
    last_message: []const u8,
};

pub const SyncService = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        status: *const fn (ptr: *anyopaque) SyncStatus,
        scanWifi: *const fn (ptr: *anyopaque) void,
        wifiCount: *const fn (ptr: *anyopaque) usize,
        getWifi: *const fn (ptr: *anyopaque, index: usize) ?WifiNetwork,
        connectWifi: *const fn (ptr: *anyopaque, index: usize) bool,
        disconnectWifi: *const fn (ptr: *anyopaque) void,
        opdsCount: *const fn (ptr: *anyopaque) usize,
        getOpds: *const fn (ptr: *anyopaque, index: usize) ?OpdsBook,
        refreshOpds: *const fn (ptr: *anyopaque) void,
        downloadOpds: *const fn (ptr: *anyopaque, index: usize) bool,
    };

    pub fn status(self: SyncService) SyncStatus {
        return self.vtable.status(self.ptr);
    }
    pub fn scanWifi(self: SyncService) void {
        self.vtable.scanWifi(self.ptr);
    }
    pub fn wifiCount(self: SyncService) usize {
        return self.vtable.wifiCount(self.ptr);
    }
    pub fn getWifi(self: SyncService, index: usize) ?WifiNetwork {
        return self.vtable.getWifi(self.ptr, index);
    }
    pub fn connectWifi(self: SyncService, index: usize) bool {
        return self.vtable.connectWifi(self.ptr, index);
    }
    pub fn disconnectWifi(self: SyncService) void {
        self.vtable.disconnectWifi(self.ptr);
    }
    pub fn opdsCount(self: SyncService) usize {
        return self.vtable.opdsCount(self.ptr);
    }
    pub fn getOpds(self: SyncService, index: usize) ?OpdsBook {
        return self.vtable.getOpds(self.ptr, index);
    }
    pub fn refreshOpds(self: SyncService) void {
        self.vtable.refreshOpds(self.ptr);
    }
    pub fn downloadOpds(self: SyncService, index: usize) bool {
        return self.vtable.downloadOpds(self.ptr, index);
    }
};

pub const OtaChannel = enum(u8) {
    stable,
    beta,

    pub fn label(self: OtaChannel) []const u8 {
        return switch (self) {
            .stable => "Stable",
            .beta => "Beta",
        };
    }
};

pub const OtaState = enum(u8) {
    idle,
    checking,
    up_to_date,
    available,
    downloading,
    verifying,
    ready_to_reboot,
    failed,

    pub fn label(self: OtaState) []const u8 {
        return switch (self) {
            .idle => "Idle",
            .checking => "Checking...",
            .up_to_date => "Up to Date",
            .available => "Update Ready",
            .downloading => "Downloading",
            .verifying => "Verifying Sig",
            .ready_to_reboot => "Ready to Reboot",
            .failed => "Error",
        };
    }
};

pub const OtaStatus = struct {
    current_version: []const u8,
    channel: OtaChannel,
    state: OtaState,
    available_version: []const u8,
    size_kb: u32,
    sha256_prefix: []const u8,
    release_notes: []const u8,
    progress_pct: u8,
};

pub const OtaService = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        status: *const fn (ptr: *anyopaque) OtaStatus,
        toggleChannel: *const fn (ptr: *anyopaque) void,
        checkUpdate: *const fn (ptr: *anyopaque) void,
        startDownload: *const fn (ptr: *anyopaque) void,
        verifyPackage: *const fn (ptr: *anyopaque) void,
        applyUpdate: *const fn (ptr: *anyopaque) bool,
    };

    pub fn status(self: OtaService) OtaStatus {
        return self.vtable.status(self.ptr);
    }
    pub fn toggleChannel(self: OtaService) void {
        self.vtable.toggleChannel(self.ptr);
    }
    pub fn checkUpdate(self: OtaService) void {
        self.vtable.checkUpdate(self.ptr);
    }
    pub fn startDownload(self: OtaService) void {
        self.vtable.startDownload(self.ptr);
    }
    pub fn verifyPackage(self: OtaService) void {
        self.vtable.verifyPackage(self.ptr);
    }
    pub fn applyUpdate(self: OtaService) bool {
        return self.vtable.applyUpdate(self.ptr);
    }
};

pub const ServiceBundle = struct {
    system: ?SystemService = null,
    fs: ?FsService = null,
    library: ?LibraryService = null,
    book: ?BookService = null,
    audio: ?AudioService = null,
    sync: ?SyncService = null,
    ota: ?OtaService = null,
};

// --- tests ---

test "service enums cycle deterministically and expose labels" {
    try std.testing.expectEqualStrings("EPUB", BookFormat.epub.badge());
    try std.testing.expectEqualStrings("RAB", BookFormat.rabook.badge());
    try std.testing.expectEqual(RefreshMode.balanced, RefreshMode.fast.next());
    try std.testing.expectEqual(RepeatMode.all, RepeatMode.off.next());
    try std.testing.expectEqual(ReplayGainMode.track, ReplayGainMode.off.next());
    try std.testing.expectEqual(@as(i8, 6), EqPreset.bass.bands()[0]);
    try std.testing.expectEqual(@as(usize, 10), eq_band_labels.len);
}
