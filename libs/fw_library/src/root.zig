//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public facade for `fw_library`: incremental full-text search index,
//! sub-100ms phrase/prefix book search, CRC-32 journaled annotations &
//! reading-progress store, reading statistics tracker, and pure in-memory
//! Markdown/JSON export & import (RA8FW-1780..1786).
//! Pure freestanding zero-heap Zig with pluggable Storage/TextSource traits.

pub const storage = @import("storage.zig");
pub const tokenizer = @import("tokenizer.zig");
pub const search_index = @import("search_index.zig");
pub const search_query = @import("search_query.zig");
pub const annotations = @import("annotations.zig");
pub const reading_stats = @import("reading_stats.zig");
pub const export_import = @import("export_import.zig");

// Top-level re-exports for ergonomics
pub const Storage = storage.Storage;
pub const StorageError = storage.StorageError;
pub const TextSource = storage.TextSource;
pub const SliceStorage = storage.SliceStorage;
pub const FaultStorage = storage.FaultStorage;
pub const SliceTextSource = storage.SliceTextSource;
pub const StorageTextSource = storage.StorageTextSource;
pub const Crc32 = storage.Crc32;
pub const crc32 = storage.crc32;

pub const Tokenizer = tokenizer.Tokenizer;
pub const SearchIndex = search_index.SearchIndex;
pub const IndexWorkspace = search_index.IndexWorkspace;
pub const CompactWorkspace = search_index.CompactWorkspace;
pub const DefaultWorkspace = search_index.DefaultWorkspace;
pub const LargeWorkspace = search_index.LargeWorkspace;
pub const DocMeta = search_index.DocMeta;

pub const QueryMode = search_query.QueryMode;
pub const SearchOptions = search_query.SearchOptions;
pub const SearchHit = search_query.SearchHit;
pub const SearchSummary = search_query.SearchSummary;
pub const QueryScratch = search_query.QueryScratch;
pub const search = search_query.search;

pub const HighlightColor = annotations.HighlightColor;
pub const Annotation = annotations.Annotation;
pub const Bookmark = annotations.Bookmark;
pub const ReadingProgress = annotations.ReadingProgress;
pub const RecoveryStats = annotations.RecoveryStats;
pub const StoreConfig = annotations.StoreConfig;
pub const AnnotationStore = annotations.AnnotationStore;
pub const DefaultAnnotationStore = annotations.DefaultAnnotationStore;

pub const ReadingStats = reading_stats.ReadingStats;
pub const BookReadingStats = reading_stats.BookReadingStats;
pub const DailyLogEntry = reading_stats.DailyLogEntry;
pub const SessionSummary = reading_stats.SessionSummary;

pub const BookMeta = export_import.BookMeta;
pub const ImportSummary = export_import.ImportSummary;
pub const exportJson = export_import.exportJson;
pub const importJson = export_import.importJson;
pub const exportMarkdown = export_import.exportMarkdown;
pub const importMarkdown = export_import.importMarkdown;

// --- tests ---

test {
    _ = storage;
    _ = tokenizer;
    _ = search_index;
    _ = search_query;
    _ = annotations;
    _ = reading_stats;
    _ = export_import;
}
