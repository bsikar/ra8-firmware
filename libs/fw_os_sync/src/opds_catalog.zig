//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap OPDS 1.2 paginated catalog browser, RFC 3986 URL-safe search query
//! builder, acquisition MIME filter (.epub/.cbz/.pdf/.flac), and bounded
//! download queue with SD free-space guard and exponential retry backoff.

const std = @import("std");
const sync_queue = @import("sync_queue.zig");

pub const Error = error{
    BufferTooSmall,
    UnsafeQuery,
    UnsupportedFormat,
    InvalidFeed,
    QueueFull,
    AlreadyQueued,
    InsufficientSdSpace,
    HistoryEmpty,
    HistoryFull,
    UrlTooLong,
};

pub const max_page_entries: usize = 16;
pub const max_history_depth: usize = 8;
pub const max_id_len: usize = 64;
pub const max_title_len: usize = 96;
pub const max_author_len: usize = 64;
pub const max_href_len: usize = 160;

/// Supported OPDS acquisition media formats.
pub const AcquisitionFormat = enum(u8) {
    epub = 0,
    cbz = 1,
    pdf = 2,
    flac = 3,

    pub fn extension(self: AcquisitionFormat) []const u8 {
        return switch (self) {
            .epub => ".epub",
            .cbz => ".cbz",
            .pdf => ".pdf",
            .flac => ".flac",
        };
    }

    /// Maps an OPDS `<link type="...">` MIME string (stripping optional `;params`)
    /// to a supported `AcquisitionFormat`.
    pub fn fromMime(raw_mime: []const u8) ?AcquisitionFormat {
        const semi = std.mem.indexOfScalar(u8, raw_mime, ';') orelse raw_mime.len;
        const mime = std.mem.trim(u8, raw_mime[0..semi], " \t\r\n");
        if (eqlIgnoreCase(mime, "application/epub+zip")) return .epub;
        if (eqlIgnoreCase(mime, "application/vnd.comicbook+zip") or
            eqlIgnoreCase(mime, "application/x-cbz"))
        {
            return .cbz;
        }
        if (eqlIgnoreCase(mime, "application/pdf")) return .pdf;
        if (eqlIgnoreCase(mime, "audio/flac") or eqlIgnoreCase(mime, "audio/x-flac")) {
            return .flac;
        }
        return null;
    }
};

/// Bitmask selecting which acquisition formats are accepted during catalog scan.
pub const FormatMask = packed struct(u8) {
    epub: bool = true,
    cbz: bool = true,
    pdf: bool = true,
    flac: bool = true,
    _reserved: u4 = 0,

    pub const all: FormatMask = .{};
    pub const books_only: FormatMask = .{ .epub = true, .cbz = true, .pdf = true, .flac = false };
    pub const audio_only: FormatMask = .{ .epub = false, .cbz = false, .pdf = false, .flac = true };

    pub fn allows(self: FormatMask, fmt: AcquisitionFormat) bool {
        return switch (fmt) {
            .epub => self.epub,
            .cbz => self.cbz,
            .pdf => self.pdf,
            .flac => self.flac,
        };
    }
};

pub const CatalogEntry = struct {
    id: [max_id_len]u8 = @splat(0),
    id_len: u8 = 0,
    title: [max_title_len]u8 = @splat(0),
    title_len: u8 = 0,
    author: [max_author_len]u8 = @splat(0),
    author_len: u8 = 0,
    href: [max_href_len]u8 = @splat(0),
    href_len: u8 = 0,
    format: AcquisitionFormat = .epub,
    size_bytes: u64 = 0,

    pub fn idSlice(self: *const CatalogEntry) []const u8 {
        return self.id[0..self.id_len];
    }

    pub fn titleSlice(self: *const CatalogEntry) []const u8 {
        return self.title[0..self.title_len];
    }

    pub fn authorSlice(self: *const CatalogEntry) []const u8 {
        return self.author[0..self.author_len];
    }

    pub fn hrefSlice(self: *const CatalogEntry) []const u8 {
        return self.href[0..self.href_len];
    }
};

