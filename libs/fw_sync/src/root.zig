//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_sync` (RA8FW-1787..1793): Pure freestanding-compatible Zig package for
//! OPDS 1.2 catalog parsing, Calibre Content Server / Kavita / Komga clients,
//! resumable chunked HTTP/HTTPS downloads with SHA-256 verification and drop
//! recovery, embedded LAN Web-UI book-drop HTTP server, and KOSync
//! bi-directional reading-progress & bookmark sync over pluggable traits.

pub const traits = @import("traits.zig");
pub const http = @import("http.zig");
pub const opds = @import("opds.zig");
pub const downloader = @import("downloader.zig");
pub const opds_client = @import("opds_client.zig");
pub const lan_server = @import("lan_server.zig");
pub const kosync = @import("kosync.zig");

// Top-level convenience re-exports.
pub const Transport = traits.Transport;
pub const Connection = traits.Connection;
pub const StorageSink = traits.StorageSink;
pub const LibraryStore = traits.LibraryStore;
pub const Clock = traits.Clock;
pub const AuthConfig = traits.AuthConfig;
pub const OpdsClient = opds_client.OpdsClient;
pub const KosyncClient = kosync.KosyncClient;

// --- tests ---

test {
    _ = traits;
    _ = http;
    _ = opds;
    _ = downloader;
    _ = opds_client;
    _ = lan_server;
    _ = kosync;
}
