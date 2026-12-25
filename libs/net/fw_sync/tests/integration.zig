//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1793: End-to-end loopback/mock integration test suite covering OPDS 1.2
//! navigation/acquisition/pagination/OpenSearch, Calibre/Kavita/Komga clients,
//! resumable chunked Range downloads with SHA-256 verification and mid-stream
//! disconnect/drop recovery, embedded LAN Web-UI book-drop streaming multipart
//! uploads, and bi-directional HTTPS KOSync progress & bookmark synchronization.

const std = @import("std");
const fw_sync = @import("fw_sync");
const mocks = @import("mock_servers.zig");

const Sha256 = std.crypto.hash.sha2.Sha256;

fn makeDeterministicBook(comptime size: usize) [size]u8 {
    var out: [size]u8 = undefined;
    for (&out, 0..) |*b, i| {
        b.* = @truncate((i *% 131 +% 17) ^ (i >> 3));
    }
    return out;
}

test "E2E OPDS 1.2: navigation -> acquisition -> pagination -> OpenSearch -> cover -> redirected book download" {
    const book_bytes = makeDeterministicBook(4096);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&book_bytes, &expected_sha, .{});

    var server: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .use_chunked_feeds = true,
    };
    var clk: mocks.VirtualClock = .{};
    const client = fw_sync.OpdsClient.init(server.asTransport(), .{
        .base_url = "https://catalog.lan",
        .flavor = .generic_opds,
        .require_tls = true,
        .clock = clk.asClock(),
    });

    var io_buf: [2048]u8 = undefined;
    var xml_buf: [4096]u8 = undefined;
    var arena_buf: [4096]u8 = undefined;
    var entries: [8]fw_sync.opds.Entry = undefined;

    // 1. Fetch root navigation catalog (chunked HTTP/1.1 transfer encoding).
    const root = try client.fetchFeed("/opds", &io_buf, &xml_buf, &arena_buf, &entries);
    try std.testing.expectEqual(fw_sync.opds.FeedKind.navigation, root.feed.kind);
    try std.testing.expectEqualStrings("RA8 Mock OPDS Library", root.feed.meta.title);
    try std.testing.expectEqual(@as(usize, 1), root.feed.entries_parsed);

    // 2. Discover OpenSearch template from OSD XML & run search query.
    var tpl_buf: [256]u8 = undefined;
    var osd_arena: [512]u8 = undefined;
    const tpl = try client.discoverSearchTemplate(&root, &io_buf, &xml_buf, &osd_arena, &tpl_buf);
    try std.testing.expectEqualStrings("https://catalog.lan/opds/search?q={searchTerms}&page={startPage?}", tpl);

    var search_entries: [4]fw_sync.opds.Entry = undefined;
    var search_arena: [2048]u8 = undefined;
    const search_resp = try client.searchOpds(tpl, "herbert", 1, null, &io_buf, &xml_buf, &search_arena, &search_entries);
    try std.testing.expectEqual(@as(usize, 1), search_resp.feed.entries_parsed);
    try std.testing.expectEqualStrings("Dune", search_entries[0].title);

    // 3. Follow navigation subsection to page 1 acquisition feed, then paginate to page 2 and back.
    const sub_href = entries[0].navigationHref().?;
    var page1_entries: [4]fw_sync.opds.Entry = undefined;
    var page1_arena: [2048]u8 = undefined;
    const page1 = try client.fetchFeed(sub_href, &io_buf, &xml_buf, &page1_arena, &page1_entries);
    try std.testing.expectEqual(fw_sync.opds.FeedKind.acquisition, page1.feed.kind);
    try std.testing.expectEqualStrings("Dune", page1_entries[0].title);

    var page2_entries: [4]fw_sync.opds.Entry = undefined;
    var page2_arena: [2048]u8 = undefined;
    const page2 = try client.fetchNextPage(&page1, &io_buf, &xml_buf, &page2_arena, &page2_entries);
    try std.testing.expectEqualStrings("Neuromancer", page2_entries[0].title);
    var back_entries: [4]fw_sync.opds.Entry = undefined;
    var back_arena: [2048]u8 = undefined;
    const back_p1 = try client.fetchPrevPage(&page2, &io_buf, &xml_buf, &back_arena, &back_entries);
    try std.testing.expectEqualStrings("All Books (Page 1)", back_p1.feed.meta.title);

    // 4. Download cover thumbnail into StorageSink.
    var cover_sink: mocks.MemorySink(1024) = .{};
    const cover_res = try client.downloadCover(&page1, &page1_entries[0], true, cover_sink.asSink(), .{}, &io_buf);
    try std.testing.expect(cover_sink.committed);
    try std.testing.expectEqualStrings(server.cover_payload, cover_sink.bytes());
    try std.testing.expectEqual(@as(u64, server.cover_payload.len), cover_res.total_bytes);

    // 5. Download EPUB via 302 redirect in 1024-byte Range chunks with SHA-256 verification.
    var book_sink: mocks.MemorySink(8192) = .{};
    const dl_res = try client.downloadBook(
        &page1,
        &page1_entries[0],
        &.{"application/epub+zip"},
        book_sink.asSink(),
        .{
            .chunk_size = 1024,
            .expected_sha256 = expected_sha,
        },
        &io_buf,
    );
    try std.testing.expect(book_sink.committed);
    try std.testing.expectEqual(@as(u64, book_bytes.len), dl_res.total_bytes);
    try std.testing.expectEqual(@as(u32, 4), dl_res.chunks_fetched);
    try std.testing.expectEqualSlices(u8, &expected_sha, &dl_res.sha256);
    try std.testing.expectEqualSlices(u8, &book_bytes, book_sink.bytes());
}