pub const CatalogPage = struct {
    title: [max_title_len]u8 = @splat(0),
    title_len: u8 = 0,
    entries: [max_page_entries]CatalogEntry = @splat(.{}),
    entry_count: usize = 0,
    next_href: [max_href_len]u8 = @splat(0),
    next_href_len: u8 = 0,
    prev_href: [max_href_len]u8 = @splat(0),
    prev_href_len: u8 = 0,
    search_template: [max_href_len]u8 = @splat(0),
    search_template_len: u8 = 0,
    filtered_out_count: usize = 0,

    pub fn titleSlice(self: *const CatalogPage) []const u8 {
        return self.title[0..self.title_len];
    }

    pub fn nextHref(self: *const CatalogPage) ?[]const u8 {
        if (self.next_href_len == 0) return null;
        return self.next_href[0..self.next_href_len];
    }

    pub fn prevHref(self: *const CatalogPage) ?[]const u8 {
        if (self.prev_href_len == 0) return null;
        return self.prev_href[0..self.prev_href_len];
    }

    pub fn searchTemplate(self: *const CatalogPage) ?[]const u8 {
        if (self.search_template_len == 0) return null;
        return self.search_template[0..self.search_template_len];
    }

    pub fn items(self: *const CatalogPage) []const CatalogEntry {
        return self.entries[0..self.entry_count];
    }
};

fn asciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (asciiLower(ca) != asciiLower(cb)) return false;
    }
    return true;
}

fn startsWithIgnoreCase(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return eqlIgnoreCase(haystack[0..prefix.len], prefix);
}

fn decodeXmlEntities(src: []const u8, dst: []u8) u8 {
    var out_i: usize = 0;
    var i: usize = 0;
    while (i < src.len and out_i < dst.len) {
        if (src[i] == '&') {
            if (std.mem.startsWith(u8, src[i..], "&amp;")) {
                dst[out_i] = '&';
                out_i += 1;
                i += 5;
                continue;
            } else if (std.mem.startsWith(u8, src[i..], "&lt;")) {
                dst[out_i] = '<';
                out_i += 1;
                i += 4;
                continue;
            } else if (std.mem.startsWith(u8, src[i..], "&gt;")) {
                dst[out_i] = '>';
                out_i += 1;
                i += 4;
                continue;
            } else if (std.mem.startsWith(u8, src[i..], "&quot;")) {
                dst[out_i] = '"';
                out_i += 1;
                i += 6;
                continue;
            } else if (std.mem.startsWith(u8, src[i..], "&apos;")) {
                dst[out_i] = '\'';
                out_i += 1;
                i += 6;
                continue;
            }
        }
        dst[out_i] = src[i];
        out_i += 1;
        i += 1;
    }
    return @intCast(out_i);
}

fn extractTagText(xml: []const u8, open_tag: []const u8, close_tag: []const u8) ?[]const u8 {
    var search_pos: usize = 0;
    while (std.mem.indexOfPos(u8, xml, search_pos, open_tag)) |start| {
        const after_name = start + open_tag.len;
        if (after_name < xml.len) {
            const delim = xml[after_name];
            const is_boundary = delim == '>' or delim == ' ' or delim == '\t' or delim == '\r' or delim == '\n' or delim == '/';
            if (!is_boundary) {
                search_pos = after_name;
                continue;
            }
        }
        const after_open = std.mem.indexOfScalarPos(u8, xml, after_name, '>') orelse return null;
        if (after_open > start and xml[after_open - 1] == '/') return "";
        const end = std.mem.indexOfPos(u8, xml, after_open + 1, close_tag) orelse return null;
        return std.mem.trim(u8, xml[after_open + 1 .. end], " \t\r\n");
    }
    return null;
}

fn extractAttr(tag: []const u8, attr_name: []const u8) ?[]const u8 {
    var pos: usize = 0;
    while (pos < tag.len) {
        const idx = std.mem.indexOfPos(u8, tag, pos, attr_name) orelse return null;
        const after_name = idx + attr_name.len;
        const prev_ok = (idx == 0) or (tag[idx - 1] == ' ' or tag[idx - 1] == '\t' or tag[idx - 1] == '\n' or tag[idx - 1] == '\r');
        if (prev_ok and after_name + 2 <= tag.len and tag[after_name] == '=') {
            const quote = tag[after_name + 1];
            if (quote == '"' or quote == '\'') {
                const val_start = after_name + 2;
                const val_end = std.mem.indexOfScalarPos(u8, tag, val_start, quote) orelse return null;
                return tag[val_start..val_end];
            }
        }
        pos = idx + 1;
    }
    return null;
}

