//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1793: Reusable in-memory loopback HTTP/HTTPS mock servers, fault
//! injection (mid-stream drops, 1-byte trickle reads, 503 storms, redirects,
//! byte corruption, ETag mutation), resumable `MemorySink`, `MemoryLibraryStore`,
//! and `VirtualClock` for deterministic end-to-end tests.

const std = @import("std");
const fw_sync = @import("fw_sync");
const traits = fw_sync.traits;
const http = fw_sync.http;
const kosync = fw_sync.kosync;

const Sha256 = std.crypto.hash.sha2.Sha256;

/// Deterministic virtual clock recording sleep backoff durations.
pub const VirtualClock = struct {
    now_unix: i64 = 1730000000,
    total_sleep_ms: u32 = 0,
    sleep_calls: u32 = 0,

    pub fn asClock(self: *VirtualClock) traits.Clock {
        return .{ .ctx = self, .vtable = &vtable };
    }

    fn nowFn(ctx: *anyopaque) i64 {
        const self: *VirtualClock = @ptrCast(@alignCast(ctx));
        return self.now_unix;
    }

    fn sleepFn(ctx: *anyopaque, ms: u32) void {
        const self: *VirtualClock = @ptrCast(@alignCast(ctx));
        self.total_sleep_ms += ms;
        self.sleep_calls += 1;
        self.now_unix += @intCast(ms / 1000);
    }

    const vtable: traits.Clock.VTable = .{
        .nowUnixSeconds = nowFn,
        .sleepMs = sleepFn,
    };
};

/// Bounded in-memory resumable `StorageSink` (zero heap allocation).
pub fn MemorySink(comptime capacity: usize) type {
    return struct {
        const Self = @This();

        data: [capacity]u8 = @splat(0),
        len: usize = 0,
        flushes: u32 = 0,
        committed: bool = false,
        aborted: bool = false,
        committed_size: u64 = 0,
        committed_sha256: [32]u8 = @splat(0),

        pub fn asSink(self: *Self) traits.StorageSink {
            return .{ .ctx = self, .vtable = &vtable };
        }

        pub fn bytes(self: *const Self) []const u8 {
            return self.data[0..self.len];
        }

        fn writeAtFn(ctx: *anyopaque, offset: u64, src: []const u8) traits.StorageError!usize {
            const self: *Self = @ptrCast(@alignCast(ctx));
            if (offset > capacity) return error.InvalidOffset;
            const off: usize = @intCast(offset);
            if (off + src.len > capacity) return error.OutOfSpace;
            @memcpy(self.data[off .. off + src.len], src);
            if (off + src.len > self.len) self.len = off + src.len;
            return src.len;
        }

        fn readAtFn(ctx: *anyopaque, offset: u64, dst: []u8) traits.StorageError!usize {
            const self: *Self = @ptrCast(@alignCast(ctx));
            if (offset >= self.len) return 0;
            const off: usize = @intCast(offset);
            const n = @min(dst.len, self.len - off);
            @memcpy(dst[0..n], self.data[off .. off + n]);
            return n;
        }

        fn sizeFn(ctx: *anyopaque) u64 {
            const self: *Self = @ptrCast(@alignCast(ctx));
            return self.len;
        }

        fn truncateFn(ctx: *anyopaque, new_size: u64) traits.StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            if (new_size > capacity) return error.InvalidOffset;
            self.len = @intCast(new_size);
        }

        fn flushFn(ctx: *anyopaque) traits.StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            self.flushes += 1;
        }

        fn commitFn(ctx: *anyopaque, final_size: u64, sha256: [32]u8) traits.StorageError!void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            self.committed = true;
            self.committed_size = final_size;
            self.committed_sha256 = sha256;
        }

        fn abortFn(ctx: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(ctx));
            self.aborted = true;
            self.len = 0;
        }

        const vtable: traits.StorageSink.VTable = .{
            .writeAt = writeAtFn,
            .readAt = readAtFn,
            .size = sizeFn,
            .truncate = truncateFn,
            .flush = flushFn,
            .commit = commitFn,
            .abort = abortFn,
        };
    };
}