test "E2E Resumable chunked download recovers from multiple mid-chunk drops, 503s, and cross-session resume" {
    const book_bytes = makeDeterministicBook(5000);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&book_bytes, &expected_sha, .{});

    // Seed sink with first 1200 bytes to simulate resuming after a power loss!
    var sink: mocks.MemorySink(8192) = .{};
    try sink.asSink().writeAllAt(0, book_bytes[0..1200]);

    var server: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .transient_503_count = 2,
        // Inject 3 mid-chunk disconnects at different byte offsets inside chunks!
        .drop_after_body_bytes = .{ 250, 17, 600, 0 },
        .drop_schedule_len = 3,
        .max_read_chunk = 73, // awkward prime read size to stress stream framing
    };
    var clk: mocks.VirtualClock = .{};

    const ProgressCounter = struct {
        events: u32 = 0,
        last_bytes: u64 = 0,
        fn onProg(ctx: *anyopaque, p: fw_sync.downloader.Progress) void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.events += 1;
            self.last_bytes = p.bytes_downloaded;
        }
    };
    var prog: ProgressCounter = .{};

    var io_buf: [2048]u8 = undefined;
    const res = try fw_sync.downloader.downloadToSink(
        server.asTransport(),
        "https://cdn.lan/files/dune.epub",
        sink.asSink(),
        .{
            .chunk_size = 1000,
            .max_retries = 8,
            .initial_backoff_ms = 50,
            .max_backoff_ms = 400,
            .expected_sha256 = expected_sha,
            .expected_size = book_bytes.len,
            .resume_existing = true,
            .clock = clk.asClock(),
            .progress = .{ .ctx = &prog, .onProgress = ProgressCounter.onProg },
        },
        &io_buf,
    );

    try std.testing.expect(sink.committed);
    try std.testing.expect(!sink.aborted);
    try std.testing.expectEqual(@as(u64, 1200), res.resumed_from);
    try std.testing.expectEqual(@as(u64, 5000), res.total_bytes);
    try std.testing.expectEqual(@as(u32, 3), server.drops_injected);
    try std.testing.expectEqual(@as(u32, 5), res.retries_used); // 2x 503 + 3x mid-chunk drops
    try std.testing.expect(clk.sleep_calls == 5);
    try std.testing.expect(prog.events >= 4);
    try std.testing.expectEqual(@as(u64, 5000), prog.last_bytes);
    try std.testing.expectEqualSlices(u8, &expected_sha, &res.sha256);
    try std.testing.expectEqualSlices(u8, &book_bytes, sink.bytes());
}

test "E2E Downloader catches SHA-256 corruption, ETag mutation, and supports 200 OK non-Range fallback" {
    const book_bytes = makeDeterministicBook(2048);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&book_bytes, &expected_sha, .{});

    var io_buf: [2048]u8 = undefined;

    // 1. Single flipped byte must trigger ChecksumMismatch and abort sink.
    var corrupt_srv: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .corrupt_byte_index = 1500,
    };
    var sink1: mocks.MemorySink(4096) = .{};
    try std.testing.expectError(
        error.ChecksumMismatch,
        fw_sync.downloader.downloadToSink(
            corrupt_srv.asTransport(),
            "http://lan/files/dune.epub",
            sink1.asSink(),
            .{ .chunk_size = 512, .expected_sha256 = expected_sha },
            &io_buf,
        ),
    );
    try std.testing.expect(sink1.aborted);
    try std.testing.expect(!sink1.committed);

    // 2. Remote ETag changing between chunks must trigger RemoteFileChanged and abort sink.
    var mutate_srv: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .mutate_etag_after_requests = 1,
    };
    var sink2: mocks.MemorySink(4096) = .{};
    try std.testing.expectError(
        error.RemoteFileChanged,
        fw_sync.downloader.downloadToSink(
            mutate_srv.asTransport(),
            "http://lan/files/dune.epub",
            sink2.asSink(),
            .{ .chunk_size = 512 },
            &io_buf,
        ),
    );
    try std.testing.expect(sink2.aborted);

    // 3. Server ignoring Range (returns 200 OK) when sink already had partial bytes must reset cleanly.
    var no_range_srv: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .support_range = false,
    };
    var sink3: mocks.MemorySink(4096) = .{};
    try sink3.asSink().writeAllAt(0, "STALE_PARTIAL_PREFIX");
    const res3 = try fw_sync.downloader.downloadToSink(
        no_range_srv.asTransport(),
        "http://lan/files/dune.epub",
        sink3.asSink(),
        .{ .chunk_size = 512, .expected_sha256 = expected_sha },
        &io_buf,
    );
    try std.testing.expect(sink3.committed);
    try std.testing.expectEqual(@as(u64, 0), res3.resumed_from);
    try std.testing.expectEqualSlices(u8, &book_bytes, sink3.bytes());
    try std.testing.expectEqualSlices(u8, &expected_sha, &res3.sha256);
}