fn parseU64Ascii(s: []const u8) u64 {
    var acc: u64 = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return 0;
        acc = std.math.mul(u64, acc, 10) catch return 0;
        acc = std.math.add(u64, acc, c - '0') catch return 0;
    }
    return acc;
}

/// Parses an OPDS 1.2 Atom XML feed into a fixed-size `CatalogPage`, extracting
/// pagination links (`next`, `previous`, `search`) and filtering acquisition
/// entries against `allowed_mask` (`.epub`, `.cbz`, `.pdf`, `.flac`).
pub fn parseOpdsFeed(xml: []const u8, allowed_mask: FormatMask) Error!CatalogPage {
    if (std.mem.indexOf(u8, xml, "<feed") == null) return error.InvalidFeed;

    var page = CatalogPage{};
    const first_entry = std.mem.indexOf(u8, xml, "<entry") orelse xml.len;
    const header = xml[0..first_entry];

    if (extractTagText(header, "<title", "</title>")) |t| {
        page.title_len = decodeXmlEntities(t, &page.title);
    }

    // Parse feed-level navigation/pagination/search <link .../> elements.
    var hpos: usize = 0;
    while (std.mem.indexOfPos(u8, header, hpos, "<link")) |lstart| {
        const lend = std.mem.indexOfScalarPos(u8, header, lstart, '>') orelse break;
        const tag = header[lstart .. lend + 1];
        const rel = extractAttr(tag, "rel") orelse "";
        const href = extractAttr(tag, "href") orelse "";
        if (href.len > 0) {
            if (eqlIgnoreCase(rel, "next")) {
                page.next_href_len = decodeXmlEntities(href, &page.next_href);
            } else if (eqlIgnoreCase(rel, "previous") or eqlIgnoreCase(rel, "prev")) {
                page.prev_href_len = decodeXmlEntities(href, &page.prev_href);
            } else if (eqlIgnoreCase(rel, "search")) {
                page.search_template_len = decodeXmlEntities(href, &page.search_template);
            }
        }
        hpos = lend + 1;
    }

    // Parse <entry>...</entry> acquisition items.
    var pos: usize = first_entry;
    while (std.mem.indexOfPos(u8, xml, pos, "<entry")) |estart| {
        const eend = std.mem.indexOfPos(u8, xml, estart, "</entry>") orelse break;
        const block = xml[estart .. eend + 8];
        pos = eend + 8;

        var chosen_fmt: ?AcquisitionFormat = null;
        var chosen_href: []const u8 = "";
        var chosen_size: u64 = 0;
        var saw_acquisition_link = false;

        var lpos: usize = 0;
        while (std.mem.indexOfPos(u8, block, lpos, "<link")) |lstart| {
            const lend = std.mem.indexOfScalarPos(u8, block, lstart, '>') orelse break;
            const tag = block[lstart .. lend + 1];
            lpos = lend + 1;

            const rel = extractAttr(tag, "rel") orelse continue;
            if (!startsWithIgnoreCase(rel, "http://opds-spec.org/acquisition")) continue;
            saw_acquisition_link = true;

            const mime = extractAttr(tag, "type") orelse continue;
            const href = extractAttr(tag, "href") orelse continue;
            if (href.len == 0) continue;

            const fmt = AcquisitionFormat.fromMime(mime) orelse continue;
            if (!allowed_mask.allows(fmt)) continue;

            if (chosen_fmt == null) {
                chosen_fmt = fmt;
                chosen_href = href;
                if (extractAttr(tag, "length")) |len_str| {
                    chosen_size = parseU64Ascii(len_str);
                }
            }
        }

        const fmt = chosen_fmt orelse {
            if (saw_acquisition_link) page.filtered_out_count += 1;
            continue;
        };

        if (page.entry_count >= max_page_entries) continue;

        var entry = CatalogEntry{
            .format = fmt,
            .size_bytes = chosen_size,
        };
        if (extractTagText(block, "<id", "</id>")) |v| {
            entry.id_len = decodeXmlEntities(v, &entry.id);
        }
        if (extractTagText(block, "<title", "</title>")) |v| {
            entry.title_len = decodeXmlEntities(v, &entry.title);
        }
        if (extractTagText(block, "<author", "</author>")) |auth_block| {
            if (extractTagText(auth_block, "<name", "</name>")) |v| {
                entry.author_len = decodeXmlEntities(v, &entry.author);
            }
        }
        entry.href_len = decodeXmlEntities(chosen_href, &entry.href);
        page.entries[page.entry_count] = entry;
        page.entry_count += 1;
    }

    return page;
}

