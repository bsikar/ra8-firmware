//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap deterministic in-memory mock platform implementing all fw_shell
//! service traits for freestanding demos, host previews, and integration tests.

const std = @import("std");
const services = @import("services.zig");

const SystemInfo = services.SystemInfo;
const ThemeMode = services.ThemeMode;
const RefreshMode = services.RefreshMode;
const SleepTimeout = services.SleepTimeout;
const FsEntry = services.FsEntry;
const StorageStats = services.StorageStats;
const BookMeta = services.BookMeta;
const BookFormat = services.BookFormat;
const BookPageView = services.BookPageView;
const TocEntry = services.TocEntry;
const SearchHit = services.SearchHit;
const Highlight = services.Highlight;
const DictEntry = services.DictEntry;
const TrackMeta = services.TrackMeta;
const AudioStatus = services.AudioStatus;
const EqPreset = services.EqPreset;
const WifiNetwork = services.WifiNetwork;
const OpdsBook = services.OpdsBook;
const SyncStatus = services.SyncStatus;
const OtaStatus = services.OtaStatus;

const DirId = enum(u8) { root, books, audio };

const StoredBook = struct {
    meta: BookMeta,
    chapters: [4][]const u8,
    pages: [4][]const u8,
    featured_words: [4][]const u8,
    toc: [4]TocEntry,
};

const StoredHighlight = struct {
    id: u16 = 0,
    book_id: u16 = 0,
    page: u16 = 1,
    excerpt_buf: [48]u8 = @splat(0),
    excerpt_len: usize = 0,
    color_idx: u8 = 0,
};