test "E2E Calibre Content Server AJAX + Basic Auth, Kavita API key, and Komga X-API-Key" {
    const book_bytes = makeDeterministicBook(1536);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&book_bytes, &expected_sha, .{});

    var io_buf: [2048]u8 = undefined;
    var body_buf: [4096]u8 = undefined;
    var arena_buf: [2048]u8 = undefined;

    // 1. Calibre Content Server with Basic Auth ("reader:secret" -> "cmVhZGVyOnNlY3JldA==").
    var calibre_srv: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .require_basic_auth = "cmVhZGVyOnNlY3JldA==",
    };
    const calibre = fw_sync.OpdsClient.init(calibre_srv.asTransport(), .{
        .base_url = "http://calibre.local:8080",
        .flavor = .calibre,
        .auth = .{ .basic = .{ .username = "reader", .password = "secret" } },
    });
    var cal_books: [4]fw_sync.opds_client.CalibreBook = undefined;
    const found = try calibre.searchCalibreAjax("Calibre", "dune", 10, &io_buf, &body_buf, &arena_buf, &cal_books);
    try std.testing.expectEqual(@as(usize, 1), found);
    try std.testing.expectEqual(@as(u64, 42), cal_books[0].id);
    try std.testing.expectEqualStrings("Dune", cal_books[0].title);
    try std.testing.expectEqualStrings("Frank Herbert", cal_books[0].author);

    var dl_url_buf: [256]u8 = undefined;
    const dl_url = try calibre.calibreDownloadUrl("Calibre", 42, "epub", &dl_url_buf);
    var sink: mocks.MemorySink(4096) = .{};
    const dl = try fw_sync.downloader.downloadToSink(
        calibre_srv.asTransport(),
        dl_url,
        sink.asSink(),
        .{
            .chunk_size = 512,
            .auth = calibre.cfg.auth,
            .expected_sha256 = expected_sha,
        },
        &io_buf,
    );
    try std.testing.expectEqual(@as(u64, 1536), dl.total_bytes);
    try std.testing.expectEqualSlices(u8, &book_bytes, sink.bytes());

    // Wrong password must fail with Unauthorized.
    const bad_cal = fw_sync.OpdsClient.init(calibre_srv.asTransport(), .{
        .base_url = "http://calibre.local:8080",
        .flavor = .calibre,
        .auth = .{ .basic = .{ .username = "reader", .password = "wrong" } },
    });
    var dummy_entries: [2]fw_sync.opds.Entry = undefined;
    try std.testing.expectError(
        error.Unauthorized,
        bad_cal.fetchRootFeed(&io_buf, &body_buf, &arena_buf, &dummy_entries),
    );

    // 2. Kavita API-key path OPDS root.
    var kavita_srv: mocks.MockOpdsServer = .{ .book_payload = &book_bytes };
    const kavita = fw_sync.OpdsClient.init(kavita_srv.asTransport(), .{
        .base_url = "https://kavita.lan:5000",
        .flavor = .kavita,
        .kavita_api_key = "kavita-secret-key",
    });
    const kav_root = try kavita.fetchRootFeed(&io_buf, &body_buf, &arena_buf, &dummy_entries);
    try std.testing.expectEqual(fw_sync.opds.FeedKind.navigation, kav_root.feed.kind);

    // 3. Komga with X-API-Key header.
    var komga_srv: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .require_api_key = "komga-token-99",
    };
    const komga = fw_sync.OpdsClient.init(komga_srv.asTransport(), .{
        .base_url = "https://komga.lan",
        .flavor = .komga,
        .auth = .{ .api_key_header = .{ .header_name = "X-API-Key", .value = "komga-token-99" } },
    });
    const kom_root = try komga.fetchRootFeed(&io_buf, &body_buf, &arena_buf, &dummy_entries);
    try std.testing.expectEqualStrings("RA8 Mock OPDS Library", kom_root.feed.meta.title);
}

