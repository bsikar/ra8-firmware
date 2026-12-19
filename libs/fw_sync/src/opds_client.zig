//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1789: Calibre Content Server, Kavita, Komga, and generic OPDS 1.2
//! HTTP/HTTPS client over pluggable `Transport`, streaming book acquisitions
//! and covers directly into `StorageSink` via the resumable downloader.

const std = @import("std");
const traits = @import("traits.zig");
const http = @import("http.zig");
const opds = @import("opds.zig");
const downloader = @import("downloader.zig");

pub const ClientError = http.HttpError || opds.OpdsError || downloader.DownloadError || error{
    MissingLink,
    NoAcquisitionLink,
    NoCoverLink,
    NoSearchLink,
    MalformedJson,
    Unauthorized,
};

/// Server integration profile determining root catalog path and API helpers.
pub const ServerFlavor = enum {
    generic_opds,
    calibre,
    kavita,
    komga,
};

/// Client configuration bound to a single OPDS / Calibre server.
pub const ClientConfig = struct {
    base_url: []const u8,
    flavor: ServerFlavor = .generic_opds,
    auth: traits.AuthConfig = .none,
    kavita_api_key: ?[]const u8 = null,
    max_redirects: u8 = 5,
    require_tls: bool = false,
    user_agent: []const u8 = "RA8-OPDS-Client/1.0",
    clock: ?traits.Clock = null,
};

/// Parsed feed paired with its canonical resolved URL (after any redirects).
pub const FeedResponse = struct {
    feed: opds.ParsedFeed = .{},
    url_buf: [512]u8 = @splat(0),
    url_len: usize = 0,

    pub fn finalUrl(self: *const FeedResponse) []const u8 {
        return self.url_buf[0..self.url_len];
    }
};

/// Lightweight Calibre Content Server `/ajax/search` & `/ajax/books` record.
pub const CalibreBook = struct {
    id: u64 = 0,
    title: []const u8 = "",
    author: []const u8 = "",
    primary_format: []const u8 = "",
    cover_path: []const u8 = "",
};