pub const MockPlatform = struct {
    sys: SystemInfo = .{},
    pin: [4]u8 = "2468".*,

    // Filesystem state.
    dir: DirId = .root,

    // Library & active book state.
    books: [5]StoredBook = defaultBooks(),
    last_book_id: u16 = 1,
    active_book_idx: usize = 0,
    active_page_idx: usize = 0, // 0..3 mapping to book.page_cur
    zoom_pct: u16 = 100,
    highlights: [16]StoredHighlight = defaultHighlights(),
    highlight_len: usize = 1,
    next_highlight_id: u16 = 2,

    // Audio state.
    tracks: [4]TrackMeta = defaultTracks(),
    audio_state: services.PlaybackState = .playing,
    queue_index: usize = 0,
    position_sec: u16 = 92,
    volume_pct: u8 = 70,
    shuffle: bool = false,
    repeat: services.RepeatMode = .all,
    replay_gain: services.ReplayGainMode = .track,
    preamp_db: i8 = 0,
    eq_bands: [10]i8 = EqPreset.flat.bands(),
    eq_preset: EqPreset = .flat,

    // Sync / Wi-Fi / OPDS state.
    wifi_nets: [3]WifiNetwork = .{
        .{ .ssid = "Lab-5G", .rssi_bars = 4, .secured = true, .connected = true },
        .{ .ssid = "Library-Guest", .rssi_bars = 3, .secured = false, .connected = false },
        .{ .ssid = "Studio-Mesh", .rssi_bars = 2, .secured = true, .connected = false },
    },
    opds_books: [3]OpdsBook = .{
        .{ .id = 101, .title = "Meditations", .author = "Marcus Aurelius", .format = .epub, .size_kb = 420, .downloaded = true },
        .{ .id = 102, .title = "Cortex-M85 Guide", .author = "Arm Ltd", .format = .pdf, .size_kb = 2480, .downloaded = false },
        .{ .id = 103, .title = "Embedded Zig", .author = "RA8 Project", .format = .rabook, .size_kb = 680, .downloaded = false },
    },
    wifi_ip: []const u8 = "10.0.42.18",
    connected_ssid: []const u8 = "Lab-5G",
    sync_progress_pct: u8 = 100,
    sync_msg: []const u8 = "OPDS catalog synced",

    // OTA state.
    ota_channel: services.OtaChannel = .stable,
    ota_state: services.OtaState = .idle,
    ota_progress_pct: u8 = 0,

    pub fn init() MockPlatform {
        return .{};
    }

    pub fn bundle(self: *MockPlatform) services.ServiceBundle {
        return .{
            .system = self.systemService(),
            .fs = self.fsService(),
            .library = self.libraryService(),
            .book = self.bookService(),
            .audio = self.audioService(),
            .sync = self.syncService(),
            .ota = self.otaService(),
        };
    }

    pub fn systemService(self: *MockPlatform) services.SystemService {
        return .{ .ptr = self, .vtable = &sys_vtable };
    }
    pub fn fsService(self: *MockPlatform) services.FsService {
        return .{ .ptr = self, .vtable = &fs_vtable };
    }
    pub fn libraryService(self: *MockPlatform) services.LibraryService {
        return .{ .ptr = self, .vtable = &lib_vtable };
    }
    pub fn bookService(self: *MockPlatform) services.BookService {
        return .{ .ptr = self, .vtable = &book_vtable };
    }
    pub fn audioService(self: *MockPlatform) services.AudioService {
        return .{ .ptr = self, .vtable = &audio_vtable };
    }
    pub fn syncService(self: *MockPlatform) services.SyncService {
        return .{ .ptr = self, .vtable = &sync_vtable };
    }
    pub fn otaService(self: *MockPlatform) services.OtaService {
        return .{ .ptr = self, .vtable = &ota_vtable };
    }

    // --- SystemService impl ---
    const sys_vtable = services.SystemService.VTable{
        .getInfo = sysGetInfo,
        .setBrightness = sysSetBrightness,
        .setTheme = sysSetTheme,
        .setRefreshMode = sysSetRefreshMode,
        .setSleepTimeout = sysSetSleepTimeout,
        .setPasscodeEnabled = sysSetPasscodeEnabled,
        .verifyPasscode = sysVerifyPasscode,
        .setLocked = sysSetLocked,
    };

    fn selfFrom(ptr: *anyopaque) *MockPlatform {
        return @ptrCast(@alignCast(ptr));
    }

    fn sysGetInfo(ptr: *anyopaque) SystemInfo {
        return selfFrom(ptr).sys;
    }
    fn sysSetBrightness(ptr: *anyopaque, pct: u8) void {
        selfFrom(ptr).sys.brightness_pct = @min(pct, 100);
    }
    fn sysSetTheme(ptr: *anyopaque, theme: ThemeMode) void {
        selfFrom(ptr).sys.theme = theme;
    }
    fn sysSetRefreshMode(ptr: *anyopaque, mode: RefreshMode) void {
        selfFrom(ptr).sys.refresh_mode = mode;
    }
    fn sysSetSleepTimeout(ptr: *anyopaque, timeout: SleepTimeout) void {
        selfFrom(ptr).sys.sleep_timeout = timeout;
    }
    fn sysSetPasscodeEnabled(ptr: *anyopaque, enabled: bool) void {
        selfFrom(ptr).sys.passcode_enabled = enabled;
    }
    fn sysVerifyPasscode(ptr: *anyopaque, pin: []const u8) bool {
        return std.mem.eql(u8, &selfFrom(ptr).pin, pin);
    }
    fn sysSetLocked(ptr: *anyopaque, locked: bool) void {
        selfFrom(ptr).sys.locked = locked;
    }

    // --- FsService impl ---
    const fs_vtable = services.FsService.VTable{
        .currentPath = fsCurrentPath,
        .entryCount = fsEntryCount,
        .getEntry = fsGetEntry,
        .enterDir = fsEnterDir,
        .goParent = fsGoParent,
        .storageStats = fsStorageStats,
    };

    const root_entries = [_]FsEntry{
        .{ .name = "books", .path = "/books", .is_dir = true, .size_kb = 0 },
        .{ .name = "audio", .path = "/audio", .is_dir = true, .size_kb = 0 },
        .{ .name = "zig_handbook.rabook", .path = "/zig_handbook.rabook", .is_dir = false, .size_kb = 680, .book_format = .rabook },
    };
    const book_entries = [_]FsEntry{
        .{ .name = "dune.epub", .path = "/books/dune.epub", .is_dir = false, .size_kb = 1240, .book_format = .epub },
        .{ .name = "armv8m.pdf", .path = "/books/armv8m.pdf", .is_dir = false, .size_kb = 3820, .book_format = .pdf },
        .{ .name = "starlight.cbz", .path = "/books/starlight.cbz", .is_dir = false, .size_kb = 6400, .book_format = .cbz },
        .{ .name = "zig_handbook.rabook", .path = "/books/zig_handbook.rabook", .is_dir = false, .size_kb = 680, .book_format = .rabook },
    };
    const audio_entries = [_]FsEntry{
        .{ .name = "nocturne.flac", .path = "/audio/nocturne.flac", .is_dir = false, .size_kb = 28400, .is_audio = true },
        .{ .name = "clair_de_lune.flac", .path = "/audio/clair_de_lune.flac", .is_dir = false, .size_kb = 24100, .is_audio = true },
        .{ .name = "midnight_rain.mp3", .path = "/audio/midnight_rain.mp3", .is_dir = false, .size_kb = 6400, .is_audio = true },
    };

    fn fsEntriesFor(dir: DirId) []const FsEntry {
        return switch (dir) {
            .root => &root_entries,
            .books => &book_entries,
            .audio => &audio_entries,
        };
    }

    fn fsCurrentPath(ptr: *anyopaque) []const u8 {
        return switch (selfFrom(ptr).dir) {
            .root => "/",
            .books => "/books",
            .audio => "/audio",
        };
    }
    fn fsEntryCount(ptr: *anyopaque) usize {
        return fsEntriesFor(selfFrom(ptr).dir).len;
    }
    fn fsGetEntry(ptr: *anyopaque, index: usize) ?FsEntry {
        const list = fsEntriesFor(selfFrom(ptr).dir);
        if (index >= list.len) return null;
        return list[index];
    }
    fn fsEnterDir(ptr: *anyopaque, name: []const u8) bool {
        const self = selfFrom(ptr);
        if (self.dir == .root) {
            if (std.mem.eql(u8, name, "books")) {
                self.dir = .books;
                return true;
            }
            if (std.mem.eql(u8, name, "audio")) {
                self.dir = .audio;
                return true;
            }
        }
        return false;
    }
    fn fsGoParent(ptr: *anyopaque) bool {
        const self = selfFrom(ptr);
        if (self.dir == .root) return false;
        self.dir = .root;
        return true;
    }
    fn fsStorageStats(_: *anyopaque) StorageStats {
        return .{ .used_mb = 384, .total_mb = 2048 };
    }

    // --- LibraryService impl ---
    const lib_vtable = services.LibraryService.VTable{
        .bookCount = libBookCount,
        .getBook = libGetBook,
        .lastOpenedBookId = libLastOpened,
        .toggleFavorite = libToggleFavorite,
        .markOpened = libMarkOpened,
    };

    fn libBookCount(ptr: *anyopaque) usize {
        return selfFrom(ptr).books.len;
    }
    fn libGetBook(ptr: *anyopaque, index: usize) ?BookMeta {
        const self = selfFrom(ptr);
        if (index >= self.books.len) return null;
        return self.books[index].meta;
    }
    fn libLastOpened(ptr: *anyopaque) ?u16 {
        return selfFrom(ptr).last_book_id;
    }
    fn libToggleFavorite(ptr: *anyopaque, book_id: u16) bool {
        const self = selfFrom(ptr);
        for (&self.books) |*b| {
            if (b.meta.id == book_id) {
                b.meta.favorite = !b.meta.favorite;
                return true;
            }
        }
        return false;
    }
    fn libMarkOpened(ptr: *anyopaque, book_id: u16) void {
        const self = selfFrom(ptr);
        self.last_book_id = book_id;
    }

    // --- BookService impl ---
    const book_vtable = services.BookService.VTable{
        .openBook = bkOpenBook,
        .openPath = bkOpenPath,
        .currentPage = bkCurrentPage,
        .nextPage = bkNextPage,
        .prevPage = bkPrevPage,
        .jumpToPage = bkJumpToPage,
        .setZoom = bkSetZoom,
        .tocCount = bkTocCount,
        .getToc = bkGetToc,
        .search = bkSearch,
        .highlightCount = bkHighlightCount,
        .getHighlight = bkGetHighlight,
        .addHighlight = bkAddHighlight,
        .removeHighlight = bkRemoveHighlight,
        .lookupWord = bkLookupWord,
    };

    fn bkOpenBook(ptr: *anyopaque, book_id: u16) bool {
        const self = selfFrom(ptr);
        for (self.books, 0..) |b, idx| {
            if (b.meta.id == book_id) {
                self.active_book_idx = idx;
                self.active_page_idx = 0;
                self.last_book_id = book_id;
                return true;
            }
        }
        return false;
    }

    fn bkOpenPath(ptr: *anyopaque, path: []const u8) bool {
        if (std.mem.endsWith(u8, path, ".epub")) return bkOpenBook(ptr, 1);
        if (std.mem.endsWith(u8, path, ".pdf")) return bkOpenBook(ptr, 2);
        if (std.mem.endsWith(u8, path, ".cbz")) return bkOpenBook(ptr, 3);
        if (std.mem.endsWith(u8, path, ".rabook")) return bkOpenBook(ptr, 4);
        return false;
    }

    fn bkCurrentPage(ptr: *anyopaque) ?BookPageView {
        const self = selfFrom(ptr);
        const b = &self.books[self.active_book_idx];
        const pi = self.active_page_idx % 4;
        return .{
            .book_id = b.meta.id,
            .title = b.meta.title,
            .author = b.meta.author,
            .chapter = b.chapters[pi],
            .format = b.meta.format,
            .page_cur = @intCast(pi + 1),
            .page_total = 4,
            .zoom_pct = self.zoom_pct,
            .body = b.pages[pi],
            .featured_word = b.featured_words[pi],
        };
    }

    fn bkNextPage(ptr: *anyopaque) bool {
        const self = selfFrom(ptr);
        if (self.active_page_idx + 1 < 4) {
            self.active_page_idx += 1;
            return true;
        }
        return false;
    }

    fn bkPrevPage(ptr: *anyopaque) bool {
        const self = selfFrom(ptr);
        if (self.active_page_idx > 0) {
            self.active_page_idx -= 1;
            return true;
        }
        return false;
    }

    fn bkJumpToPage(ptr: *anyopaque, page: u16) bool {
        const self = selfFrom(ptr);
        if (page == 0 or page > 4) return false;
        self.active_page_idx = page - 1;
        return true;
    }

    fn bkSetZoom(ptr: *anyopaque, zoom_pct: u16) u16 {
        const self = selfFrom(ptr);
        self.zoom_pct = std.math.clamp(zoom_pct, 80, 200);
        return self.zoom_pct;
    }

    fn bkTocCount(ptr: *anyopaque) usize {
        return selfFrom(ptr).books[selfFrom(ptr).active_book_idx].toc.len;
    }

    fn bkGetToc(ptr: *anyopaque, index: usize) ?TocEntry {
        const self = selfFrom(ptr);
        const toc = &self.books[self.active_book_idx].toc;
        if (index >= toc.len) return null;
        return toc[index];
    }

    fn bkSearch(ptr: *anyopaque, query: []const u8, out: []SearchHit) usize {
        if (query.len == 0 or out.len == 0) return 0;
        const self = selfFrom(ptr);
        const b = &self.books[self.active_book_idx];
        var found: usize = 0;
        for (b.pages, 0..) |pg, idx| {
            if (found >= out.len) break;
            if (containsIgnoreCase(pg, query)) {
                out[found] = .{
                    .page = @intCast(idx + 1),
                    .snippet = pg[0..@min(pg.len, 32)],
                };
                found += 1;
            }
        }
        return found;
    }

    fn bkHighlightCount(ptr: *anyopaque) usize {
        const self = selfFrom(ptr);
        const bid = self.books[self.active_book_idx].meta.id;
        var n: usize = 0;
        for (self.highlights[0..self.highlight_len]) |hl| {
            if (hl.book_id == bid) n += 1;
        }
        return n;
    }

    fn bkGetHighlight(ptr: *anyopaque, index: usize) ?Highlight {
        const self = selfFrom(ptr);
        const bid = self.books[self.active_book_idx].meta.id;
        var seen: usize = 0;
        for (self.highlights[0..self.highlight_len]) |*hl| {
            if (hl.book_id == bid) {
                if (seen == index) {
                    return .{
                        .id = hl.id,
                        .page = hl.page,
                        .excerpt = hl.excerpt_buf[0..hl.excerpt_len],
                        .color_idx = hl.color_idx,
                    };
                }
                seen += 1;
            }
        }
        return null;
    }

    fn bkAddHighlight(ptr: *anyopaque, page: u16, excerpt: []const u8, color_idx: u8) bool {
        const self = selfFrom(ptr);
        if (self.highlight_len >= self.highlights.len) return false;
        var item = StoredHighlight{
            .id = self.next_highlight_id,
            .book_id = self.books[self.active_book_idx].meta.id,
            .page = page,
            .color_idx = color_idx,
        };
        const take = @min(excerpt.len, item.excerpt_buf.len);
        @memcpy(item.excerpt_buf[0..take], excerpt[0..take]);
        item.excerpt_len = take;
        self.highlights[self.highlight_len] = item;
        self.highlight_len += 1;
        self.next_highlight_id += 1;
        return true;
    }

    fn bkRemoveHighlight(ptr: *anyopaque, id: u16) bool {
        const self = selfFrom(ptr);
        var i: usize = 0;
        while (i < self.highlight_len) : (i += 1) {
            if (self.highlights[i].id == id) {
                var j = i;
                while (j + 1 < self.highlight_len) : (j += 1) {
                    self.highlights[j] = self.highlights[j + 1];
                }
                self.highlight_len -= 1;
                return true;
            }
        }
        return false;
    }

    fn bkLookupWord(_: *anyopaque, word: []const u8) ?DictEntry {
        const dict = [_]DictEntry{
            .{ .word = "melange", .phonetic = "may-lahnzh", .definition = "A mixture or medley; in Arrakis lore, the precious spice extending awareness." },
            .{ .word = "thumb", .phonetic = "thuhm", .definition = "Compact 16/32-bit Arm instruction encoding optimized for microcontroller code density." },
            .{ .word = "panel", .phonetic = "pan-uhl", .definition = "An individual framed illustration inside a sequential comic or manga page." },
            .{ .word = "comptime", .phonetic = "komp-tahym", .definition = "Compile-time evaluation in Zig enabling zero-overhead generic types and tables." },
            .{ .word = "epaper", .phonetic = "ee-pay-per", .definition = "Reflective electrophoretic display retaining imagery with near-zero static power." },
        };
        for (dict) |entry| {
            if (std.ascii.eqlIgnoreCase(entry.word, word)) return entry;
        }
        return .{ .word = word, .phonetic = "n/a", .definition = "Glossary entry for the highlighted term in the active passage." };
    }

    // --- AudioService impl ---
    const audio_vtable = services.AudioService.VTable{
        .status = audStatus,
        .playPause = audPlayPause,
        .nextTrack = audNextTrack,
        .prevTrack = audPrevTrack,
        .seekDelta = audSeekDelta,
        .setVolume = audSetVolume,
        .toggleShuffle = audToggleShuffle,
        .cycleRepeat = audCycleRepeat,
        .queueCount = audQueueCount,
        .getQueueTrack = audGetQueueTrack,
        .playQueueIndex = audPlayQueueIndex,
        .playPath = audPlayPath,
        .artistCount = audArtistCount,
        .getArtist = audGetArtist,
        .albumCount = audAlbumCount,
        .getAlbum = audGetAlbum,
        .albumTrackCount = audAlbumTrackCount,
        .getAlbumTrack = audAlbumTrack,
        .playTrackId = audPlayTrackId,
        .setEqBand = audSetEqBand,
        .applyEqPreset = audApplyEqPreset,
        .cycleReplayGain = audCycleReplayGain,
        .adjustPreamp = audAdjustPreamp,
    };

    fn audStatus(ptr: *anyopaque) AudioStatus {
        const self = selfFrom(ptr);
        return .{
            .state = self.audio_state,
            .track = self.tracks[self.queue_index],
            .position_sec = self.position_sec,
            .volume_pct = self.volume_pct,
            .shuffle = self.shuffle,
            .repeat = self.repeat,
            .replay_gain = self.replay_gain,
            .preamp_db = self.preamp_db,
            .eq_bands = self.eq_bands,
            .eq_preset = self.eq_preset,
            .queue_index = @intCast(self.queue_index),
        };
    }
    fn audPlayPause(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.audio_state = if (self.audio_state == .playing) .paused else .playing;
    }
    fn audNextTrack(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.queue_index = (self.queue_index + 1) % self.tracks.len;
        self.position_sec = 0;
    }
    fn audPrevTrack(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.queue_index = (self.queue_index + self.tracks.len - 1) % self.tracks.len;
        self.position_sec = 0;
    }
    fn audSeekDelta(ptr: *anyopaque, delta_sec: i16) void {
        const self = selfFrom(ptr);
        const dur: i32 = self.tracks[self.queue_index].duration_sec;
        const next: i32 = std.math.clamp(@as(i32, self.position_sec) + delta_sec, 0, dur);
        self.position_sec = @intCast(next);
    }
    fn audSetVolume(ptr: *anyopaque, vol: u8) void {
        selfFrom(ptr).volume_pct = @min(vol, 100);
    }
    fn audToggleShuffle(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.shuffle = !self.shuffle;
    }
    fn audCycleRepeat(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.repeat = self.repeat.next();
    }
    fn audQueueCount(ptr: *anyopaque) usize {
        return selfFrom(ptr).tracks.len;
    }
    fn audGetQueueTrack(ptr: *anyopaque, index: usize) ?TrackMeta {
        const self = selfFrom(ptr);
        if (index >= self.tracks.len) return null;
        return self.tracks[index];
    }
    fn audPlayQueueIndex(ptr: *anyopaque, index: usize) bool {
        const self = selfFrom(ptr);
        if (index >= self.tracks.len) return false;
        self.queue_index = index;
        self.position_sec = 0;
        self.audio_state = .playing;
        return true;
    }
    fn audPlayPath(ptr: *anyopaque, path: []const u8) bool {
        if (std.mem.indexOf(u8, path, "clair") != null) return audPlayQueueIndex(ptr, 1);
        if (std.mem.indexOf(u8, path, "midnight") != null) return audPlayQueueIndex(ptr, 2);
        return audPlayQueueIndex(ptr, 0);
    }
    fn audArtistCount(_: *anyopaque) usize {
        return 2;
    }
    fn audGetArtist(_: *anyopaque, index: usize) ?[]const u8 {
        return switch (index) {
            0 => "Clara Vance",
            1 => "Solaris Ensemble",
            else => null,
        };
    }
    fn audAlbumCount(_: *anyopaque, artist_idx: usize) usize {
        return if (artist_idx < 2) 1 else 0;
    }
    fn audGetAlbum(_: *anyopaque, artist_idx: usize, album_idx: usize) ?[]const u8 {
        if (album_idx != 0) return null;
        return switch (artist_idx) {
            0 => "Evening Piano",
            1 => "Orbital Drift",
            else => null,
        };
    }
    fn audAlbumTrackCount(_: *anyopaque, artist_idx: usize, album_idx: usize) usize {
        return if (artist_idx < 2 and album_idx == 0) 2 else 0;
    }
    fn audAlbumTrack(ptr: *anyopaque, artist_idx: usize, album_idx: usize, track_idx: usize) ?TrackMeta {
        if (artist_idx >= 2 or album_idx != 0 or track_idx >= 2) return null;
        return selfFrom(ptr).tracks[artist_idx * 2 + track_idx];
    }
    fn audPlayTrackId(ptr: *anyopaque, track_id: u16) bool {
        const self = selfFrom(ptr);
        for (self.tracks, 0..) |tr, idx| {
            if (tr.id == track_id) return audPlayQueueIndex(ptr, idx);
        }
        return false;
    }
    fn audSetEqBand(ptr: *anyopaque, band: usize, db: i8) void {
        const self = selfFrom(ptr);
        if (band < 10) self.eq_bands[band] = std.math.clamp(db, -12, 12);
    }
    fn audApplyEqPreset(ptr: *anyopaque, preset: EqPreset) void {
        const self = selfFrom(ptr);
        self.eq_preset = preset;
        self.eq_bands = preset.bands();
    }
    fn audCycleReplayGain(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.replay_gain = self.replay_gain.next();
    }
    fn audAdjustPreamp(ptr: *anyopaque, delta_db: i8) void {
        const self = selfFrom(ptr);
        self.preamp_db = std.math.clamp(self.preamp_db + delta_db, -6, 6);
    }

    // --- SyncService impl ---
    const sync_vtable = services.SyncService.VTable{
        .status = syncStatus,
        .scanWifi = syncScanWifi,
        .wifiCount = syncWifiCount,
        .getWifi = syncGetWifi,
        .connectWifi = syncConnectWifi,
        .disconnectWifi = syncDisconnectWifi,
        .opdsCount = syncOpdsCount,
        .getOpds = syncGetOpds,
        .refreshOpds = syncRefreshOpds,
        .downloadOpds = syncDownloadOpds,
    };

    fn syncStatus(ptr: *anyopaque) SyncStatus {
        const self = selfFrom(ptr);
        return .{
            .wifi_ip = self.wifi_ip,
            .connected_ssid = self.connected_ssid,
            .scanning = false,
            .sync_in_progress = false,
            .sync_progress_pct = self.sync_progress_pct,
            .last_message = self.sync_msg,
        };
    }
    fn syncScanWifi(ptr: *anyopaque) void {
        selfFrom(ptr).sync_msg = "Scan complete: 3 APs";
    }
    fn syncWifiCount(ptr: *anyopaque) usize {
        return selfFrom(ptr).wifi_nets.len;
    }
    fn syncGetWifi(ptr: *anyopaque, index: usize) ?WifiNetwork {
        const self = selfFrom(ptr);
        if (index >= self.wifi_nets.len) return null;
        return self.wifi_nets[index];
    }
    fn syncConnectWifi(ptr: *anyopaque, index: usize) bool {
        const self = selfFrom(ptr);
        if (index >= self.wifi_nets.len) return false;
        for (&self.wifi_nets) |*n| n.connected = false;
        self.wifi_nets[index].connected = true;
        self.connected_ssid = self.wifi_nets[index].ssid;
        self.wifi_ip = "10.0.42.19";
        self.sys.wifi_connected = true;
        self.sys.wifi_bars = self.wifi_nets[index].rssi_bars;
        self.sync_msg = "Connected to Wi-Fi";
        return true;
    }
    fn syncDisconnectWifi(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        for (&self.wifi_nets) |*n| n.connected = false;
        self.connected_ssid = "Disconnected";
        self.wifi_ip = "0.0.0.0";
        self.sys.wifi_connected = false;
        self.sys.wifi_bars = 0;
        self.sync_msg = "Wi-Fi disconnected";
    }
    fn syncOpdsCount(ptr: *anyopaque) usize {
        return selfFrom(ptr).opds_books.len;
    }
    fn syncGetOpds(ptr: *anyopaque, index: usize) ?OpdsBook {
        const self = selfFrom(ptr);
        if (index >= self.opds_books.len) return null;
        return self.opds_books[index];
    }
    fn syncRefreshOpds(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.sync_progress_pct = 100;
        self.sync_msg = "OPDS feed refreshed";
    }
    fn syncDownloadOpds(ptr: *anyopaque, index: usize) bool {
        const self = selfFrom(ptr);
        if (index >= self.opds_books.len) return false;
        self.opds_books[index].downloaded = true;
        self.sync_progress_pct = 100;
        self.sync_msg = "Book saved to shelf";
        return true;
    }

    // --- OtaService impl ---
    const ota_vtable = services.OtaService.VTable{
        .status = otaStatus,
        .toggleChannel = otaToggleChannel,
        .checkUpdate = otaCheckUpdate,
        .startDownload = otaStartDownload,
        .verifyPackage = otaVerifyPackage,
        .applyUpdate = otaApplyUpdate,
    };

    fn otaStatus(ptr: *anyopaque) OtaStatus {
        const self = selfFrom(ptr);
        return .{
            .current_version = self.sys.firmware_version,
            .channel = self.ota_channel,
            .state = self.ota_state,
            .available_version = if (self.ota_channel == .stable) "1.0.0" else "1.1.0-beta.2",
            .size_kb = 1420,
            .sha256_prefix = "a4f89c2e1b70",
            .release_notes = "Adds portable fw_shell UI, faster e-ink partial refresh, and 10-band FLAC EQ.",
            .progress_pct = self.ota_progress_pct,
        };
    }
    fn otaToggleChannel(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.ota_channel = if (self.ota_channel == .stable) .beta else .stable;
    }
    fn otaCheckUpdate(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.ota_state = .available;
        self.ota_progress_pct = 0;
    }
    fn otaStartDownload(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.ota_state = .downloading;
        self.ota_progress_pct = 65;
    }
    fn otaVerifyPackage(ptr: *anyopaque) void {
        const self = selfFrom(ptr);
        self.ota_state = .ready_to_reboot;
        self.ota_progress_pct = 100;
    }
    fn otaApplyUpdate(ptr: *anyopaque) bool {
        const self = selfFrom(ptr);
        return self.ota_state == .ready_to_reboot;
    }
};

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn defaultHighlights() [16]StoredHighlight {
    var arr: [16]StoredHighlight = @splat(.{});
    const text = "The desert wind carries spice across the dunes";
    arr[0] = .{
        .id = 1,
        .book_id = 1,
        .page = 1,
        .excerpt_len = text.len,
        .color_idx = 0,
    };
    @memcpy(arr[0].excerpt_buf[0..text.len], text);
    return arr;
}