test "E2E LAN Web-UI Book-Drop: GET UI, fragmented multipart upload, JSON API, auth, and delete" {
    var store: mocks.MemoryLibraryStore = .{};
    store.addSeedBook("bk-0", "seed.epub", "Seed <Book> & More", "SEEDDATA");

    var io_buf: [2048]u8 = undefined;
    const cfg: fw_sync.lan_server.ServerConfig = .{
        .device_name = "RA8D2 Reader",
        .max_upload_bytes = 4096,
        .require_allowed_extension = true,
    };

    // 1. GET / serves HTML5 book-drop UI with HTML-escaped seed book.
    var c_get: mocks.LoopbackServerConn = .{
        .req_data = "GET / HTTP/1.1\r\nHost: 192.168.1.42\r\n\r\n",
    };
    const r_get = try fw_sync.lan_server.handleConnection(c_get.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 200), r_get.status_code);
    try std.testing.expect(std.mem.indexOf(u8, c_get.response(), "RA8D2 Reader - Book Drop") != null);
    try std.testing.expect(std.mem.indexOf(u8, c_get.response(), "Seed &lt;Book&gt; &amp; More") != null);

    // 2. POST /api/upload streaming multipart with path traversal filename & 7-byte fragmented reads
    //    (guarantees the `\r\n--RA8Boundary` delimiter is split across multiple read chunks!).
    const payload = makeDeterministicBook(2345);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&payload, &expected_sha, .{});

    var mp_body: [4096]u8 = undefined;
    const part_head =
        "--RA8Boundary\r\n" ++
        "Content-Disposition: form-data; name=\"file\"; filename=\"../../evil/the_odyssey.epub\"\r\n" ++
        "Content-Type: application/epub+zip\r\n\r\n";
    const part_tail = "\r\n--RA8Boundary--\r\n";
    @memcpy(mp_body[0..part_head.len], part_head);
    @memcpy(mp_body[part_head.len .. part_head.len + payload.len], &payload);
    @memcpy(mp_body[part_head.len + payload.len .. part_head.len + payload.len + part_tail.len], part_tail);
    const body_len = part_head.len + payload.len + part_tail.len;

    var full_req: [4608]u8 = undefined;
    const req_hdr = try std.fmt.bufPrint(
        &full_req,
        "POST /api/upload HTTP/1.1\r\nHost: 192.168.1.42\r\n" ++
            "Content-Type: multipart/form-data; boundary=RA8Boundary\r\n" ++
            "Expect: 100-continue\r\n" ++
            "Content-Length: {d}\r\n\r\n",
        .{body_len},
    );
    @memcpy(full_req[req_hdr.len .. req_hdr.len + body_len], mp_body[0..body_len]);

    var c_up: mocks.LoopbackServerConn = .{
        .req_data = full_req[0 .. req_hdr.len + body_len],
        .max_read_chunk = 7, // brutal fragmentation across header & multipart boundary!
    };
    const r_up = try fw_sync.lan_server.handleConnection(c_up.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 201), r_up.status_code);
    try std.testing.expectEqual(@as(u64, payload.len), r_up.bytes_uploaded);
    try std.testing.expectEqualStrings("the_odyssey.epub", r_up.uploadedFilename());
    try std.testing.expectEqualSlices(u8, &expected_sha, &r_up.uploaded_sha256);
    try std.testing.expect(std.mem.startsWith(u8, c_up.response(), "HTTP/1.1 100 Continue\r\n\r\n"));
    try std.testing.expectEqualSlices(u8, &payload, store.findPayloadByFilename("the_odyssey.epub").?);

    // 3. GET /api/books lists both books.
    var c_list: mocks.LoopbackServerConn = .{ .req_data = "GET /api/books HTTP/1.1\r\nHost: lan\r\n\r\n" };
    const r_list = try fw_sync.lan_server.handleConnection(c_list.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 200), r_list.status_code);
    try std.testing.expect(std.mem.indexOf(u8, c_list.response(), "\"filename\":\"the_odyssey.epub\"") != null);

    // 4. DELETE /api/books/bk-0 removes seed book; second delete returns 404.
    var c_del: mocks.LoopbackServerConn = .{ .req_data = "DELETE /api/books/bk-0 HTTP/1.1\r\nHost: lan\r\n\r\n" };
    const r_del = try fw_sync.lan_server.handleConnection(c_del.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 200), r_del.status_code);
    try std.testing.expectEqual(@as(usize, 1), store.asStore().count());

    var c_del2: mocks.LoopbackServerConn = .{ .req_data = "DELETE /api/books/bk-0 HTTP/1.1\r\nHost: lan\r\n\r\n" };
    const r_del2 = try fw_sync.lan_server.handleConnection(c_del2.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 404), r_del2.status_code);

    // 5. Auth-protected server rejects missing credentials with 401.
    const auth_cfg: fw_sync.lan_server.ServerConfig = .{
        .auth = .{ .api_key_header = .{ .header_name = "X-RA8-PIN", .value = "9482" } },
    };
    var c_unauth: mocks.LoopbackServerConn = .{ .req_data = "GET /api/books HTTP/1.1\r\nHost: lan\r\n\r\n" };
    const r_unauth = try fw_sync.lan_server.handleConnection(c_unauth.asConnection(), store.asStore(), auth_cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 401), r_unauth.status_code);
}