/// Paginated OPDS browser maintaining a bounded navigation history stack.
pub const CatalogBrowser = struct {
    history: [max_history_depth][max_href_len]u8 = @splat(@splat(0)),
    history_lens: [max_history_depth]u8 = @splat(0),
    depth: usize = 0,
    page: CatalogPage = .{},

    pub fn navigate(self: *CatalogBrowser, url: []const u8) Error!void {
        if (url.len == 0 or url.len > max_href_len) return error.UrlTooLong;
        for (url) |c| {
            if (c < 0x20 or c == 0x7F) return error.UnsafeQuery;
        }
        if (self.depth >= max_history_depth) return error.HistoryFull;
        @memcpy(self.history[self.depth][0..url.len], url);
        self.history_lens[self.depth] = @intCast(url.len);
        self.depth += 1;
    }

    pub fn currentUrl(self: *const CatalogBrowser) ?[]const u8 {
        if (self.depth == 0) return null;
        const idx = self.depth - 1;
        return self.history[idx][0..self.history_lens[idx]];
    }

    pub fn canGoBack(self: *const CatalogBrowser) bool {
        return self.depth > 1;
    }

    pub fn goBack(self: *CatalogBrowser) Error![]const u8 {
        if (self.depth <= 1) return error.HistoryEmpty;
        self.depth -= 1;
        const idx = self.depth - 1;
        return self.history[idx][0..self.history_lens[idx]];
    }

    pub fn loadFeed(self: *CatalogBrowser, xml: []const u8, allowed: FormatMask) Error!void {
        self.page = try parseOpdsFeed(xml, allowed);
    }

    pub fn goNextPage(self: *CatalogBrowser) Error![]const u8 {
        const next = self.page.nextHref() orelse return error.UrlTooLong;
        var tmp: [max_href_len]u8 = undefined;
        @memcpy(tmp[0..next.len], next);
        try self.navigate(tmp[0..next.len]);
        return self.currentUrl().?;
    }
};

fn isUnreservedUriByte(c: u8) bool {
    return (c >= 'A' and c <= 'Z') or
        (c >= 'a' and c <= 'z') or
        (c >= '0' and c <= '9') or
        c == '-' or c == '_' or c == '.' or c == '~';
}

const hex_upper = "0123456789ABCDEF";

/// Percent-encodes `query` using strict RFC 3986 unreserved rules, rejecting
/// control characters (CR/LF/NUL) to prevent request/header injection.
pub fn percentEncodeQuery(query: []const u8, out: []u8) Error![]const u8 {
    var pos: usize = 0;
    for (query) |c| {
        if (c < 0x20 or c == 0x7F) return error.UnsafeQuery;
        if (isUnreservedUriByte(c)) {
            if (pos + 1 > out.len) return error.BufferTooSmall;
            out[pos] = c;
            pos += 1;
        } else {
            if (pos + 3 > out.len) return error.BufferTooSmall;
            out[pos] = '%';
            out[pos + 1] = hex_upper[c >> 4];
            out[pos + 2] = hex_upper[c & 0x0F];
            pos += 3;
        }
    }
    return out[0..pos];
}