/// Bounded in-memory `LibraryStore` for LAN Web-UI book-drop tests.
pub const MemoryLibraryStore = struct {
    pub const max_books = 8;
    pub const max_book_bytes = 8192;

    const StoredBook = struct {
        used: bool = false,
        entry: traits.BookEntry = .{},
        payload: [max_book_bytes]u8 = @splat(0),
        payload_len: usize = 0,
    };

    books: [max_books]StoredBook = @splat(.{}),
    next_id: u32 = 1,
    active_slot: ?usize = null,
    staging_sink: MemorySink(max_book_bytes) = .{},
    staging_name: [160]u8 = @splat(0),
    staging_name_len: usize = 0,
    staging_ct: [64]u8 = @splat(0),
    staging_ct_len: usize = 0,
    aborted_uploads: u32 = 0,

    pub fn asStore(self: *MemoryLibraryStore) traits.LibraryStore {
        return .{ .ctx = self, .vtable = &store_vtable };
    }

    pub fn addSeedBook(self: *MemoryLibraryStore, id: []const u8, filename: []const u8, title: []const u8, data: []const u8) void {
        for (&self.books) |*slot| {
            if (!slot.used) {
                slot.used = true;
                slot.entry = .{ .size_bytes = data.len };
                slot.entry.setId(id);
                slot.entry.setFilename(filename);
                slot.entry.setTitle(title);
                slot.entry.setContentType("application/epub+zip");
                const n = @min(data.len, max_book_bytes);
                @memcpy(slot.payload[0..n], data[0..n]);
                slot.payload_len = n;
                Sha256.hash(data[0..n], &slot.entry.sha256, .{});
                return;
            }
        }
    }

    pub fn findPayloadByFilename(self: *const MemoryLibraryStore, name: []const u8) ?[]const u8 {
        for (&self.books) |*slot| {
            if (slot.used and std.mem.eql(u8, slot.entry.filename(), name)) {
                return slot.payload[0..slot.payload_len];
            }
        }
        return null;
    }

    fn countFn(ctx: *anyopaque) usize {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        var c: usize = 0;
        for (&self.books) |*slot| {
            if (slot.used) c += 1;
        }
        return c;
    }

    fn getBookFn(ctx: *anyopaque, index: usize, out: *traits.BookEntry) traits.StorageError!void {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        var seen: usize = 0;
        for (&self.books) |*slot| {
            if (!slot.used) continue;
            if (seen == index) {
                out.* = slot.entry;
                return;
            }
            seen += 1;
        }
        return error.NotFound;
    }

    fn beginUploadFn(
        ctx: *anyopaque,
        filename: []const u8,
        content_type: []const u8,
        _: ?u64,
    ) traits.StorageError!traits.StorageSink {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        for (&self.books, 0..) |*slot, i| {
            if (!slot.used) {
                self.active_slot = i;
                self.staging_sink = .{};
                self.staging_name_len = traits.copyBounded(&self.staging_name, filename);
                self.staging_ct_len = traits.copyBounded(&self.staging_ct, content_type);
                return .{ .ctx = self, .vtable = &upload_sink_vtable };
            }
        }
        return error.OutOfSpace;
    }

    fn deleteBookFn(ctx: *anyopaque, id: []const u8) traits.StorageError!void {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        for (&self.books) |*slot| {
            if (slot.used and std.mem.eql(u8, slot.entry.id(), id)) {
                slot.used = false;
                return;
            }
        }
        return error.NotFound;
    }

    fn uploadWriteAt(ctx: *anyopaque, offset: u64, data: []const u8) traits.StorageError!usize {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        return self.staging_sink.asSink().writeAt(offset, data);
    }

    fn uploadReadAt(ctx: *anyopaque, offset: u64, buf: []u8) traits.StorageError!usize {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        return self.staging_sink.asSink().readAt(offset, buf);
    }

    fn uploadSize(ctx: *anyopaque) u64 {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        return self.staging_sink.asSink().size();
    }

    fn uploadTruncate(ctx: *anyopaque, sz: u64) traits.StorageError!void {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        return self.staging_sink.asSink().truncate(sz);
    }

    fn uploadFlush(ctx: *anyopaque) traits.StorageError!void {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        return self.staging_sink.asSink().flush();
    }

    fn uploadCommit(ctx: *anyopaque, final_size: u64, sha256: [32]u8) traits.StorageError!void {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        const idx = self.active_slot orelse return error.CommitFailed;
        var slot = &self.books[idx];
        slot.used = true;
        slot.entry = .{ .size_bytes = final_size, .sha256 = sha256 };
        var id_buf: [32]u8 = undefined;
        const id_str = std.fmt.bufPrint(&id_buf, "bk-{d}", .{self.next_id}) catch "bk-0";
        self.next_id += 1;
        slot.entry.setId(id_str);
        slot.entry.setFilename(self.staging_name[0..self.staging_name_len]);
        slot.entry.setTitle(self.staging_name[0..self.staging_name_len]);
        slot.entry.setContentType(self.staging_ct[0..self.staging_ct_len]);
        const n = self.staging_sink.len;
        @memcpy(slot.payload[0..n], self.staging_sink.data[0..n]);
        slot.payload_len = n;
        self.active_slot = null;
    }

    fn uploadAbort(ctx: *anyopaque) void {
        const self: *MemoryLibraryStore = @ptrCast(@alignCast(ctx));
        self.staging_sink.asSink().abort();
        self.active_slot = null;
        self.aborted_uploads += 1;
    }

    const store_vtable: traits.LibraryStore.VTable = .{
        .count = countFn,
        .getBook = getBookFn,
        .beginUpload = beginUploadFn,
        .deleteBook = deleteBookFn,
    };

    const upload_sink_vtable: traits.StorageSink.VTable = .{
        .writeAt = uploadWriteAt,
        .readAt = uploadReadAt,
        .size = uploadSize,
        .truncate = uploadTruncate,
        .flush = uploadFlush,
        .commit = uploadCommit,
        .abort = uploadAbort,
    };
};