/// Stateful OPDS / Calibre / Kavita / Komga client facade (zero heap).
pub const OpdsClient = struct {
    transport: traits.Transport,
    cfg: ClientConfig,

    pub fn init(transport: traits.Transport, cfg: ClientConfig) OpdsClient {
        return .{ .transport = transport, .cfg = cfg };
    }

    /// Build the default catalog root URL for the configured server flavor.
    pub fn rootCatalogUrl(self: *const OpdsClient, out: []u8) ClientError![]const u8 {
        const base = std.mem.trimEnd(u8, self.cfg.base_url, "/");
        return switch (self.cfg.flavor) {
            .generic_opds => copyToBuf(base, out),
            .calibre => if (http.asciiContainsIgnoreCase(base, "/opds"))
                copyToBuf(base, out)
            else
                std.fmt.bufPrint(out, "{s}/opds", .{base}) catch return error.BufferTooSmall,
            .kavita => if (self.cfg.kavita_api_key) |key|
                (if (http.asciiContainsIgnoreCase(base, "/api/opds"))
                    copyToBuf(base, out)
                else
                    std.fmt.bufPrint(out, "{s}/api/opds/{s}", .{ base, key }) catch return error.BufferTooSmall)
            else
                copyToBuf(base, out),
            .komga => if (http.asciiContainsIgnoreCase(base, "/opds"))
                copyToBuf(base, out)
            else
                std.fmt.bufPrint(out, "{s}/opds/v1.2/catalog", .{base}) catch return error.BufferTooSmall,
        };
    }

    /// Fetch and parse the configured server's root OPDS catalog feed.
    pub fn fetchRootFeed(
        self: *const OpdsClient,
        io_buf: []u8,
        xml_buf: []u8,
        arena_buf: []u8,
        out_entries: []opds.Entry,
    ) ClientError!FeedResponse {
        var root_buf: [512]u8 = undefined;
        const root_url = try self.rootCatalogUrl(&root_buf);
        return self.fetchFeed(root_url, io_buf, xml_buf, arena_buf, out_entries);
    }

    /// Fetch and parse an OPDS feed at absolute URL or relative path.
    pub fn fetchFeed(
        self: *const OpdsClient,
        url_or_href: []const u8,
        io_buf: []u8,
        xml_buf: []u8,
        arena_buf: []u8,
        out_entries: []opds.Entry,
    ) ClientError!FeedResponse {
        var resolved_buf: [512]u8 = undefined;
        const start_url = try self.resolveAgainstBase(url_or_href, &resolved_buf);

        var final_url_buf: [512]u8 = undefined;
        const fetched = try self.getBodyWithRedirects(
            start_url,
            "application/atom+xml, application/xml, */*;q=0.5",
            io_buf,
            xml_buf,
            &final_url_buf,
        );

        const parsed = try opds.parseFeed(fetched.body, arena_buf, out_entries);
        var resp: FeedResponse = .{ .feed = parsed };
        resp.url_len = traits.copyBounded(&resp.url_buf, fetched.final_url);
        return resp;
    }

    /// Follow a feed's `rel="next"` pagination link.
    pub fn fetchNextPage(
        self: *const OpdsClient,
        prev: *const FeedResponse,
        io_buf: []u8,
        xml_buf: []u8,
        arena_buf: []u8,
        out_entries: []opds.Entry,
    ) ClientError!FeedResponse {
        if (prev.feed.meta.links.next_href.len == 0) return error.MissingLink;
        const base = try http.parseUrl(prev.finalUrl());
        var next_buf: [512]u8 = undefined;
        const next_url = try http.resolveUrl(base, prev.feed.meta.links.next_href, &next_buf);
        return self.fetchFeed(next_url, io_buf, xml_buf, arena_buf, out_entries);
    }

    /// Follow a feed's `rel="previous"` pagination link.
    pub fn fetchPrevPage(
        self: *const OpdsClient,
        prev: *const FeedResponse,
        io_buf: []u8,
        xml_buf: []u8,
        arena_buf: []u8,
        out_entries: []opds.Entry,
    ) ClientError!FeedResponse {
        if (prev.feed.meta.links.prev_href.len == 0) return error.MissingLink;
        const base = try http.parseUrl(prev.finalUrl());
        var prev_buf: [512]u8 = undefined;
        const prev_url = try http.resolveUrl(base, prev.feed.meta.links.prev_href, &prev_buf);
        return self.fetchFeed(prev_url, io_buf, xml_buf, arena_buf, out_entries);
    }

    /// Resolve a feed's OpenSearch URL template, fetching and parsing the
    /// `<OpenSearchDescription>` document when `rel="search"` points to one.
    pub fn discoverSearchTemplate(
        self: *const OpdsClient,
        feed_resp: *const FeedResponse,
        io_buf: []u8,
        xml_buf: []u8,
        arena_buf: []u8,
        out_template: []u8,
    ) ClientError![]const u8 {
        const search_href = feed_resp.feed.meta.links.search_href;
        if (search_href.len == 0) return error.NoSearchLink;

        const base = try http.parseUrl(feed_resp.finalUrl());
        var resolved_buf: [512]u8 = undefined;
        const resolved = try http.resolveUrl(base, search_href, &resolved_buf);

        if (!feed_resp.feed.meta.links.isOpenSearchDescription()) {
            return copyToBuf(resolved, out_template);
        }

        var final_buf: [512]u8 = undefined;
        const fetched = try self.getBodyWithRedirects(
            resolved,
            "application/opensearchdescription+xml, application/xml",
            io_buf,
            xml_buf,
            &final_buf,
        );
        const osd = try opds.parseOpenSearchDescription(fetched.body, arena_buf);
        const osd_base = try http.parseUrl(fetched.final_url);
        return http.resolveUrl(osd_base, osd.template, out_template);
    }

    /// Execute an OpenSearch query against `template` and parse results.
    pub fn searchOpds(
        self: *const OpdsClient,
        template: []const u8,
        query: []const u8,
        start_page: ?u32,
        count: ?u32,
        io_buf: []u8,
        xml_buf: []u8,
        arena_buf: []u8,
        out_entries: []opds.Entry,
    ) ClientError!FeedResponse {
        var url_buf: [512]u8 = undefined;
        const expanded = try opds.expandSearchTemplate(template, query, start_page, count, &url_buf);
        return self.fetchFeed(expanded, io_buf, xml_buf, arena_buf, out_entries);
    }

    /// Stream an entry's preferred acquisition link into `sink` using the
    /// resumable Range + SHA-256 downloader.
    pub fn downloadBook(
        self: *const OpdsClient,
        feed_resp: *const FeedResponse,
        entry: *const opds.Entry,
        preferred_media_types: []const []const u8,
        sink: traits.StorageSink,
        dl_cfg_in: downloader.DownloadConfig,
        io_buf: []u8,
    ) ClientError!downloader.DownloadResult {
        const acq = entry.preferredAcquisition(preferred_media_types) orelse return error.NoAcquisitionLink;
        const base = try http.parseUrl(feed_resp.finalUrl());
        var url_buf: [512]u8 = undefined;
        const full_url = try http.resolveUrl(base, acq.href, &url_buf);

        var dl_cfg = dl_cfg_in;
        if (dl_cfg.auth == .none) dl_cfg.auth = self.cfg.auth;
        if (dl_cfg.clock == null) dl_cfg.clock = self.cfg.clock;
        if (self.cfg.require_tls) dl_cfg.require_tls = true;
        if (dl_cfg.expected_size == null) dl_cfg.expected_size = acq.length;
        return downloader.downloadToSink(self.transport, full_url, sink, dl_cfg, io_buf);
    }

    /// Stream an entry's cover or thumbnail image into `sink`.
    pub fn downloadCover(
        self: *const OpdsClient,
        feed_resp: *const FeedResponse,
        entry: *const opds.Entry,
        prefer_thumbnail: bool,
        sink: traits.StorageSink,
        dl_cfg_in: downloader.DownloadConfig,
        io_buf: []u8,
    ) ClientError!downloader.DownloadResult {
        const href = if (prefer_thumbnail and entry.thumbnail_href.len > 0)
            entry.thumbnail_href
        else if (entry.cover_href.len > 0)
            entry.cover_href
        else if (entry.thumbnail_href.len > 0)
            entry.thumbnail_href
        else
            return error.NoCoverLink;

        const base = try http.parseUrl(feed_resp.finalUrl());
        var url_buf: [512]u8 = undefined;
        const full_url = try http.resolveUrl(base, href, &url_buf);

        var dl_cfg = dl_cfg_in;
        if (dl_cfg.auth == .none) dl_cfg.auth = self.cfg.auth;
        if (dl_cfg.clock == null) dl_cfg.clock = self.cfg.clock;
        if (self.cfg.require_tls) dl_cfg.require_tls = true;
        return downloader.downloadToSink(self.transport, full_url, sink, dl_cfg, io_buf);
    }

    /// Build a Calibre Content Server book download URL (`/get/{fmt}/{id}/{lib}`).
    pub fn calibreDownloadUrl(
        self: *const OpdsClient,
        library_id: []const u8,
        book_id: u64,
        format: []const u8,
        out: []u8,
    ) ClientError![]const u8 {
        const base = std.mem.trimEnd(u8, self.cfg.base_url, "/");
        return std.fmt.bufPrint(out, "{s}/get/{s}/{d}/{s}", .{ base, format, book_id, library_id }) catch
            return error.BufferTooSmall;
    }

    /// Query Calibre Content Server `/ajax/search` + `/ajax/books` metadata
    /// JSON endpoint for book IDs and download metadata (zero heap).
    pub fn searchCalibreAjax(
        self: *const OpdsClient,
        library_id: []const u8,
        query: []const u8,
        limit: u32,
        io_buf: []u8,
        json_buf: []u8,
        arena_buf: []u8,
        out_books: []CalibreBook,
    ) ClientError!usize {
        var enc_q: [256]u8 = undefined;
        const q_encoded = try http.urlEncode(query, &enc_q);
        const base = std.mem.trimEnd(u8, self.cfg.base_url, "/");

        var search_url_buf: [512]u8 = undefined;
        const search_url = std.fmt.bufPrint(
            &search_url_buf,
            "{s}/ajax/search/{s}?query={s}&num={d}",
            .{ base, library_id, q_encoded, limit },
        ) catch return error.BufferTooSmall;

        var final_buf: [512]u8 = undefined;
        const sr = try self.getBodyWithRedirects(search_url, "application/json", io_buf, json_buf, &final_buf);

        var ids: [32]u64 = undefined;
        const id_count = parseCalibreBookIds(sr.body, ids[0..@min(ids.len, out_books.len)]);
        if (id_count == 0) return 0;

        // Fetch metadata for discovered IDs via `/ajax/books/{library}?ids=...`.
        var ids_param_buf: [256]u8 = undefined;
        var pos: usize = 0;
        for (ids[0..id_count], 0..) |bid, idx| {
            const sep: []const u8 = if (idx == 0) "" else ",";
            const part = std.fmt.bufPrint(ids_param_buf[pos..], "{s}{d}", .{ sep, bid }) catch
                return error.BufferTooSmall;
            pos += part.len;
        }

        var meta_url_buf: [512]u8 = undefined;
        const meta_url = std.fmt.bufPrint(
            &meta_url_buf,
            "{s}/ajax/books/{s}?ids={s}",
            .{ base, library_id, ids_param_buf[0..pos] },
        ) catch return error.BufferTooSmall;

        const mr = try self.getBodyWithRedirects(meta_url, "application/json", io_buf, json_buf, &final_buf);
        var arena = opds.TextArena.init(arena_buf);
        return parseCalibreBooksJson(mr.body, ids[0..id_count], &arena, out_books);
    }

    const FetchedBody = struct {
        body: []const u8,
        final_url: []const u8,
    };

    fn getBodyWithRedirects(
        self: *const OpdsClient,
        start_url: []const u8,
        accept: []const u8,
        io_buf: []u8,
        body_buf: []u8,
        final_url_buf: []u8,
    ) ClientError!FetchedBody {
        if (start_url.len > final_url_buf.len) return error.BufferTooSmall;
        @memcpy(final_url_buf[0..start_url.len], start_url);
        var url_len: usize = start_url.len;

        var redirects: u8 = 0;
        while (true) {
            const parsed = try http.parseUrl(final_url_buf[0..url_len]);
            if (self.cfg.require_tls and parsed.scheme != .https) return error.InsecureScheme;

            const hdrs = [_]traits.Header{.{ .name = "Accept", .value = accept }};
            var reader = try http.sendRequest(self.transport, .{
                .method = "GET",
                .url = parsed,
                .auth = self.cfg.auth,
                .extra_headers = &hdrs,
                .user_agent = self.cfg.user_agent,
            }, io_buf);
            defer reader.close();

            if (reader.head.isRedirect()) {
                const loc = reader.head.location() orelse return error.HttpStatusError;
                if (redirects >= self.cfg.max_redirects) return error.TooManyRedirects;
                var next_buf: [512]u8 = undefined;
                const resolved = try http.resolveUrl(parsed, loc, &next_buf);
                if (resolved.len > final_url_buf.len) return error.BufferTooSmall;
                @memcpy(final_url_buf[0..resolved.len], resolved);
                url_len = resolved.len;
                redirects += 1;
                continue;
            }
            if (reader.head.status_code == 401 or reader.head.status_code == 403) {
                return error.Unauthorized;
            }
            if (reader.head.status_code < 200 or reader.head.status_code >= 300) {
                return error.HttpStatusError;
            }

            const body = try reader.readAllBody(body_buf);
            return .{
                .body = body,
                .final_url = final_url_buf[0..url_len],
            };
        }
    }

    fn resolveAgainstBase(self: *const OpdsClient, url_or_href: []const u8, out: []u8) ClientError![]const u8 {
        if (http.asciiStartsWithIgnoreCase(url_or_href, "http://") or
            http.asciiStartsWithIgnoreCase(url_or_href, "https://"))
        {
            return copyToBuf(url_or_href, out);
        }
        const base = try http.parseUrl(self.cfg.base_url);
        return http.resolveUrl(base, url_or_href, out);
    }
};