test "E2E KOSync: HTTPS enforcement, auth, bi-directional progress & bookmark sync across two devices" {
    var srv: mocks.MockKosyncServer = .{};
    const key_hex = fw_sync.kosync.md5Hex("my-passphrase");

    var io_buf: [2048]u8 = undefined;
    var resp_buf: [2048]u8 = undefined;
    var payload_buf: [2048]u8 = undefined;

    // 1. Plain http:// must be rejected by default (require_tls = true).
    const insecure_client = fw_sync.KosyncClient.init(srv.asTransport(), .{
        .base_url = "http://sync.koreader.rocks",
        .username = "brighton",
        .auth_key = &key_hex,
    });
    try std.testing.expectError(error.InsecureScheme, insecure_client.verifyAuth(&io_buf, &resp_buf));

    // 2. Device A (RA8-D2) registers user and verifies auth over HTTPS.
    const dev_a = fw_sync.KosyncClient.init(srv.asTransport(), .{
        .base_url = "https://sync.koreader.rocks",
        .username = "brighton",
        .auth_key = &key_hex,
        .device_name = "RA8-D2",
        .device_id = "ra8-001",
    });
    const dev_b = fw_sync.KosyncClient.init(srv.asTransport(), .{
        .base_url = "https://sync.koreader.rocks",
        .username = "brighton",
        .auth_key = &key_hex,
        .device_name = "Mobile",
        .device_id = "mob-002",
    });

    try dev_a.registerUser("brighton", &key_hex, &io_buf, &resp_buf);
    try std.testing.expectError(
        error.UserAlreadyExists,
        dev_a.registerUser("brighton", &key_hex, &io_buf, &resp_buf),
    );
    try std.testing.expect(try dev_a.verifyAuth(&io_buf, &resp_buf));

    // 3. Device A syncs initial progress (remote empty -> pushes local).
    const doc_id = "md5-dune-book-hash";
    const a_prog = fw_sync.kosync.ProgressRecord.init(doc_id, "/body/ch[2]/p[5]", 0.15, "RA8-D2", "ra8-001", 1000);
    const out1 = try dev_a.syncProgress(a_prog, .latest_timestamp, &io_buf, &resp_buf);
    try std.testing.expectEqual(fw_sync.kosync.SyncAction.pushed_local, out1.action);

    // 4. Device B advances further at later timestamp -> pushes local.
    const b_prog = fw_sync.kosync.ProgressRecord.init(doc_id, "/body/ch[7]/p[19]", 0.62, "Mobile", "mob-002", 2000);
    const out2 = try dev_b.syncProgress(b_prog, .latest_timestamp, &io_buf, &resp_buf);
    try std.testing.expectEqual(fw_sync.kosync.SyncAction.pushed_local, out2.action);

    // 5. Device A syncs again -> pulls Device B's newer progress!
    const out3 = try dev_a.syncProgress(a_prog, .latest_timestamp, &io_buf, &resp_buf);
    try std.testing.expectEqual(fw_sync.kosync.SyncAction.pulled_remote, out3.action);
    try std.testing.expectEqualStrings("/body/ch[7]/p[19]", out3.record.progress());
    try std.testing.expectApproxEqAbs(@as(f32, 0.62), out3.record.percentage, 0.001);

    // 6. Device A syncs with updated record -> up_to_date (no redundant PUT!).
    const puts_before = srv.put_progress_calls;
    const out4 = try dev_a.syncProgress(out3.record, .latest_timestamp, &io_buf, &resp_buf);
    try std.testing.expectEqual(fw_sync.kosync.SyncAction.up_to_date, out4.action);
    try std.testing.expectEqual(puts_before, srv.put_progress_calls);

    // 7. Bi-directional bookmark merge across Device A and Device B.
    const b_marks = [_]fw_sync.kosync.BookmarkRecord{
        fw_sync.kosync.BookmarkRecord.init("ch1:p2", "Gom Jabbar", 0.04, 1500, false),
        fw_sync.kosync.BookmarkRecord.init("ch5:p9", "Old label", 0.41, 1600, false),
    };
    try dev_b.pushBookmarks(doc_id, &b_marks, &io_buf, &payload_buf, &resp_buf);

    const a_marks = [_]fw_sync.kosync.BookmarkRecord{
        fw_sync.kosync.BookmarkRecord.init("ch5:p9", "Spice Harvester", 0.41, 2100, false),
        fw_sync.kosync.BookmarkRecord.init("ch8:p3", "Fremen Sietch", 0.72, 2200, false),
    };
    var remote_scratch: [8]fw_sync.kosync.BookmarkRecord = undefined;
    var merged: [8]fw_sync.kosync.BookmarkRecord = undefined;
    const bm_res = try dev_a.syncBookmarks(doc_id, &a_marks, &remote_scratch, &merged, &io_buf, &payload_buf, &resp_buf);
    try std.testing.expectEqual(@as(usize, 3), bm_res.merged_count);
    try std.testing.expect(bm_res.pushed_to_remote);
    try std.testing.expect(bm_res.pulled_from_remote);

    // Device B pulls merged set and sees all 3 bookmarks with Device A's newer label!
    var b_pulled: [8]fw_sync.kosync.BookmarkRecord = undefined;
    const b_n = try dev_b.pullBookmarks(doc_id, &io_buf, &resp_buf, &b_pulled);
    try std.testing.expectEqual(@as(usize, 3), b_n);
    try std.testing.expectEqualStrings("Spice Harvester", b_pulled[0].label());
    try std.testing.expectEqualStrings("Fremen Sietch", b_pulled[1].label());
    try std.testing.expectEqualStrings("Gom Jabbar", b_pulled[2].label());
}