/// Bidirectional in-memory pipe connection for testing `lan_server.handleConnection`
/// with arbitrary read chunk fragmentation (including 1-byte or tiny packets).
pub const LoopbackServerConn = struct {
    req_data: []const u8,
    req_pos: usize = 0,
    max_read_chunk: usize = 64,
    resp_buf: [16384]u8 = @splat(0),
    resp_len: usize = 0,
    closed: bool = false,

    pub fn asConnection(self: *LoopbackServerConn) traits.Connection {
        return .{ .ctx = self, .vtable = &vtable };
    }

    pub fn response(self: *const LoopbackServerConn) []const u8 {
        return self.resp_buf[0..self.resp_len];
    }

    fn writeFn(ctx: *anyopaque, data: []const u8) traits.TransportError!usize {
        const self: *LoopbackServerConn = @ptrCast(@alignCast(ctx));
        const space = self.resp_buf.len - self.resp_len;
        if (space == 0) return error.IoError;
        const n = @min(space, data.len);
        @memcpy(self.resp_buf[self.resp_len .. self.resp_len + n], data[0..n]);
        self.resp_len += n;
        return n;
    }

    fn readFn(ctx: *anyopaque, out: []u8) traits.TransportError!usize {
        const self: *LoopbackServerConn = @ptrCast(@alignCast(ctx));
        if (self.req_pos >= self.req_data.len) return 0;
        const rem = self.req_data.len - self.req_pos;
        const n = @min(rem, @min(out.len, self.max_read_chunk));
        @memcpy(out[0..n], self.req_data[self.req_pos .. self.req_pos + n]);
        self.req_pos += n;
        return n;
    }

    fn closeFn(ctx: *anyopaque) void {
        const self: *LoopbackServerConn = @ptrCast(@alignCast(ctx));
        self.closed = true;
    }

    const vtable: traits.Connection.VTable = .{
        .write = writeFn,
        .read = readFn,
        .close = closeFn,
    };
};