fn copyToBuf(src: []const u8, out: []u8) ClientError![]const u8 {
    if (src.len > out.len) return error.BufferTooSmall;
    @memcpy(out[0..src.len], src);
    return out[0..src.len];
}

/// Extract numeric IDs from `"book_ids": [1, 2, 3]` in Calibre AJAX JSON.
pub fn parseCalibreBookIds(json: []const u8, out: []u64) usize {
    const key = "\"book_ids\"";
    const key_idx = std.mem.indexOf(u8, json, key) orelse return 0;
    const lb = std.mem.indexOfScalarPos(u8, json, key_idx + key.len, '[') orelse return 0;
    const rb = std.mem.indexOfScalarPos(u8, json, lb + 1, ']') orelse return 0;
    const list = json[lb + 1 .. rb];

    var count: usize = 0;
    var it = std.mem.splitScalar(u8, list, ',');
    while (it.next()) |item| {
        if (count >= out.len) break;
        const trimmed = std.mem.trim(u8, item, " \t\r\n");
        if (trimmed.len == 0) continue;
        if (std.fmt.parseInt(u64, trimmed, 10)) |id| {
            out[count] = id;
            count += 1;
        } else |_| {}
    }
    return count;
}

fn parseCalibreBooksJson(
    json: []const u8,
    ids: []const u64,
    arena: *opds.TextArena,
    out_books: []CalibreBook,
) ClientError!usize {
    var count: usize = 0;
    for (ids) |bid| {
        if (count >= out_books.len) break;
        var key_buf: [32]u8 = undefined;
        const id_key = std.fmt.bufPrint(&key_buf, "\"{d}\"", .{bid}) catch continue;
        const id_pos = std.mem.indexOf(u8, json, id_key) orelse continue;
        const obj_start = std.mem.indexOfScalarPos(u8, json, id_pos + id_key.len, '{') orelse continue;
        const obj_end = findMatchingBrace(json, obj_start) orelse continue;
        const obj = json[obj_start .. obj_end + 1];

        var book: CalibreBook = .{ .id = bid };
        if (extractJsonString(obj, "\"title\"")) |t| book.title = try arena.allocCopy(t);
        if (extractJsonString(obj, "\"cover\"")) |c| book.cover_path = try arena.allocCopy(c);
        if (extractFirstArrayString(obj, "\"authors\"")) |a| book.author = try arena.allocCopy(a);
        if (extractFirstArrayString(obj, "\"formats\"")) |f| book.primary_format = try arena.allocCopy(f);
        out_books[count] = book;
        count += 1;
    }
    return count;
}

