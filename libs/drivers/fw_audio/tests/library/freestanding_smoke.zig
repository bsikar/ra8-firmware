//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 compile smoke entry instantiating every public
//! generic and algorithm in `libs/drivers/fw_audio/src/library/` to guarantee zero
//! OS, heap, or libc dependencies on `thumb-freestanding-eabihf`.

const lib = @import("library");

var g_ram: lib.RamStorage(2048, 512) = .{};
var g_catalog: lib.Catalog(8) = .{};
var g_cue: lib.CueSheet = .{};
var g_playlist: lib.Playlist(8) = .{};
var g_queue: lib.PlayQueue(8) = .{};
var g_thumb_cache: lib.ThumbCacheIndex(4) = .{};
var g_chapters: lib.ChapterList(8) = .{};
var g_bookmarks: lib.BookmarkStore(8) = .{};
var g_sleep: lib.SleepTimer = .{};
var g_wsola: lib.WsolaScaler = .{};

pub export fn ra8_fw_audio_library_freestanding_smoke(
    buf_ptr: [*]const u8,
    buf_len: usize,
    pcm_ptr: [*]i16,
    pcm_len: usize,
) u32 {
    const data = buf_ptr[0..buf_len];
    var meta: lib.TrackMeta = .{};
    lib.extractMetadata(data, &meta) catch {};

    g_catalog.initInPlace(g_ram.storage()) catch {};
    _ = g_catalog.mount() catch {};
    _ = g_catalog.upsertFromMeta("/a.flac", 1, 100, &meta) catch 0;
    const view = g_catalog.sortedView(.artist);

    g_cue.parse(data) catch {};
    g_playlist.parse(data) catch {};
    g_queue.enqueue(.{ .track_id = 1, .path_hash = lib.fnv1a64("/a.flac"), .duration_ms = 1000 }) catch {};
    g_queue.setShuffle(true, 42);
    _ = g_queue.next();

    const plan = lib.cover_art.planDecode(data, .{}) catch null;
    if (plan) |p| {
        _ = g_thumb_cache.putOrEvict(.{
            .art_key = lib.cover_art.computeArtKey("a", "b", 1),
            .width = p.thumb_w,
            .height = p.thumb_h,
        }, 1);
    }

    g_chapters.parseMp4Chpl(data, 60_000) catch {};
    g_bookmarks.setAutoResume(1, 5000, 0, 1500, 10) catch {};
    g_sleep.armCountdown(10_000, 2000, 5000);
    _ = g_sleep.tick(1000, false);

    g_wsola.initInPlace(16_000, 1) catch {};
    g_wsola.setSpeedMilli(1500) catch {};
    const pcm = pcm_ptr[0..pcm_len];
    _ = g_wsola.pushInput(pcm);
    const out_frames = g_wsola.pullOutput(pcm);

    return @intCast(view.len + out_frames);
}