/// In-memory HTTP/HTTPS mock server serving OPDS 1.2, Calibre Content Server,
/// Kavita, Komga, Range-capable book downloads, and fault injection.
pub const MockOpdsServer = struct {
    book_payload: []const u8,
    cover_payload: []const u8 = "\xFF\xD8\xFF\xE0FAKEJPEGCOVER\xFF\xD9",
    require_basic_auth: ?[]const u8 = null,
    require_api_key: ?[]const u8 = null,
    support_range: bool = true,
    use_chunked_feeds: bool = false,
    etag: []const u8 = "\"v1-ebook-etag\"",
    mutate_etag_after_requests: ?u32 = null,
    corrupt_byte_index: ?usize = null,
    transient_503_count: u32 = 0,
    drop_after_body_bytes: [4]usize = .{ 0, 0, 0, 0 },
    drop_schedule_len: usize = 0,
    drop_cursor: usize = 0,
    max_read_chunk: usize = 256,

    request_count: u32 = 0,
    range_requests_seen: u32 = 0,
    drops_injected: u32 = 0,
    last_scheme: ?traits.Scheme = null,

    // Single active connection slot (requests are sequential in our zero-heap client).
    req_buf: [4096]u8 = @splat(0),
    req_len: usize = 0,
    resp_buf: [24576]u8 = @splat(0),
    resp_len: usize = 0,
    resp_pos: usize = 0,
    resp_ready: bool = false,
    active_drop_at_wire_pos: ?usize = null,

    pub fn asTransport(self: *MockOpdsServer) traits.Transport {
        return .{ .ctx = self, .vtable = &transport_vt };
    }

    fn openFn(ctx: *anyopaque, ep: traits.Endpoint) traits.TransportError!traits.Connection {
        const self: *MockOpdsServer = @ptrCast(@alignCast(ctx));
        self.last_scheme = ep.scheme;
        self.req_len = 0;
        self.resp_len = 0;
        self.resp_pos = 0;
        self.resp_ready = false;
        self.active_drop_at_wire_pos = null;
        return .{ .ctx = self, .vtable = &conn_vt };
    }

    fn writeFn(ctx: *anyopaque, data: []const u8) traits.TransportError!usize {
        const self: *MockOpdsServer = @ptrCast(@alignCast(ctx));
        const space = self.req_buf.len - self.req_len;
        if (data.len > space) return error.IoError;
        @memcpy(self.req_buf[self.req_len .. self.req_len + data.len], data);
        self.req_len += data.len;
        if (std.mem.indexOf(u8, self.req_buf[0..self.req_len], "\r\n\r\n") != null) {
            self.dispatchRequest();
        }
        return data.len;
    }

    fn readFn(ctx: *anyopaque, out: []u8) traits.TransportError!usize {
        const self: *MockOpdsServer = @ptrCast(@alignCast(ctx));
        if (!self.resp_ready) return 0;
        if (self.active_drop_at_wire_pos) |drop_pos| {
            if (self.resp_pos >= drop_pos) {
                self.drops_injected += 1;
                return error.ConnectionReset;
            }
            const before_drop = drop_pos - self.resp_pos;
            const n = @min(before_drop, @min(out.len, self.max_read_chunk));
            @memcpy(out[0..n], self.resp_buf[self.resp_pos .. self.resp_pos + n]);
            self.resp_pos += n;
            return n;
        }
        if (self.resp_pos >= self.resp_len) return 0;
        const n = @min(self.resp_len - self.resp_pos, @min(out.len, self.max_read_chunk));
        @memcpy(out[0..n], self.resp_buf[self.resp_pos .. self.resp_pos + n]);
        self.resp_pos += n;
        return n;
    }

    fn closeFn(_: *anyopaque) void {}

    fn dispatchRequest(self: *MockOpdsServer) void {
        self.request_count += 1;
        self.resp_ready = true;
        const raw = self.req_buf[0..self.req_len];
        const line_end = std.mem.indexOf(u8, raw, "\r\n") orelse return;
        const req_line = raw[0..line_end];
        const sp1 = std.mem.indexOfScalar(u8, req_line, ' ') orelse return;
        const rest = req_line[sp1 + 1 ..];
        const sp2 = std.mem.indexOfScalar(u8, rest, ' ') orelse return;
        const target = rest[0..sp2];

        if (self.require_basic_auth) |expected| {
            var needle_buf: [192]u8 = undefined;
            const needle = std.fmt.bufPrint(&needle_buf, "Authorization: Basic {s}\r\n", .{expected}) catch "";
            if (std.mem.indexOf(u8, raw, needle) == null) {
                self.writeResponse(401, "Unauthorized", "text/plain", "Unauthorized");
                return;
            }
        }
        if (self.require_api_key) |expected_key| {
            var needle_buf: [192]u8 = undefined;
            const needle = std.fmt.bufPrint(&needle_buf, "X-API-Key: {s}\r\n", .{expected_key}) catch "";
            if (std.mem.indexOf(u8, raw, needle) == null) {
                self.writeResponse(401, "Unauthorized", "text/plain", "Bad API key");
                return;
            }
        }

        if (std.mem.eql(u8, target, "/opds") or std.mem.eql(u8, target, "/opds/v1.2/catalog") or
            std.mem.eql(u8, target, "/api/opds/kavita-secret-key"))
        {
            const xml =
                \\<?xml version="1.0" encoding="UTF-8"?>
                \\<feed xmlns="http://www.w3.org/2005/Atom">
                \\  <id>urn:ra8:root</id>
                \\  <title>RA8 Mock OPDS Library</title>
                \\  <link rel="self" href="/opds" type="application/atom+xml;profile=opds-catalog;kind=navigation"/>
                \\  <link rel="search" href="/opds/osd.xml" type="application/opensearchdescription+xml"/>
                \\  <entry>
                \\    <id>urn:ra8:all</id>
                \\    <title>All Books</title>
                \\    <link rel="subsection" href="/opds/books?page=1" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/>
                \\  </entry>
                \\</feed>
            ;
            self.writeFeedResponse(xml);
            return;
        }

        if (std.mem.eql(u8, target, "/opds/osd.xml")) {
            const osd =
                \\<OpenSearchDescription xmlns="http://a9.com/-/spec/opensearch/1.1/">
                \\  <ShortName>MockOPDS</ShortName>
                \\  <Url type="application/atom+xml" template="/opds/search?q={searchTerms}&amp;page={startPage?}"/>
                \\</OpenSearchDescription>
            ;
            self.writeResponse(200, "OK", "application/opensearchdescription+xml", osd);
            return;
        }

        if (std.mem.eql(u8, target, "/opds/books?page=1")) {
            var xml_buf: [2048]u8 = undefined;
            const xml = std.fmt.bufPrint(
                &xml_buf,
                "<feed xmlns=\"http://www.w3.org/2005/Atom\">" ++
                    "<id>urn:ra8:p1</id><title>All Books (Page 1)</title>" ++
                    "<link rel=\"next\" href=\"?page=2\" type=\"application/atom+xml;profile=opds-catalog;kind=acquisition\"/>" ++
                    "<entry><id>urn:book:dune</id><title>Dune</title><author><name>Frank Herbert</name></author>" ++
                    "<link rel=\"http://opds-spec.org/image/thumbnail\" href=\"/covers/dune.jpg\" type=\"image/jpeg\"/>" ++
                    "<link rel=\"http://opds-spec.org/acquisition\" href=\"/redirect/book/dune.epub\" type=\"application/epub+zip\" length=\"{d}\"/>" ++
                    "</entry></feed>",
                .{self.book_payload.len},
            ) catch return;
            self.writeFeedResponse(xml);
            return;
        }

        if (std.mem.eql(u8, target, "/opds/books?page=2")) {
            const xml =
                \\<feed xmlns="http://www.w3.org/2005/Atom">
                \\  <id>urn:ra8:p2</id><title>All Books (Page 2)</title>
                \\  <link rel="previous" href="?page=1" type="application/atom+xml;profile=opds-catalog;kind=acquisition"/>
                \\  <entry><id>urn:book:neuromancer</id><title>Neuromancer</title><author><name>William Gibson</name></author>
                \\    <link rel="http://opds-spec.org/acquisition" href="/files/dune.epub" type="application/epub+zip"/>
                \\  </entry>
                \\</feed>
            ;
            self.writeFeedResponse(xml);
            return;
        }

        if (std.mem.startsWith(u8, target, "/opds/search?q=herbert")) {
            const xml =
                \\<feed xmlns="http://www.w3.org/2005/Atom">
                \\  <id>urn:ra8:search</id><title>Search Results</title>
                \\  <entry><id>urn:book:dune</id><title>Dune</title><author><name>Frank Herbert</name></author>
                \\    <link rel="http://opds-spec.org/acquisition" href="/files/dune.epub" type="application/epub+zip"/>
                \\  </entry>
                \\</feed>
            ;
            self.writeFeedResponse(xml);
            return;
        }

        if (std.mem.startsWith(u8, target, "/ajax/search/Calibre?query=dune")) {
            self.writeResponse(200, "OK", "application/json", "{\"total_num\":1,\"book_ids\":[42]}");
            return;
        }
        if (std.mem.startsWith(u8, target, "/ajax/books/Calibre?ids=42")) {
            self.writeResponse(
                200,
                "OK",
                "application/json",
                "{\"42\":{\"title\":\"Dune\",\"authors\":[\"Frank Herbert\"],\"formats\":[\"EPUB\"],\"cover\":\"/covers/dune.jpg\"}}",
            );
            return;
        }

        if (std.mem.eql(u8, target, "/redirect/book/dune.epub")) {
            const hdr = "HTTP/1.1 302 Found\r\nLocation: /files/dune.epub\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            @memcpy(self.resp_buf[0..hdr.len], hdr);
            self.resp_len = hdr.len;
            return;
        }

        if (std.mem.eql(u8, target, "/covers/dune.jpg")) {
            self.servePayloadWithRange(raw, self.cover_payload, "image/jpeg");
            return;
        }

        if (std.mem.eql(u8, target, "/files/dune.epub") or std.mem.eql(u8, target, "/get/epub/42/Calibre")) {
            if (self.transient_503_count > 0) {
                self.transient_503_count -= 1;
                self.writeResponse(503, "Service Unavailable", "text/plain", "Try again");
                return;
            }
            self.servePayloadWithRange(raw, self.book_payload, "application/epub+zip");
            return;
        }

        self.writeResponse(404, "Not Found", "text/plain", "Not Found");
    }

    fn writeFeedResponse(self: *MockOpdsServer, xml: []const u8) void {
        if (!self.use_chunked_feeds) {
            self.writeResponse(200, "OK", "application/atom+xml", xml);
            return;
        }
        const hdr = "HTTP/1.1 200 OK\r\nContent-Type: application/atom+xml\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n";
        var pos: usize = 0;
        @memcpy(self.resp_buf[0..hdr.len], hdr);
        pos += hdr.len;
        // Split XML into 64-byte chunks to exercise chunked decoder.
        var off: usize = 0;
        while (off < xml.len) {
            const chunk_len = @min(@as(usize, 64), xml.len - off);
            const sz_hdr = std.fmt.bufPrint(self.resp_buf[pos..], "{x}\r\n", .{chunk_len}) catch return;
            pos += sz_hdr.len;
            @memcpy(self.resp_buf[pos .. pos + chunk_len], xml[off .. off + chunk_len]);
            pos += chunk_len;
            @memcpy(self.resp_buf[pos .. pos + 2], "\r\n");
            pos += 2;
            off += chunk_len;
        }
        const end = "0\r\n\r\n";
        @memcpy(self.resp_buf[pos .. pos + end.len], end);
        pos += end.len;
        self.resp_len = pos;
    }

    fn writeResponse(self: *MockOpdsServer, status: u16, reason: []const u8, ct: []const u8, body: []const u8) void {
        const hdr = std.fmt.bufPrint(
            &self.resp_buf,
            "HTTP/1.1 {d} {s}\r\nContent-Type: {s}\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n",
            .{ status, reason, ct, body.len },
        ) catch return;
        @memcpy(self.resp_buf[hdr.len .. hdr.len + body.len], body);
        self.resp_len = hdr.len + body.len;
    }

    fn servePayloadWithRange(self: *MockOpdsServer, raw_req: []const u8, payload: []const u8, ct: []const u8) void {
        var active_etag = self.etag;
        if (self.mutate_etag_after_requests) |after| {
            if (self.request_count > after) active_etag = "\"v2-mutated-etag\"";
        }

        const range_val = extractHeaderValue(raw_req, "Range:");
        if (self.support_range and range_val != null) {
            self.range_requests_seen += 1;
            const rv = range_val.?;
            if (http.asciiStartsWithIgnoreCase(rv, "bytes=")) {
                const spec = rv[6..];
                if (std.mem.indexOfScalar(u8, spec, '-')) |dash| {
                    const start = std.fmt.parseInt(usize, spec[0..dash], 10) catch 0;
                    if (start >= payload.len) {
                        const hdr = std.fmt.bufPrint(
                            &self.resp_buf,
                            "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */{d}\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                            .{payload.len},
                        ) catch return;
                        self.resp_len = hdr.len;
                        return;
                    }
                    const end_str = spec[dash + 1 ..];
                    var end = if (end_str.len == 0)
                        payload.len - 1
                    else
                        std.fmt.parseInt(usize, end_str, 10) catch payload.len - 1;
                    if (end >= payload.len) end = payload.len - 1;
                    const slice = payload[start .. end + 1];

                    const hdr = std.fmt.bufPrint(
                        &self.resp_buf,
                        "HTTP/1.1 206 Partial Content\r\nContent-Type: {s}\r\nETag: {s}\r\nAccept-Ranges: bytes\r\n" ++
                            "Content-Range: bytes {d}-{d}/{d}\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n",
                        .{ ct, active_etag, start, end, payload.len, slice.len },
                    ) catch return;
                    @memcpy(self.resp_buf[hdr.len .. hdr.len + slice.len], slice);
                    if (self.corrupt_byte_index) |cidx| {
                        if (cidx >= start and cidx <= end) {
                            self.resp_buf[hdr.len + (cidx - start)] ^= 0xFF;
                        }
                    }
                    self.resp_len = hdr.len + slice.len;
                    if (self.drop_cursor < self.drop_schedule_len) {
                        const drop_after = self.drop_after_body_bytes[self.drop_cursor];
                        self.drop_cursor += 1;
                        if (drop_after < slice.len) {
                            self.active_drop_at_wire_pos = hdr.len + drop_after;
                        }
                    }
                    return;
                }
            }
        }

        // Full 200 OK fallback (when server ignores Range).
        const hdr = std.fmt.bufPrint(
            &self.resp_buf,
            "HTTP/1.1 200 OK\r\nContent-Type: {s}\r\nETag: {s}\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n",
            .{ ct, active_etag, payload.len },
        ) catch return;
        @memcpy(self.resp_buf[hdr.len .. hdr.len + payload.len], payload);
        self.resp_len = hdr.len + payload.len;
    }

    const transport_vt: traits.Transport.VTable = .{ .open = openFn };
    const conn_vt: traits.Connection.VTable = .{ .write = writeFn, .read = readFn, .close = closeFn };
};