fn findMatchingBrace(src: []const u8, open_idx: usize) ?usize {
    var depth: usize = 0;
    var in_str = false;
    var esc = false;
    var i = open_idx;
    while (i < src.len) : (i += 1) {
        const c = src[i];
        if (in_str) {
            if (esc) {
                esc = false;
            } else if (c == '\\') {
                esc = true;
            } else if (c == '"') {
                in_str = false;
            }
            continue;
        }
        if (c == '"') {
            in_str = true;
        } else if (c == '{') {
            depth += 1;
        } else if (c == '}') {
            depth -= 1;
            if (depth == 0) return i;
        }
    }
    return null;
}

fn extractJsonString(obj: []const u8, key_quoted: []const u8) ?[]const u8 {
    const kpos = std.mem.indexOf(u8, obj, key_quoted) orelse return null;
    const colon = std.mem.indexOfScalarPos(u8, obj, kpos + key_quoted.len, ':') orelse return null;
    var i = colon + 1;
    while (i < obj.len and (obj[i] == ' ' or obj[i] == '\t' or obj[i] == '\r' or obj[i] == '\n')) : (i += 1) {}
    if (i >= obj.len or obj[i] != '"') return null;
    i += 1;
    const start = i;
    while (i < obj.len) : (i += 1) {
        if (obj[i] == '\\') {
            i += 1;
            continue;
        }
        if (obj[i] == '"') return obj[start..i];
    }
    return null;
}