test "E2E Downloader handles 416 already-complete resume and RetriesExhausted" {
    const book_bytes = makeDeterministicBook(1024);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&book_bytes, &expected_sha, .{});

    var srv: mocks.MockOpdsServer = .{ .book_payload = &book_bytes };
    var sink: mocks.MemorySink(2048) = .{};
    try sink.asSink().writeAllAt(0, &book_bytes);

    var io_buf: [2048]u8 = undefined;
    // expected_size omitted -> downloader sends Range: bytes=1024-2047 -> server returns 416 bytes */1024.
    const res = try fw_sync.downloader.downloadToSink(
        srv.asTransport(),
        "http://lan/files/dune.epub",
        sink.asSink(),
        .{
            .chunk_size = 512,
            .expected_sha256 = expected_sha,
            .resume_existing = true,
        },
        &io_buf,
    );
    try std.testing.expect(sink.committed);
    try std.testing.expectEqual(@as(u64, 1024), res.total_bytes);
    try std.testing.expectEqual(@as(u64, 1024), res.resumed_from);
    try std.testing.expectEqualSlices(u8, &expected_sha, &res.sha256);

    // Exhausting retries on persistent 503 storm returns RetriesExhausted.
    var failing_srv: mocks.MockOpdsServer = .{
        .book_payload = &book_bytes,
        .transient_503_count = 10,
    };
    var sink2: mocks.MemorySink(2048) = .{};
    try std.testing.expectError(
        error.RetriesExhausted,
        fw_sync.downloader.downloadToSink(
            failing_srv.asTransport(),
            "http://lan/files/dune.epub",
            sink2.asSink(),
            .{ .max_retries = 2, .initial_backoff_ms = 10 },
            &io_buf,
        ),
    );
}

test "E2E LAN Web-UI handles single-packet >1024B leftover upload, extra form fields, 413, and 415" {
    var store: mocks.MemoryLibraryStore = .{};
    var io_buf: [4096]u8 = undefined;
    const cfg: fw_sync.lan_server.ServerConfig = .{
        .max_upload_bytes = 2500,
        .require_allowed_extension = true,
    };

    const payload = makeDeterministicBook(1800);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&payload, &expected_sha, .{});

    var mp_body: [3072]u8 = undefined;
    const prefix =
        "--B99\r\n" ++
        "Content-Disposition: form-data; name=\"csrf\"\r\n\r\n" ++
        "tok-xyz\r\n" ++
        "--B99\r\n" ++
        "Content-Disposition: form-data; name=\"file\"; filename=\"foundation.epub\"\r\n" ++
        "Content-Type: application/epub+zip\r\n\r\n";
    const suffix = "\r\n--B99--\r\n";
    @memcpy(mp_body[0..prefix.len], prefix);
    @memcpy(mp_body[prefix.len .. prefix.len + payload.len], &payload);
    @memcpy(mp_body[prefix.len + payload.len .. prefix.len + payload.len + suffix.len], suffix);
    const body_len = prefix.len + payload.len + suffix.len;

    var full_req: [4096]u8 = undefined;
    const hdr = try std.fmt.bufPrint(
        &full_req,
        "POST /api/upload HTTP/1.1\r\nHost: lan\r\nContent-Type: multipart/form-data; boundary=B99\r\nContent-Length: {d}\r\n\r\n",
        .{body_len},
    );
    @memcpy(full_req[hdr.len .. hdr.len + body_len], mp_body[0..body_len]);

    // Single giant read delivers >1800 bytes of body alongside HTTP headers (>1024B BodyStream buffer).
    var conn_big: mocks.LoopbackServerConn = .{
        .req_data = full_req[0 .. hdr.len + body_len],
        .max_read_chunk = 4096,
    };
    const r1 = try fw_sync.lan_server.handleConnection(conn_big.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 201), r1.status_code);
    try std.testing.expectEqual(@as(u64, payload.len), r1.bytes_uploaded);
    try std.testing.expectEqualSlices(u8, &expected_sha, &r1.uploaded_sha256);
    try std.testing.expectEqualSlices(u8, &payload, store.findPayloadByFilename("foundation.epub").?);

    // Disallowed file extension returns 415 Unsupported Media Type.
    const bad_ext_body =
        "--B99\r\nContent-Disposition: form-data; name=\"file\"; filename=\"malware.exe\"\r\n\r\nMZ\r\n--B99--\r\n";
    var bad_req: [512]u8 = undefined;
    const bad_full = try std.fmt.bufPrint(
        &bad_req,
        "POST /upload HTTP/1.1\r\nHost: lan\r\nContent-Type: multipart/form-data; boundary=B99\r\nContent-Length: {d}\r\n\r\n{s}",
        .{ bad_ext_body.len, bad_ext_body },
    );
    var conn_415: mocks.LoopbackServerConn = .{ .req_data = bad_full };
    const r415 = try fw_sync.lan_server.handleConnection(conn_415.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 415), r415.status_code);

    // Oversized Content-Length returns 413 Payload Too Large.
    var conn_413: mocks.LoopbackServerConn = .{
        .req_data = "POST /upload HTTP/1.1\r\nHost: lan\r\nContent-Type: multipart/form-data; boundary=B99\r\nContent-Length: 9999999\r\n\r\n",
    };
    const r413 = try fw_sync.lan_server.handleConnection(conn_413.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 413), r413.status_code);
}