/// Stateful in-memory HTTPS KOSync server supporting users, reading progress,
/// and bookmarks endpoints for end-to-end bi-directional sync tests.
pub const MockKosyncServer = struct {
    const UserSlot = struct {
        used: bool = false,
        user: [64]u8 = @splat(0),
        user_len: usize = 0,
        key: [64]u8 = @splat(0),
        key_len: usize = 0,
    };
    const ProgressSlot = struct {
        used: bool = false,
        record: kosync.ProgressRecord = .{},
    };
    const BookmarkDocSlot = struct {
        used: bool = false,
        doc: [128]u8 = @splat(0),
        doc_len: usize = 0,
        bookmarks: [16]kosync.BookmarkRecord = @splat(.{}),
        count: usize = 0,
    };

    users: [4]UserSlot = @splat(.{}),
    progress_slots: [4]ProgressSlot = @splat(.{}),
    bookmark_slots: [4]BookmarkDocSlot = @splat(.{}),
    server_clock: i64 = 1730001000,
    put_progress_calls: u32 = 0,
    get_progress_calls: u32 = 0,
    require_https: bool = true,

    req_buf: [4096]u8 = @splat(0),
    req_len: usize = 0,
    resp_buf: [8192]u8 = @splat(0),
    resp_len: usize = 0,
    resp_pos: usize = 0,
    resp_ready: bool = false,

    pub fn asTransport(self: *MockKosyncServer) traits.Transport {
        return .{ .ctx = self, .vtable = &transport_vt };
    }

    fn openFn(ctx: *anyopaque, ep: traits.Endpoint) traits.TransportError!traits.Connection {
        const self: *MockKosyncServer = @ptrCast(@alignCast(ctx));
        if (self.require_https and ep.scheme != .https) return error.UnsupportedScheme;
        self.req_len = 0;
        self.resp_len = 0;
        self.resp_pos = 0;
        self.resp_ready = false;
        return .{ .ctx = self, .vtable = &conn_vt };
    }

    fn writeFn(ctx: *anyopaque, data: []const u8) traits.TransportError!usize {
        const self: *MockKosyncServer = @ptrCast(@alignCast(ctx));
        const space = self.req_buf.len - self.req_len;
        if (data.len > space) return error.IoError;
        @memcpy(self.req_buf[self.req_len .. self.req_len + data.len], data);
        self.req_len += data.len;
        if (std.mem.indexOf(u8, self.req_buf[0..self.req_len], "\r\n\r\n")) |hdr_end| {
            const cl_str = extractHeaderValue(self.req_buf[0..hdr_end], "Content-Length:");
            const expected_body = if (cl_str) |s| std.fmt.parseInt(usize, s, 10) catch 0 else 0;
            if (self.req_len >= hdr_end + 4 + expected_body) {
                self.dispatch(self.req_buf[0..hdr_end], self.req_buf[hdr_end + 4 .. hdr_end + 4 + expected_body]);
            }
        }
        return data.len;
    }

    fn readFn(ctx: *anyopaque, out: []u8) traits.TransportError!usize {
        const self: *MockKosyncServer = @ptrCast(@alignCast(ctx));
        if (!self.resp_ready or self.resp_pos >= self.resp_len) return 0;
        const n = @min(out.len, self.resp_len - self.resp_pos);
        @memcpy(out[0..n], self.resp_buf[self.resp_pos .. self.resp_pos + n]);
        self.resp_pos += n;
        return n;
    }

    fn closeFn(_: *anyopaque) void {}

    fn dispatch(self: *MockKosyncServer, hdrs: []const u8, body: []const u8) void {
        self.resp_ready = true;
        const line_end = std.mem.indexOf(u8, hdrs, "\r\n") orelse hdrs.len;
        const req_line = hdrs[0..line_end];
        const sp1 = std.mem.indexOfScalar(u8, req_line, ' ') orelse return;
        const method = req_line[0..sp1];
        const rest = req_line[sp1 + 1 ..];
        const sp2 = std.mem.indexOfScalar(u8, rest, ' ') orelse return;
        const path = rest[0..sp2];

        if (std.mem.eql(u8, method, "POST") and std.mem.eql(u8, path, "/users/create")) {
            const u = extractSimpleJsonStr(body, "\"username\"") orelse {
                self.writeResp(400, "Bad Request", "{\"message\":\"bad\"}");
                return;
            };
            const p = extractSimpleJsonStr(body, "\"password\"") orelse {
                self.writeResp(400, "Bad Request", "{\"message\":\"bad\"}");
                return;
            };
            for (&self.users) |*slot| {
                if (slot.used and std.mem.eql(u8, slot.user[0..slot.user_len], u)) {
                    self.writeResp(402, "Payment Required", "{\"message\":\"Username is already registered.\"}");
                    return;
                }
            }
            for (&self.users) |*slot| {
                if (!slot.used) {
                    slot.used = true;
                    slot.user_len = traits.copyBounded(&slot.user, u);
                    slot.key_len = traits.copyBounded(&slot.key, p);
                    self.writeResp(201, "Created", "{\"username\":\"ok\"}");
                    return;
                }
            }
            self.writeResp(500, "Error", "{}");
            return;
        }

        const auth_u = extractHeaderValue(hdrs, "x-auth-user:") orelse "";
        const auth_k = extractHeaderValue(hdrs, "x-auth-key:") orelse "";
        if (!self.isAuthed(auth_u, auth_k)) {
            self.writeResp(401, "Unauthorized", "{\"message\":\"Unauthorized\"}");
            return;
        }

        if (std.mem.eql(u8, method, "GET") and std.mem.eql(u8, path, "/users/auth")) {
            self.writeResp(200, "OK", "{\"authorized\":\"OK\"}");
            return;
        }

        if (std.mem.eql(u8, method, "PUT") and std.mem.eql(u8, path, "/syncs/progress")) {
            self.put_progress_calls += 1;
            var rec = kosync.decodeProgressJson(body, "") catch {
                self.writeResp(400, "Bad Request", "{}");
                return;
            };
            if (rec.timestamp == 0) {
                self.server_clock += 10;
                rec.timestamp = self.server_clock;
            }
            self.upsertProgress(rec);
            var out: [256]u8 = undefined;
            const resp = std.fmt.bufPrint(&out, "{{\"document\":\"{s}\",\"timestamp\":{d}}}", .{
                rec.document(),
                rec.timestamp,
            }) catch return;
            self.writeResp(200, "OK", resp);
            return;
        }

        if (std.mem.eql(u8, method, "GET") and std.mem.startsWith(u8, path, "/syncs/progress/")) {
            self.get_progress_calls += 1;
            const doc = path["/syncs/progress/".len..];
            if (self.findProgress(doc)) |rec| {
                var out: [768]u8 = undefined;
                const resp = kosync.encodeProgressJson(rec, rec.device(), rec.deviceId(), &out) catch return;
                self.writeResp(200, "OK", resp);
            } else {
                self.writeResp(200, "OK", "{}");
            }
            return;
        }

        if (std.mem.startsWith(u8, path, "/syncs/bookmarks/")) {
            const doc = path["/syncs/bookmarks/".len..];
            if (std.mem.eql(u8, method, "GET")) {
                if (self.findBookmarkSlot(doc)) |slot| {
                    var out: [4096]u8 = undefined;
                    const resp = kosync.encodeBookmarksJson(doc, slot.bookmarks[0..slot.count], &out) catch return;
                    self.writeResp(200, "OK", resp);
                } else {
                    self.writeResp(200, "OK", "{\"bookmarks\":[]}");
                }
                return;
            }
            if (std.mem.eql(u8, method, "PUT")) {
                var tmp: [16]kosync.BookmarkRecord = undefined;
                const n = kosync.decodeBookmarksJson(body, &tmp) catch {
                    self.writeResp(400, "Bad Request", "{}");
                    return;
                };
                self.upsertBookmarks(doc, tmp[0..n]);
                self.writeResp(200, "OK", "{\"ok\":true}");
                return;
            }
        }

        self.writeResp(404, "Not Found", "{}");
    }

    fn isAuthed(self: *const MockKosyncServer, u: []const u8, k: []const u8) bool {
        for (&self.users) |*slot| {
            if (slot.used and std.mem.eql(u8, slot.user[0..slot.user_len], u) and
                std.mem.eql(u8, slot.key[0..slot.key_len], k))
            {
                return true;
            }
        }
        return false;
    }

    fn findProgress(self: *const MockKosyncServer, doc: []const u8) ?kosync.ProgressRecord {
        for (&self.progress_slots) |*slot| {
            if (slot.used and std.mem.eql(u8, slot.record.document(), doc)) return slot.record;
        }
        return null;
    }

    fn upsertProgress(self: *MockKosyncServer, rec: kosync.ProgressRecord) void {
        for (&self.progress_slots) |*slot| {
            if (slot.used and std.mem.eql(u8, slot.record.document(), rec.document())) {
                slot.record = rec;
                return;
            }
        }
        for (&self.progress_slots) |*slot| {
            if (!slot.used) {
                slot.used = true;
                slot.record = rec;
                return;
            }
        }
    }

    fn findBookmarkSlot(self: *MockKosyncServer, doc: []const u8) ?*BookmarkDocSlot {
        for (&self.bookmark_slots) |*slot| {
            if (slot.used and std.mem.eql(u8, slot.doc[0..slot.doc_len], doc)) return slot;
        }
        return null;
    }

    fn upsertBookmarks(self: *MockKosyncServer, doc: []const u8, items: []const kosync.BookmarkRecord) void {
        if (self.findBookmarkSlot(doc)) |slot| {
            const n = @min(items.len, slot.bookmarks.len);
            @memcpy(slot.bookmarks[0..n], items[0..n]);
            slot.count = n;
            return;
        }
        for (&self.bookmark_slots) |*slot| {
            if (!slot.used) {
                slot.used = true;
                slot.doc_len = traits.copyBounded(&slot.doc, doc);
                const n = @min(items.len, slot.bookmarks.len);
                @memcpy(slot.bookmarks[0..n], items[0..n]);
                slot.count = n;
                return;
            }
        }
    }

    fn writeResp(self: *MockKosyncServer, status: u16, reason: []const u8, body: []const u8) void {
        const hdr = std.fmt.bufPrint(
            &self.resp_buf,
            "HTTP/1.1 {d} {s}\r\nContent-Type: application/json\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n",
            .{ status, reason, body.len },
        ) catch return;
        @memcpy(self.resp_buf[hdr.len .. hdr.len + body.len], body);
        self.resp_len = hdr.len + body.len;
    }

    const transport_vt: traits.Transport.VTable = .{ .open = openFn };
    const conn_vt: traits.Connection.VTable = .{ .write = writeFn, .read = readFn, .close = closeFn };
};

fn extractHeaderValue(raw_headers: []const u8, prefix: []const u8) ?[]const u8 {
    var lines = std.mem.splitSequence(u8, raw_headers, "\r\n");
    while (lines.next()) |line| {
        if (http.asciiStartsWithIgnoreCase(line, prefix)) {
            return http.trimHttpWs(line[prefix.len..]);
        }
    }
    return null;
}

fn extractSimpleJsonStr(json: []const u8, key: []const u8) ?[]const u8 {
    const k = std.mem.indexOf(u8, json, key) orelse return null;
    const colon = std.mem.indexOfScalarPos(u8, json, k + key.len, ':') orelse return null;
    const q1 = std.mem.indexOfScalarPos(u8, json, colon + 1, '"') orelse return null;
    const q2 = std.mem.indexOfScalarPos(u8, json, q1 + 1, '"') orelse return null;
    return json[q1 + 1 .. q2];
}