/// Builds a URL-safe OPDS search URL from an OpenSearch template containing
/// `{searchTerms}` (or appends `?q=...` / `&q=...` when no placeholder exists).
pub fn buildSearchUrl(template: []const u8, raw_query: []const u8, out: []u8) Error![]const u8 {
    for (template) |c| {
        if (c < 0x20 or c == 0x7F) return error.UnsafeQuery;
    }
    var enc_buf: [256]u8 = undefined;
    const encoded = try percentEncodeQuery(raw_query, &enc_buf);

    const token = "{searchTerms}";
    if (std.mem.indexOf(u8, template, token)) |idx| {
        const prefix = template[0..idx];
        const suffix = template[idx + token.len ..];
        if (prefix.len > out.len or encoded.len > out.len - prefix.len or suffix.len > out.len - prefix.len - encoded.len) return error.BufferTooSmall;
        const total = prefix.len + encoded.len + suffix.len;
        @memcpy(out[0..prefix.len], prefix);
        @memcpy(out[prefix.len .. prefix.len + encoded.len], encoded);
        @memcpy(out[prefix.len + encoded.len .. total], suffix);
        return out[0..total];
    }

    const sep: []const u8 = if (std.mem.indexOfScalar(u8, template, '?') != null) "&q=" else "?q=";
    if (template.len > out.len or sep.len > out.len - template.len or encoded.len > out.len - template.len - sep.len) return error.BufferTooSmall;
    const total = template.len + sep.len + encoded.len;
    @memcpy(out[0..template.len], template);
    @memcpy(out[template.len .. template.len + sep.len], sep);
    @memcpy(out[template.len + sep.len .. total], encoded);
    return out[0..total];
}

/// SD card free-space guard preserving headroom for OS state and FAT32 metadata.
pub const SdSpaceGuard = struct {
    free_bytes: u64,
    reserve_floor_bytes: u64 = 64 * 1024 * 1024,
};

pub const DownloadState = enum(u8) {
    queued = 0,
    in_progress = 1,
    completed = 2,
    failed_exhausted = 3,
};

pub const DownloadJob = struct {
    active: bool = false,
    id: u64 = 0,
    title: [max_title_len]u8 = @splat(0),
    title_len: u8 = 0,
    href: [max_href_len]u8 = @splat(0),
    href_len: u8 = 0,
    format: AcquisitionFormat = .epub,
    expected_bytes: u64 = 0,
    bytes_received: u64 = 0,
    attempts: u8 = 0,
    next_retry_ms: u64 = 0,
    last_error_code: u16 = 0,
    state: DownloadState = .queued,

    pub fn hrefSlice(self: *const DownloadJob) []const u8 {
        return self.href[0..self.href_len];
    }
};

/// Bounded zero-heap OPDS download queue with SD free-space reservation and
/// exponential retry backoff.
pub fn DownloadQueue(comptime capacity: usize) type {
    if (capacity == 0 or capacity > 32) {
        @compileError("DownloadQueue capacity must be in 1..32");
    }
    return struct {
        const Self = @This();

        jobs: [capacity]DownloadJob = @splat(.{}),
        backoff: sync_queue.BackoffConfig = .{},
        next_id: u64 = 1,

        pub fn init(backoff: sync_queue.BackoffConfig) Self {
            return .{ .backoff = backoff };
        }

        pub fn activeCount(self: *const Self) usize {
            var n: usize = 0;
            for (&self.jobs) |*j| {
                if (j.active) n += 1;
            }
            return n;
        }

        pub fn reservedBytes(self: *const Self) u64 {
            var total: u64 = 0;
            for (&self.jobs) |*j| {
                if (!j.active) continue;
                const rem = j.expected_bytes -| j.bytes_received;
                total = total +| rem;
            }
            return total;
        }

        /// Enqueues a catalog acquisition entry after verifying SD card free space
        /// (accounting for already-queued downloads plus `reserve_floor_bytes`).
        pub fn enqueue(self: *Self, entry: *const CatalogEntry, sd: SdSpaceGuard) Error!u64 {
            const href = entry.hrefSlice();
            if (href.len == 0) return error.UrlTooLong;

            // Reject duplicate active downloads for the same href.
            for (&self.jobs) |*j| {
                if (j.active and std.mem.eql(u8, j.hrefSlice(), href)) {
                    return error.AlreadyQueued;
                }
            }

            const needed = self.reservedBytes() +| entry.size_bytes +| sd.reserve_floor_bytes;
            if (needed > sd.free_bytes) return error.InsufficientSdSpace;

            for (&self.jobs) |*j| {
                if (!j.active) {
                    const id = self.next_id;
                    self.next_id +|= 1;
                    j.* = .{
                        .active = true,
                        .id = id,
                        .title = entry.title,
                        .title_len = entry.title_len,
                        .href = entry.href,
                        .href_len = entry.href_len,
                        .format = entry.format,
                        .expected_bytes = entry.size_bytes,
                        .state = .queued,
                    };
                    return id;
                }
            }
            return error.QueueFull;
        }

        pub fn peekReady(self: *const Self, now_ms: u64) ?*const DownloadJob {
            var best: ?*const DownloadJob = null;
            for (&self.jobs) |*j| {
                if (!j.active or j.next_retry_ms > now_ms) continue;
                if (best == null or j.id < best.?.id) best = j;
            }
            return best;
        }

        pub fn recordFailure(self: *Self, id: u64, now_ms: u64, error_code: u16) sync_queue.RetryOutcome {
            for (&self.jobs) |*j| {
                if (!j.active or j.id != id) continue;
                j.attempts = j.attempts +| 1;
                j.last_error_code = error_code;
                const exhausted = j.attempts >= self.backoff.max_attempts;
                if (exhausted) {
                    const att = j.attempts;
                    j.state = .failed_exhausted;
                    j.active = false;
                    return .{
                        .found = true,
                        .attempts = att,
                        .next_retry_ms = 0,
                        .exhausted = true,
                        .dropped = true,
                    };
                }
                const delay = self.backoff.delayForAttempt(j.attempts);
                j.next_retry_ms = now_ms +| delay;
                return .{
                    .found = true,
                    .attempts = j.attempts,
                    .next_retry_ms = j.next_retry_ms,
                    .exhausted = false,
                    .dropped = false,
                };
            }
            return .{
                .found = false,
                .attempts = 0,
                .next_retry_ms = 0,
                .exhausted = false,
                .dropped = false,
            };
        }

        pub fn markComplete(self: *Self, id: u64) bool {
            for (&self.jobs) |*j| {
                if (j.active and j.id == id) {
                    j.state = .completed;
                    j.active = false;
                    return true;
                }
            }
            return false;
        }
    };
}