test "Content-Range rejects end >= total and maxInt(u64) end without overflow" {
    try std.testing.expectEqual(@as(?fw_sync.http.ContentRange, null), fw_sync.http.parseContentRange("bytes 0-500/500"));
    try std.testing.expectEqual(@as(?fw_sync.http.ContentRange, null), fw_sync.http.parseContentRange("bytes 10-5/100"));
    try std.testing.expectEqual(@as(?fw_sync.http.ContentRange, null), fw_sync.http.parseContentRange("bytes 0-10/0"));
    const ok = fw_sync.http.parseContentRange("bytes 0-499/500").?;
    try std.testing.expectEqual(@as(u64, 499), ok.end);

    const BadRangeServer = struct {
        const Self = @This();
        const Conn = struct {
            resp: []const u8,
            pos: usize = 0,
            fn read(ctx: *anyopaque, out: []u8) fw_sync.traits.TransportError!usize {
                const c: *@This() = @ptrCast(@alignCast(ctx));
                if (c.pos >= c.resp.len) return 0;
                const n = @min(out.len, c.resp.len - c.pos);
                @memcpy(out[0..n], c.resp[c.pos .. c.pos + n]);
                c.pos += n;
                return n;
            }
            fn write(_: *anyopaque, data: []const u8) fw_sync.traits.TransportError!usize {
                return data.len;
            }
            fn close(_: *anyopaque) void {}
        };
        conn: Conn = .{
            .resp = "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes 0-18446744073709551615/*\r\nContent-Length: 4\r\n\r\nDATA",
        },
        fn connect(ctx: *anyopaque, _: fw_sync.traits.Endpoint) fw_sync.traits.TransportError!fw_sync.traits.Connection {
            const s: *Self = @ptrCast(@alignCast(ctx));
            s.conn.pos = 0;
            return .{
                .ctx = &s.conn,
                .vtable = &.{ .read = Conn.read, .write = Conn.write, .close = Conn.close },
            };
        }
    };
    var srv = BadRangeServer{};
    const transport: fw_sync.traits.Transport = .{
        .ctx = &srv,
        .vtable = &.{ .open = BadRangeServer.connect },
    };
    var sink_store: mocks.MemoryLibraryStore = .{};
    const sink = try sink_store.asStore().beginUpload("bad.epub", "application/epub+zip", null);
    var io_buf: [512]u8 = undefined;
    try std.testing.expectError(
        error.MalformedHeader,
        fw_sync.downloader.downloadToSink(transport, "https://catalog.lan/book.epub", sink, .{
            .require_tls = true,
            .max_retries = 0,
        }, &io_buf),
    );
}

test "LAN server handles maxInt(u64) max_upload_bytes and strips traversal filenames" {
    var safe_buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("book.epub", try fw_sync.lan_server.sanitizeFilename("../../etc/..book.epub", &safe_buf));
    try std.testing.expectError(error.InvalidName, fw_sync.lan_server.sanitizeFilename(".../../.", &safe_buf));
    try std.testing.expect(!fw_sync.lan_server.isAllowedBookExtension("payload.sh"));
    try std.testing.expect(fw_sync.lan_server.isAllowedBookExtension("novel.EPUB"));

    var store: mocks.MemoryLibraryStore = .{};
    var io_buf: [1024]u8 = undefined;
    const cfg: fw_sync.lan_server.ServerConfig = .{
        .max_upload_bytes = std.math.maxInt(u64),
        .require_allowed_extension = true,
    };
    const body = "--B1\r\nContent-Disposition: form-data; name=\"file\"; filename=\"ok.txt\"\r\n\r\nhi\r\n--B1--\r\n";
    var req_buf: [512]u8 = undefined;
    const full = try std.fmt.bufPrint(
        &req_buf,
        "POST /api/upload HTTP/1.1\r\nHost: lan\r\nContent-Type: multipart/form-data; boundary=B1\r\nContent-Length: {d}\r\n\r\n{s}",
        .{ body.len, body },
    );
    var conn: mocks.LoopbackServerConn = .{ .req_data = full };
    const r = try fw_sync.lan_server.handleConnection(conn.asConnection(), store.asStore(), cfg, &io_buf);
    try std.testing.expectEqual(@as(u16, 201), r.status_code);
}