fn defaultTracks() [4]TrackMeta {
    return .{
        .{ .id = 1, .title = "Nocturne in E-Flat", .artist = "Clara Vance", .album = "Evening Piano", .codec = "FLAC", .bitrate_kbps = 960, .sample_rate_hz = 48000, .duration_sec = 248 },
        .{ .id = 2, .title = "Clair de Lune", .artist = "Clara Vance", .album = "Evening Piano", .codec = "FLAC", .bitrate_kbps = 890, .sample_rate_hz = 48000, .duration_sec = 302 },
        .{ .id = 3, .title = "Midnight Rain", .artist = "Solaris Ensemble", .album = "Orbital Drift", .codec = "MP3", .bitrate_kbps = 320, .sample_rate_hz = 44100, .duration_sec = 215 },
        .{ .id = 4, .title = "Solar Drift", .artist = "Solaris Ensemble", .album = "Orbital Drift", .codec = "FLAC", .bitrate_kbps = 1024, .sample_rate_hz = 96000, .duration_sec = 276 },
    };
}

fn defaultBooks() [5]StoredBook {
    return .{
        .{
            .meta = .{ .id = 1, .title = "Dune Chronicles", .author = "Frank Herbert", .format = .epub, .page_cur = 1, .page_total = 4, .progress_pct = 34, .favorite = true, .recent_rank = 1 },
            .chapters = .{ "Ch.1 Arrakis Dawn", "Ch.2 The Spice Route", "Ch.3 Sietch Tabr", "Ch.4 Sandstorm" },
            .pages = .{
                "The desert wind carries melange across the high ridges of Arrakis before sunrise. Quiet footsteps cross the stone courtyard as the water sellers gather.",
                "Spice harvesters hover above the golden basin while spotters scan the horizon for rhythmic tremors beneath the sand.",
                "Inside Sietch Tabr, cool recycled air hums through basalt corridors lit by soft amber glowglobes.",
                "A coriolis storm rises along the shield wall, testing every seal and instrument on the outpost.",
            },
            .featured_words = .{ "melange", "epaper", "melange", "epaper" },
            .toc = .{
                .{ .title = "1. Arrakis Dawn", .page = 1, .depth = 0 },
                .{ .title = "2. The Spice Route", .page = 2, .depth = 0 },
                .{ .title = "2.1 Sietch Tabr", .page = 3, .depth = 1 },
                .{ .title = "3. Sandstorm", .page = 4, .depth = 0 },
            },
        },
        .{
            .meta = .{ .id = 2, .title = "ARMv8-M Architecture", .author = "Arm Technical", .format = .pdf, .page_cur = 1, .page_total = 4, .progress_pct = 20, .favorite = false, .recent_rank = 2 },
            .chapters = .{ "Sec 1. Thumb ISA", "Sec 2. TrustZone", "Sec 3. MPU Regions", "Sec 4. Helium MVE" },
            .pages = .{
                "Cortex-M85 executes the Thumb instruction set with deterministic interrupt latency and stack limit checking.",
                "Security Attribution Units partition flash and SRAM cleanly between secure boot and non-secure firmware.",
                "Memory Protection Unit regions isolate user apps with execute-never and read-only guard bands.",
                "Helium MVE vector lanes accelerate audio EQ biquads and dithering loops without external DSPs.",
            },
            .featured_words = .{ "thumb", "thumb", "thumb", "thumb" },
            .toc = .{
                .{ .title = "Thumb ISA Overview", .page = 1, .depth = 0 },
                .{ .title = "TrustZone Isolation", .page = 2, .depth = 0 },
                .{ .title = "MPU Regions", .page = 3, .depth = 1 },
                .{ .title = "Helium MVE", .page = 4, .depth = 0 },
            },
        },
        .{
            .meta = .{ .id = 3, .title = "Starlight Manga Vol.1", .author = "K. Takahashi", .format = .cbz, .page_cur = 1, .page_total = 4, .progress_pct = 12, .favorite = true, .recent_rank = 3 },
            .chapters = .{ "Ep.1 Sky Harbor", "Ep.2 Cloud Dock", "Ep.3 Lantern Train", "Ep.4 Orbit Gate" },
            .pages = .{
                "Panel 1: An airship slips above the coastal fog as brass beacons blink along the pier.",
                "Panel 2: Mechanics tune twin propellers while gulls wheel past the iron gantry.",
                "Panel 3: The night express glides across a viaduct of warm paper lanterns.",
                "Panel 4: Stars reflect across the glass dome of the upper observatory.",
            },
            .featured_words = .{ "panel", "panel", "panel", "panel" },
            .toc = .{
                .{ .title = "Ep.1 Sky Harbor", .page = 1, .depth = 0 },
                .{ .title = "Ep.2 Cloud Dock", .page = 2, .depth = 0 },
                .{ .title = "Ep.3 Lantern Train", .page = 3, .depth = 0 },
                .{ .title = "Ep.4 Orbit Gate", .page = 4, .depth = 0 },
            },
        },
        .{
            .meta = .{ .id = 4, .title = "Zig Systems Handbook", .author = "B. Sikarskie", .format = .rabook, .page_cur = 1, .page_total = 4, .progress_pct = 62, .favorite = true, .recent_rank = 4 },
            .chapters = .{ "1. Zero-Heap UI", "2. Comptime Fonts", "3. VTable Traits", "4. Golden PPMs" },
            .pages = .{
                "Freestanding firmware shells avoid dynamic allocation by placing every screen state in static storage and rendering to caller-owned canvases.",
                "Comptime glyph tables keep bitmap fonts in read-only flash with zero runtime initialization overhead.",
                "Service traits decouple UI navigation from board peripherals so host tests and Cortex-M85 share identical code.",
                "Deterministic PPM snapshots guarantee visual regressions are caught before code ever reaches silicon.",
            },
            .featured_words = .{ "comptime", "comptime", "epaper", "comptime" },
            .toc = .{
                .{ .title = "1. Zero-Heap UI", .page = 1, .depth = 0 },
                .{ .title = "2. Comptime Fonts", .page = 2, .depth = 0 },
                .{ .title = "3. VTable Traits", .page = 3, .depth = 0 },
                .{ .title = "4. Golden PPMs", .page = 4, .depth = 0 },
            },
        },
        .{
            .meta = .{ .id = 5, .title = "The Odyssey", .author = "Homer", .format = .epub, .page_cur = 1, .page_total = 4, .progress_pct = 5, .favorite = false, .recent_rank = 5 },
            .chapters = .{ "Book I", "Book II", "Book III", "Book IV" },
            .pages = .{
                "Sing in me, Muse, and through me tell the story of that man skilled in all ways of contending.",
                "When early rosy-fingered dawn appeared, the assembly gathered beside the harbor.",
                "Black ships cut through the wine-dark sea toward sandy Pylos under steady winds.",
                "Within the halls of Sparta, travelers spoke of distant shores and quiet harbors.",
            },
            .featured_words = .{ "epaper", "epaper", "epaper", "epaper" },
            .toc = .{
                .{ .title = "Book I", .page = 1, .depth = 0 },
                .{ .title = "Book II", .page = 2, .depth = 0 },
                .{ .title = "Book III", .page = 3, .depth = 0 },
                .{ .title = "Book IV", .page = 4, .depth = 0 },
            },
        },
    };
}