test "opds_catalog parses paginated feed, filters MIME types, and navigates history" {
    const sample_xml =
        \\<?xml version="1.0" encoding="utf-8"?>
        \\<feed xmlns="http://www.w3.org/2005/Atom">
        \\  <title>Calibre &amp; Audio Shelf</title>
        \\  <link rel="search" type="application/opensearchdescription+xml" href="/opds/search?q={searchTerms}&amp;page=1"/>
        \\  <link rel="next" href="/opds/books?page=2"/>
        \\  <entry>
        \\    <id>urn:book:1</id>
        \\    <title>Dune &amp; Messiah</title>
        \\    <author><name>Frank Herbert</name></author>
        \\    <link rel="http://opds-spec.org/acquisition" type="application/epub+zip" href="/dl/dune.epub" length="2048000"/>
        \\  </entry>
        \\  <entry>
        \\    <id>urn:book:2</id>
        \\    <title>Unsupported Mobi</title>
        \\    <link rel="http://opds-spec.org/acquisition" type="application/x-mobipocket-ebook" href="/dl/old.mobi" length="500000"/>
        \\  </entry>
        \\  <entry>
        \\    <id>urn:album:3</id>
        \\    <title>Kind of Blue</title>
        \\    <author><name>Miles Davis</name></author>
        \\    <link rel="http://opds-spec.org/acquisition/open-access" type="audio/flac; charset=binary" href="/dl/kob.flac" length="35000000"/>
        \\  </entry>
        \\</feed>
    ;

    var browser = CatalogBrowser{};
    try browser.navigate("/opds/books?page=1");
    try browser.loadFeed(sample_xml, FormatMask.all);

    try std.testing.expectEqualStrings("Calibre & Audio Shelf", browser.page.titleSlice());
    try std.testing.expectEqual(@as(usize, 2), browser.page.entry_count);
    try std.testing.expectEqual(@as(usize, 1), browser.page.filtered_out_count);
    try std.testing.expectEqualStrings("Dune & Messiah", browser.page.entries[0].titleSlice());
    try std.testing.expectEqual(AcquisitionFormat.epub, browser.page.entries[0].format);
    try std.testing.expectEqual(@as(u64, 2_048_000), browser.page.entries[0].size_bytes);
    try std.testing.expectEqual(AcquisitionFormat.flac, browser.page.entries[1].format);

    const next_url = try browser.goNextPage();
    try std.testing.expectEqualStrings("/opds/books?page=2", next_url);
    try std.testing.expect(browser.canGoBack());
    try std.testing.expectEqualStrings("/opds/books?page=1", try browser.goBack());
}