fn extractFirstArrayString(obj: []const u8, key_quoted: []const u8) ?[]const u8 {
    const kpos = std.mem.indexOf(u8, obj, key_quoted) orelse return null;
    const lb = std.mem.indexOfScalarPos(u8, obj, kpos + key_quoted.len, '[') orelse return null;
    const rb = std.mem.indexOfScalarPos(u8, obj, lb + 1, ']') orelse return null;
    const slice = obj[lb + 1 .. rb];
    const q1 = std.mem.indexOfScalar(u8, slice, '"') orelse return null;
    const q2 = std.mem.indexOfScalarPos(u8, slice, q1 + 1, '"') orelse return null;
    return slice[q1 + 1 .. q2];
}

// --- tests ---

test "OpdsClient builds flavor-specific root catalog URLs" {
    const Dummy = struct {
        fn openFn(_: *anyopaque, _: traits.Endpoint) traits.TransportError!traits.Connection {
            return error.ConnectFailed;
        }
        const vt: traits.Transport.VTable = .{ .open = openFn };
    };
    var d: Dummy = .{};
    const tr: traits.Transport = .{ .ctx = &d, .vtable = &Dummy.vt };

    var buf: [256]u8 = undefined;
    const cal = OpdsClient.init(tr, .{ .base_url = "http://192.168.1.5:8080", .flavor = .calibre });
    try std.testing.expectEqualStrings("http://192.168.1.5:8080/opds", try cal.rootCatalogUrl(&buf));

    const kav = OpdsClient.init(tr, .{
        .base_url = "https://kavita.lan:5000",
        .flavor = .kavita,
        .kavita_api_key = "abc-123",
    });
    try std.testing.expectEqualStrings("https://kavita.lan:5000/api/opds/abc-123", try kav.rootCatalogUrl(&buf));

    const kom = OpdsClient.init(tr, .{ .base_url = "https://komga.lan", .flavor = .komga });
    try std.testing.expectEqualStrings("https://komga.lan/opds/v1.2/catalog", try kom.rootCatalogUrl(&buf));
}