test "Regression: fw_sync oversized resume reset, conflicting Content-Length, JSON skip-comma, and OpenSearch u64 startIndex" {
    const book_bytes = makeDeterministicBook(1024);
    var expected_sha: [32]u8 = undefined;
    Sha256.hash(&book_bytes, &expected_sha, .{});

    // 1. Oversized stale partial sink (> expected_size) must truncate and redownload cleanly.
    var sink: mocks.MemorySink(4096) = .{};
    var stale: [1500]u8 = @splat(0xEE);
    try sink.asSink().writeAllAt(0, &stale);
    var srv: mocks.MockOpdsServer = .{ .book_payload = &book_bytes };
    var io_buf: [2048]u8 = undefined;
    const dl = try fw_sync.downloader.downloadToSink(
        srv.asTransport(),
        "http://lan/files/dune.epub",
        sink.asSink(),
        .{
            .chunk_size = 512,
            .expected_size = book_bytes.len,
            .expected_sha256 = expected_sha,
            .resume_existing = true,
        },
        &io_buf,
    );
    try std.testing.expect(sink.committed);
    try std.testing.expectEqual(@as(u64, 0), dl.resumed_from);
    try std.testing.expectEqualSlices(u8, &book_bytes, sink.bytes());

    // 2. Conflicting duplicate Content-Length headers rejected in LAN server (400).
    var store: mocks.MemoryLibraryStore = .{};
    var conn_dup: mocks.LoopbackServerConn = .{
        .req_data = "POST /upload HTTP/1.1\r\nHost: lan\r\nContent-Length: 10\r\nContent-Length: 20\r\n\r\n",
    };
    const r_dup = try fw_sync.lan_server.handleConnection(conn_dup.asConnection(), store.asStore(), .{}, &io_buf);
    try std.testing.expectEqual(@as(u16, 400), r_dup.status_code);

    // 3. Skipping failing book index 0 in /api/books must not emit a leading comma.
    const HoleStore = struct {
        fn countFn(_: *anyopaque) usize {
            return 2;
        }
        fn getBookFn(_: *anyopaque, idx: usize, out: *fw_sync.traits.BookEntry) fw_sync.traits.StorageError!void {
            if (idx == 0) return error.ReadFailed;
            out.setId("bk-1");
            out.setFilename("ok.epub");
            out.setTitle("OK");
            out.setContentType("application/epub+zip");
            out.size_bytes = 123;
        }
        fn beginFn(_: *anyopaque, _: []const u8, _: []const u8, _: ?u64) fw_sync.traits.StorageError!fw_sync.traits.StorageSink {
            return error.OutOfSpace;
        }
        fn delFn(_: *anyopaque, _: []const u8) fw_sync.traits.StorageError!void {
            return error.NotFound;
        }
        const vt = fw_sync.traits.LibraryStore.VTable{
            .count = countFn,
            .getBook = getBookFn,
            .beginUpload = beginFn,
            .deleteBook = delFn,
        };
    };
    var hs: HoleStore = .{};
    var conn_hole: mocks.LoopbackServerConn = .{ .req_data = "GET /api/books HTTP/1.1\r\nHost: lan\r\n\r\n" };
    const r_hole = try fw_sync.lan_server.handleConnection(
        conn_hole.asConnection(),
        .{ .ctx = &hs, .vtable = &HoleStore.vt },
        .{},
        &io_buf,
    );
    try std.testing.expectEqual(@as(u16, 200), r_hole.status_code);
    try std.testing.expect(std.mem.indexOf(u8, conn_hole.response(), "{\"books\":[{\"id\":\"bk-1\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, conn_hole.response(), "[{,") == null);
    try std.testing.expect(std.mem.indexOf(u8, conn_hole.response(), "[,{") == null);

    // 4. OpenSearch expandSearchTemplate with large startPage/count must not overflow u32.
    var url_buf: [128]u8 = undefined;
    const expanded = try fw_sync.opds.expandSearchTemplate(
        "/search?q={searchTerms}&start={startIndex?}",
        "dune",
        100_000,
        100_000,
        &url_buf,
    );
    try std.testing.expectEqualStrings("/search?q=dune&start=9999900001", expanded);
}