test "opds_catalog builds RFC 3986 search URLs and blocks CRLF injection" {
    var out: [256]u8 = undefined;
    const url = try buildSearchUrl(
        "/opds/search?q={searchTerms}&page=1",
        "sci-fi & dune: vol 1",
        &out,
    );
    try std.testing.expectEqualStrings(
        "/opds/search?q=sci-fi%20%26%20dune%3A%20vol%201&page=1",
        url,
    );

    const no_tmpl = try buildSearchUrl("/opds/search", "ibsen", &out);
    try std.testing.expectEqualStrings("/opds/search?q=ibsen", no_tmpl);

    try std.testing.expectError(error.UnsafeQuery, buildSearchUrl("/opds/search", "a\r\nX-Inject: 1", &out));
}

test "opds_catalog DownloadQueue enforces SD free-space guard, dedup, and retry backoff" {
    var dq = DownloadQueue(4).init(.{
        .base_ms = 3_000,
        .max_ms = 30_000,
        .max_attempts = 3,
    });

    var e1 = CatalogEntry{ .format = .epub, .size_bytes = 20 * 1024 * 1024 };
    e1.href_len = decodeXmlEntities("/dl/big1.epub", &e1.href);
    var e2 = CatalogEntry{ .format = .flac, .size_bytes = 30 * 1024 * 1024 };
    e2.href_len = decodeXmlEntities("/dl/big2.flac", &e2.href);

    // 100 MiB free with 64 MiB reserve floor -> 36 MiB usable.
    const sd = SdSpaceGuard{ .free_bytes = 100 * 1024 * 1024, .reserve_floor_bytes = 64 * 1024 * 1024 };

    const id1 = try dq.enqueue(&e1, sd);
    // Duplicate href rejected.
    try std.testing.expectError(error.AlreadyQueued, dq.enqueue(&e1, sd));
    // 20 + 30 + 64 = 114 MiB > 100 MiB -> SD free-space guard rejects e2!
    try std.testing.expectError(error.InsufficientSdSpace, dq.enqueue(&e2, sd));

    // Retry backoff: 3s -> 6s -> exhausted on 3rd failure.
    const r1 = dq.recordFailure(id1, 10_000, 504);
    try std.testing.expectEqual(@as(u64, 13_000), r1.next_retry_ms);
    try std.testing.expect(dq.peekReady(12_999) == null);
    try std.testing.expect(dq.peekReady(13_000) != null);

    const r2 = dq.recordFailure(id1, 13_000, 504);
    try std.testing.expectEqual(@as(u64, 19_000), r2.next_retry_ms);
    const r3 = dq.recordFailure(id1, 19_000, 504);
    try std.testing.expect(r3.exhausted and r3.dropped);
    try std.testing.expectEqual(@as(usize, 0), dq.activeCount());

    // Freed reservation now lets e2 (30 MiB <= 36 MiB usable) enqueue cleanly.
    const id2 = try dq.enqueue(&e2, sd);
    try std.testing.expect(dq.markComplete(id2));
    try std.testing.expectEqual(@as(u64, 0), dq.reservedBytes());
}

test "opds_catalog handles self-closing tags, tag prefixes, CRLF attributes, and unsafe navigate URLs" {
    const feed =
        "<feed><titleExtra>wrong</titleExtra><title/>" ++ "<link rel=\"next\"\r\nhref=\"/opds?page=2\"/>" ++ "<entry><id>e1</id><title>Real Book</title><author><name/></author>" ++ "<link rel=\"http://opds-spec.org/acquisition\" type=\"application/epub+zip\" href=\"/b1.epub\" length=\"1024\"/></entry></feed>";
    const page = try parseOpdsFeed(feed, FormatMask.all);
    try std.testing.expectEqualStrings("", page.titleSlice());
    try std.testing.expectEqualStrings("/opds?page=2", page.nextHref().?);
    try std.testing.expectEqual(@as(usize, 1), page.entry_count);
    try std.testing.expectEqualStrings("Real Book", page.entries[0].titleSlice());
    try std.testing.expectEqualStrings("", page.entries[0].authorSlice());
    var browser = CatalogBrowser{};
    try std.testing.expectError(error.UnsafeQuery, browser.navigate("/opds\r\nX-Injected: 1"));
}
