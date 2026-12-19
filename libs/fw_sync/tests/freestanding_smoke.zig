//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Cortex-M85 compilation gate: forces semantic analysis and
//! codegen of every `fw_sync` subsystem (OPDS 1.2 XML parser, HTTP/1.1 client,
//! resumable Range/SHA-256 downloader, OPDS/Calibre client, LAN Web-UI book-drop
//! server, and KOSync HTTPS client) under `thumb-freestanding-eabihf` with zero
//! heap allocation or OS dependencies.

const fw_sync = @import("fw_sync");

export fn fw_sync_freestanding_probe(
    tr: *const fw_sync.Transport,
    conn: *const fw_sync.Connection,
    sink: *const fw_sync.StorageSink,
    store: *const fw_sync.LibraryStore,
    io_ptr: [*]u8,
    io_len: usize,
    xml_ptr: [*]u8,
    xml_len: usize,
    arena_ptr: [*]u8,
    arena_len: usize,
) callconv(.c) i32 {
    const io_buf = io_ptr[0..io_len];
    const xml_buf = xml_ptr[0..xml_len];
    const arena_buf = arena_ptr[0..arena_len];

    // 1. OPDS 1.2 XML feed parser + OpenSearch template expansion.
    var entries: [2]fw_sync.opds.Entry = undefined;
    const parsed = fw_sync.opds.parseFeed(xml_buf, arena_buf, &entries) catch return -1;
    var tpl_out: [128]u8 = undefined;
    _ = fw_sync.opds.expandSearchTemplate("/s?q={searchTerms}", "ra8", 1, 10, &tpl_out) catch return -2;

    // 2. OPDS / Calibre client + resumable downloader.
    const client = fw_sync.OpdsClient.init(tr.*, .{
        .base_url = "https://books.lan",
        .flavor = .calibre,
    });
    const feed_resp = client.fetchRootFeed(io_buf, xml_buf, arena_buf, &entries) catch return -3;
    if (parsed.entries_parsed > 0) {
        _ = client.downloadBook(&feed_resp, &entries[0], &.{"application/epub+zip"}, sink.*, .{}, io_buf) catch return -4;
    }

    // 3. Embedded LAN Web-UI book-drop server handler.
    _ = fw_sync.lan_server.handleConnection(conn.*, store.*, .{}, io_buf) catch return -5;

    // 4. KOSync bi-directional HTTPS progress & bookmark sync client.
    const key = fw_sync.kosync.md5Hex("ra8-secret");
    const ks = fw_sync.KosyncClient.init(tr.*, .{
        .base_url = "https://kosync.lan",
        .username = "reader",
        .auth_key = &key,
    });
    const local = fw_sync.kosync.ProgressRecord.init("doc-1", "/body/p[1]", 0.25, "RA8", "dev1", 100);
    _ = ks.syncProgress(local, .latest_timestamp, io_buf, xml_buf) catch return -6;

    return @intCast(feed_resp.feed.entries_parsed);
}
