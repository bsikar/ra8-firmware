//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public umbrella for `fw_audio` deterministic music library, CUE/playlist,
//! cover-art pipeline, and audiobook/WSOLA modules (`RA8FW-1695..1701`).
//! Pure freestanding zero-heap Zig with zero C interop.

const std = @import("std");

pub const metadata = @import("metadata.zig");
pub const catalog = @import("catalog.zig");
pub const cue = @import("cue.zig");
pub const playlist = @import("playlist.zig");
pub const cover_art = @import("cover_art.zig");
pub const audiobook = @import("audiobook.zig");

// Top-level re-exports for ergonomic imports.
pub const FixedStr = metadata.FixedStr;
pub const TagFormat = metadata.TagFormat;
pub const CoverArtRef = metadata.CoverArtRef;
pub const TrackMeta = metadata.TrackMeta;
pub const extractMetadata = metadata.extract;

pub const StorageError = catalog.StorageError;
pub const StorageVtable = catalog.StorageVtable;
pub const FlashStorage = catalog.FlashStorage;
pub const RamStorage = catalog.RamStorage;
pub const SortOrder = catalog.SortOrder;
pub const CatalogEntry = catalog.CatalogEntry;
pub const MountStats = catalog.MountStats;
pub const Catalog = catalog.Catalog;
pub const fnv1a64 = catalog.fnv1a64;

pub const CueError = cue.CueError;
pub const Timecode = cue.Timecode;
pub const CueTrack = cue.CueTrack;
pub const TrackSpan = cue.TrackSpan;
pub const CueSheet = cue.CueSheet;

pub const PlaylistFormat = playlist.PlaylistFormat;
pub const PlaylistEntry = playlist.PlaylistEntry;
pub const Playlist = playlist.Playlist;
pub const RepeatMode = playlist.RepeatMode;
pub const QueueItem = playlist.QueueItem;
pub const PlayQueue = playlist.PlayQueue;

pub const ImageFormat = cover_art.ImageFormat;
pub const PixelFormat = cover_art.PixelFormat;
pub const ImageInfo = cover_art.ImageInfo;
pub const ArtSource = cover_art.ArtSource;
pub const RamBudget = cover_art.RamBudget;
pub const DecodePlan = cover_art.DecodePlan;
pub const DecoderVtable = cover_art.DecoderVtable;
pub const DecodeResult = cover_art.DecodeResult;
pub const ThumbCacheEntry = cover_art.ThumbCacheEntry;
pub const ThumbCacheIndex = cover_art.ThumbCacheIndex;

pub const Chapter = audiobook.Chapter;
pub const ChapterProgress = audiobook.ChapterProgress;
pub const ChapterList = audiobook.ChapterList;
pub const Bookmark = audiobook.Bookmark;
pub const BookmarkStore = audiobook.BookmarkStore;
pub const SleepMode = audiobook.SleepMode;
pub const SleepAction = audiobook.SleepAction;
pub const SleepTimer = audiobook.SleepTimer;
pub const WsolaScaler = audiobook.WsolaScaler;

// --- tests ---

test "library umbrella references all submodule declarations and tests" {
    std.testing.refAllDecls(@This());
    std.testing.refAllDecls(metadata);
    std.testing.refAllDecls(metadata.id3);
    std.testing.refAllDecls(catalog);
    std.testing.refAllDecls(cue);
    std.testing.refAllDecls(playlist);
    std.testing.refAllDecls(cover_art);
    std.testing.refAllDecls(audiobook);
}