test "mock platform serves all traits deterministically with zero heap" {
    var mock = MockPlatform.init();
    const b = mock.bundle();

    try std.testing.expect(b.system.?.verifyPasscode("2468"));
    try std.testing.expect(!b.system.?.verifyPasscode("0000"));
    try std.testing.expectEqual(@as(usize, 5), b.library.?.bookCount());
    try std.testing.expect(b.fs.?.enterDir("books"));
    try std.testing.expectEqualStrings("/books", b.fs.?.currentPath());
    try std.testing.expect(b.fs.?.goParent());

    var hits: [4]SearchHit = undefined;
    try std.testing.expect(b.book.?.search("melange", &hits) >= 1);
    try std.testing.expect(b.book.?.lookupWord("melange") != null);

    b.audio.?.applyEqPreset(.bass);
    try std.testing.expectEqual(@as(i8, 6), b.audio.?.status().eq_bands[0]);

    b.ota.?.checkUpdate();
    b.ota.?.startDownload();
    b.ota.?.verifyPackage();
    try std.testing.expectEqual(services.OtaState.ready_to_reboot, b.ota.?.status().state);
}

test "inline shell mock containsIgnoreCase handles empty, oversized, and mixed case" {
    try std.testing.expect(!containsIgnoreCase("Dune", ""));
    try std.testing.expect(!containsIgnoreCase("Dune", "Dune Messiah"));
    try std.testing.expect(containsIgnoreCase("The Desert Wind", "DESERT"));
    try std.testing.expect(!containsIgnoreCase("The Desert Wind", "ocean"));
}