test "parseCalibreBookIds and parseCalibreBooksJson extract metadata without heap" {
    const search_json = "{\"total_num\":2,\"book_ids\":[101, 202]}";
    var ids: [4]u64 = undefined;
    try std.testing.expectEqual(@as(usize, 2), parseCalibreBookIds(search_json, &ids));
    try std.testing.expectEqual(@as(u64, 101), ids[0]);
    try std.testing.expectEqual(@as(u64, 202), ids[1]);

    const books_json =
        \\{"101":{"title":"Snow Crash","authors":["Neal Stephenson"],"formats":["EPUB","MOBI"],"cover":"/get/cover/101/Calibre"},
        \\ "202":{"title":"Neuromancer","authors":["William Gibson"],"formats":["PDF"],"cover":"/get/cover/202/Calibre"}}
    ;
    var arena_buf: [512]u8 = undefined;
    var arena = opds.TextArena.init(&arena_buf);
    var books: [4]CalibreBook = undefined;
    const n = try parseCalibreBooksJson(books_json, ids[0..2], &arena, &books);
    try std.testing.expectEqual(@as(usize, 2), n);
    try std.testing.expectEqualStrings("Snow Crash", books[0].title);
    try std.testing.expectEqualStrings("Neal Stephenson", books[0].author);
    try std.testing.expectEqualStrings("EPUB", books[0].primary_format);
    try std.testing.expectEqualStrings("Neuromancer", books[1].title);
}
