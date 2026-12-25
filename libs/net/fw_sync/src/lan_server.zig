//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1791: Embedded LAN Web-UI book-drop & library manager HTTP/1.1 server
//! handler. Streams HTML5 UI, JSON library listing, book deletion, and
//! arbitrary-size `multipart/form-data` book uploads directly into a pluggable
//! `LibraryStore` / `StorageSink` with zero heap allocation.

const std = @import("std");
const traits = @import("traits.zig");
const http = @import("http.zig");

const Sha256 = std.crypto.hash.sha2.Sha256;

pub const ServerError = traits.TransportError || traits.StorageError || error{
    MalformedRequest,
    HeadersTooLarge,
    InvalidMultipart,
    PayloadTooLarge,
    BufferTooSmall,
};

/// Configuration for the embedded LAN book-drop HTTP handler.
pub const ServerConfig = struct {
    device_name: []const u8 = "RA8 E-Reader",
    max_upload_bytes: u64 = 64 * 1024 * 1024,
    auth: traits.AuthConfig = .none,
    require_allowed_extension: bool = false,
};

/// Result summary returned after serving a single HTTP connection.
pub const RequestOutcome = struct {
    method_buf: [12]u8 = @splat(0),
    method_len: usize = 0,
    path_buf: [256]u8 = @splat(0),
    path_len: usize = 0,
    status_code: u16 = 0,
    bytes_uploaded: u64 = 0,
    uploaded_sha256: [32]u8 = @splat(0),
    uploaded_filename_buf: [160]u8 = @splat(0),
    uploaded_filename_len: usize = 0,

    pub fn method(self: *const RequestOutcome) []const u8 {
        return self.method_buf[0..self.method_len];
    }

    pub fn path(self: *const RequestOutcome) []const u8 {
        return self.path_buf[0..self.path_len];
    }

    pub fn uploadedFilename(self: *const RequestOutcome) []const u8 {
        return self.uploaded_filename_buf[0..self.uploaded_filename_len];
    }
};

const ParsedRequestHead = struct {
    method_buf: [12]u8 = @splat(0),
    method_len: usize = 0,
    target_buf: [256]u8 = @splat(0),
    target_len: usize = 0,
    content_length: u64 = 0,
    has_content_length: bool = false,
    content_type_buf: [192]u8 = @splat(0),
    content_type_len: usize = 0,
    auth_buf: [256]u8 = @splat(0),
    auth_len: usize = 0,
    api_key_buf: [128]u8 = @splat(0),
    api_key_len: usize = 0,
    accept_json: bool = false,
    expect_continue: bool = false,

    fn method(self: *const ParsedRequestHead) []const u8 {
        return self.method_buf[0..self.method_len];
    }

    fn target(self: *const ParsedRequestHead) []const u8 {
        return self.target_buf[0..self.target_len];
    }

    fn pathOnly(self: *const ParsedRequestHead) []const u8 {
        const t = self.target();
        if (std.mem.indexOfScalar(u8, t, '?')) |q| return t[0..q];
        return t;
    }

    fn contentType(self: *const ParsedRequestHead) []const u8 {
        return self.content_type_buf[0..self.content_type_len];
    }
};

/// Handle one accepted LAN client HTTP/1.1 connection synchronously and close it.
/// `io_buf` is caller-owned scratch memory (recommended >= 2048 bytes).
pub fn handleConnection(
    conn: traits.Connection,
    store: traits.LibraryStore,
    cfg: ServerConfig,
    io_buf: []u8,
) ServerError!RequestOutcome {
    defer conn.close();
    var outcome: RequestOutcome = .{};

    var buf_end: usize = 0;
    var header_end: ?usize = null;
    while (header_end == null) {
        if (buf_end >= io_buf.len) {
            try sendSimpleResponse(conn, 431, "Request Header Fields Too Large", "text/plain", "Headers too large\n");
            outcome.status_code = 431;
            return outcome;
        }
        const n = try conn.read(io_buf[buf_end..]);
        if (n == 0) return error.MalformedRequest;
        buf_end += n;
        if (std.mem.indexOf(u8, io_buf[0..buf_end], "\r\n\r\n")) |idx| {
            header_end = idx;
        }
    }

    var req: ParsedRequestHead = .{};
    parseRequestHead(io_buf[0..header_end.?], cfg.auth, &req) catch {
        try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Malformed HTTP request\n");
        outcome.status_code = 400;
        return outcome;
    };

    outcome.method_len = traits.copyBounded(&outcome.method_buf, req.method());
    outcome.path_len = traits.copyBounded(&outcome.path_buf, req.pathOnly());

    if (!checkAuth(&req, cfg.auth)) {
        if (cfg.auth == .basic) {
            try conn.writeAll(
                "HTTP/1.1 401 Unauthorized\r\n" ++
                    "WWW-Authenticate: Basic realm=\"RA8 Book Drop\"\r\n" ++
                    "Content-Type: text/plain\r\nContent-Length: 13\r\nConnection: close\r\n\r\nUnauthorized\n",
            );
        } else {
            try sendSimpleResponse(conn, 401, "Unauthorized", "text/plain", "Unauthorized\n");
        }
        outcome.status_code = 401;
        return outcome;
    }

    const body_start = header_end.? + 4;
    const leftover = io_buf[body_start..buf_end];
    const m = req.method();
    const p = req.pathOnly();

    if (http.asciiEqlIgnoreCase(m, "GET") and (std.mem.eql(u8, p, "/") or std.mem.eql(u8, p, "/index.html"))) {
        try sendIndexHtml(conn, store, cfg.device_name, req.target());
        outcome.status_code = 200;
        return outcome;
    }

    if (http.asciiEqlIgnoreCase(m, "GET") and std.mem.eql(u8, p, "/api/books")) {
        try sendBooksJson(conn, store);
        outcome.status_code = 200;
        return outcome;
    }

    if (http.asciiEqlIgnoreCase(m, "GET") and std.mem.eql(u8, p, "/health")) {
        var body: [96]u8 = undefined;
        const msg = std.fmt.bufPrint(&body, "{{\"status\":\"ok\",\"books\":{d}}}\n", .{store.count()}) catch
            return error.BufferTooSmall;
        try sendSimpleResponse(conn, 200, "OK", "application/json", msg);
        outcome.status_code = 200;
        return outcome;
    }

    if (http.asciiEqlIgnoreCase(m, "POST") and (std.mem.eql(u8, p, "/upload") or std.mem.eql(u8, p, "/api/upload"))) {
        if (req.has_content_length and req.content_length > cfg.max_upload_bytes +| 4096) {
            try sendSimpleResponse(conn, 413, "Payload Too Large", "text/plain", "Upload exceeds maximum size\n");
            outcome.status_code = 413;
            return outcome;
        }
        if (req.expect_continue) {
            try conn.writeAll("HTTP/1.1 100 Continue\r\n\r\n");
        }
        try handleMultipartUpload(conn, store, cfg, &req, leftover, &outcome);
        return outcome;
    }

    if ((http.asciiEqlIgnoreCase(m, "POST") and std.mem.startsWith(u8, p, "/delete/")) or
        (http.asciiEqlIgnoreCase(m, "DELETE") and std.mem.startsWith(u8, p, "/api/books/")))
    {
        const raw_id = if (std.mem.startsWith(u8, p, "/delete/"))
            p["/delete/".len..]
        else
            p["/api/books/".len..];
        var dec_id_buf: [96]u8 = undefined;
        const book_id = http.urlDecode(raw_id, false, &dec_id_buf) catch {
            try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Invalid book ID\n");
            outcome.status_code = 400;
            return outcome;
        };
        if (book_id.len == 0) {
            try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Missing book ID\n");
            outcome.status_code = 400;
            return outcome;
        }
        store.deleteBook(book_id) catch |err| {
            if (err == error.NotFound) {
                try sendSimpleResponse(conn, 404, "Not Found", "text/plain", "Book not found\n");
                outcome.status_code = 404;
                return outcome;
            }
            try sendSimpleResponse(conn, 500, "Internal Server Error", "text/plain", "Delete failed\n");
            outcome.status_code = 500;
            return outcome;
        };
        if (http.asciiEqlIgnoreCase(m, "DELETE") or req.accept_json) {
            try sendSimpleResponse(conn, 200, "OK", "application/json", "{\"deleted\":true}\n");
            outcome.status_code = 200;
        } else {
            try conn.writeAll("HTTP/1.1 303 See Other\r\nLocation: /?deleted=1\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
            outcome.status_code = 303;
        }
        return outcome;
    }

    try sendSimpleResponse(conn, 404, "Not Found", "text/plain", "Not found\n");
    outcome.status_code = 404;
    return outcome;
}

/// Sanitize a user-uploaded filename by stripping directory components,
/// traversal sequences (`..`), control characters, and leading dots.
pub fn sanitizeFilename(raw: []const u8, out: []u8) error{ InvalidName, BufferTooSmall }![]const u8 {
    // Strip path prefix after last '/' or '\\'.
    var base = raw;
    if (std.mem.lastIndexOfAny(u8, base, "/\\")) |sep| {
        base = base[sep + 1 ..];
    }
    base = std.mem.trim(u8, base, " \t\r\n.");
    if (base.len == 0) return error.InvalidName;

    var pos: usize = 0;
    var prev_dot = false;
    for (base) |c| {
        if (c < 0x20 or c == 0x7F or c == '/' or c == '\\' or c == ':' or
            c == '*' or c == '?' or c == '"' or c == '<' or c == '>' or c == '|')
        {
            continue;
        }
        if (c == '.' and prev_dot) continue; // collapse ".."
        prev_dot = (c == '.');
        if (pos >= out.len) return error.BufferTooSmall;
        out[pos] = c;
        pos += 1;
    }
    const cleaned = std.mem.trim(u8, out[0..pos], " .");
    if (cleaned.len == 0) return error.InvalidName;
    if (cleaned.ptr != out.ptr) {
        std.mem.copyForwards(u8, out[0..cleaned.len], cleaned);
    }
    return out[0..cleaned.len];
}

pub fn isAllowedBookExtension(filename: []const u8) bool {
    const exts = [_][]const u8{
        ".epub", ".pdf", ".cbz", ".cb7", ".djvu", ".rabook", ".fb2", ".txt", ".mobi",
    };
    const dot = std.mem.lastIndexOfScalar(u8, filename, '.') orelse return false;
    const ext = filename[dot..];
    for (exts) |allowed| {
        if (http.asciiEqlIgnoreCase(ext, allowed)) return true;
    }
    return false;
}

const BodyStream = struct {
    conn: traits.Connection,
    extra_leftover: []const u8 = "",
    remaining: u64,
    buf: [1024]u8 = undefined,
    start: usize = 0,
    end: usize = 0,

    fn init(conn: traits.Connection, leftover: []const u8, content_length: u64) BodyStream {
        const capped_len: usize = @intCast(@min(@as(u64, leftover.len), content_length));
        const usable = leftover[0..capped_len];
        const take = @min(usable.len, 1024);
        var s: BodyStream = .{
            .conn = conn,
            .extra_leftover = usable[take..],
            .remaining = content_length - take,
        };
        @memcpy(s.buf[0..take], usable[0..take]);
        s.end = take;
        return s;
    }

    fn avail(self: *const BodyStream) []const u8 {
        return self.buf[self.start..self.end];
    }

    fn consume(self: *BodyStream, n: usize) void {
        self.start += n;
        if (self.start == self.end) {
            self.start = 0;
            self.end = 0;
        }
    }

    fn compact(self: *BodyStream) void {
        if (self.start > 0) {
            const len = self.end - self.start;
            if (len > 0) std.mem.copyForwards(u8, self.buf[0..len], self.buf[self.start..self.end]);
            self.start = 0;
            self.end = len;
        }
    }

    fn fill(self: *BodyStream) traits.TransportError!usize {
        self.compact();
        if (self.remaining == 0 or self.end >= self.buf.len) return 0;
        const space = self.buf.len - self.end;
        if (self.extra_leftover.len > 0) {
            const take = @min(space, self.extra_leftover.len);
            @memcpy(self.buf[self.end .. self.end + take], self.extra_leftover[0..take]);
            self.extra_leftover = self.extra_leftover[take..];
            self.end += take;
            self.remaining -= take;
            return take;
        }
        const want: usize = @intCast(@min(@as(u64, space), self.remaining));
        const n = try self.conn.read(self.buf[self.end .. self.end + want]);
        if (n == 0) return error.UnexpectedEof;
        self.end += n;
        self.remaining -= n;
        return n;
    }
};

fn handleMultipartUpload(
    conn: traits.Connection,
    store: traits.LibraryStore,
    cfg: ServerConfig,
    req: *const ParsedRequestHead,
    leftover: []const u8,
    outcome: *RequestOutcome,
) ServerError!void {
    if (!req.has_content_length) {
        try sendSimpleResponse(conn, 411, "Length Required", "text/plain", "Content-Length required\n");
        outcome.status_code = 411;
        return;
    }
    var boundary_buf: [128]u8 = undefined;
    const boundary = extractBoundary(req.contentType(), &boundary_buf) orelse {
        try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Missing multipart boundary\n");
        outcome.status_code = 400;
        return;
    };

    var open_delim_buf: [140]u8 = undefined;
    const open_delim = std.fmt.bufPrint(&open_delim_buf, "--{s}", .{boundary}) catch
        return error.BufferTooSmall;
    var end_delim_buf: [144]u8 = undefined;
    const end_delim = std.fmt.bufPrint(&end_delim_buf, "\r\n--{s}", .{boundary}) catch
        return error.BufferTooSmall;

    var stream = BodyStream.init(conn, leftover, req.content_length);

    // 1. Locate opening `--<boundary>`.
    while (std.mem.indexOf(u8, stream.avail(), open_delim) == null) {
        if (stream.avail().len > open_delim.len) {
            stream.consume(stream.avail().len - open_delim.len);
        }
        const n = try stream.fill();
        if (n == 0) {
            try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Multipart boundary not found\n");
            outcome.status_code = 400;
            return;
        }
    }
    const open_idx = std.mem.indexOf(u8, stream.avail(), open_delim).?;
    stream.consume(open_idx + open_delim.len);

    // Skip CRLF right after opening boundary.
    while (stream.avail().len < 2) {
        if ((try stream.fill()) == 0) break;
    }
    if (std.mem.startsWith(u8, stream.avail(), "\r\n")) {
        stream.consume(2);
    }

    // 2. Scan multipart parts until we reach a part containing `filename=...`.
    var raw_filename_buf: [160]u8 = undefined;
    var part_ct_buf: [96]u8 = undefined;
    var raw_filename: []const u8 = "";
    var part_ct: []const u8 = "application/octet-stream";
    var parts_scanned: u8 = 0;

    while (parts_scanned < 16) : (parts_scanned += 1) {
        while (std.mem.indexOf(u8, stream.avail(), "\r\n\r\n") == null) {
            if ((try stream.fill()) == 0) {
                try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Incomplete multipart headers\n");
                outcome.status_code = 400;
                return;
            }
        }
        const part_hdr_end = std.mem.indexOf(u8, stream.avail(), "\r\n\r\n").?;
        const part_hdrs = stream.avail()[0..part_hdr_end];
        const maybe_fn = extractPartFilename(part_hdrs, &raw_filename_buf);
        const maybe_ct = extractPartContentType(part_hdrs, &part_ct_buf);
        stream.consume(part_hdr_end + 4);

        if (maybe_fn) |fname| {
            raw_filename = fname;
            part_ct = maybe_ct orelse "application/octet-stream";
            break;
        }

        // Skip non-file form field body up to next `\r\n--<boundary>`.
        while (std.mem.indexOf(u8, stream.avail(), end_delim) == null) {
            const keep = end_delim.len - 1;
            if (stream.avail().len > keep) stream.consume(stream.avail().len - keep);
            if ((try stream.fill()) == 0) {
                try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "No file part in multipart upload\n");
                outcome.status_code = 400;
                return;
            }
        }
        const next_idx = std.mem.indexOf(u8, stream.avail(), end_delim).?;
        stream.consume(next_idx + end_delim.len);
        while (stream.avail().len < 2) {
            if ((try stream.fill()) == 0) break;
        }
        if (std.mem.startsWith(u8, stream.avail(), "--")) {
            try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "No file part in multipart upload\n");
            outcome.status_code = 400;
            return;
        }
        if (std.mem.startsWith(u8, stream.avail(), "\r\n")) stream.consume(2);
    }

    if (raw_filename.len == 0) {
        try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "No file part in multipart upload\n");
        outcome.status_code = 400;
        return;
    }

    var safe_name_buf: [160]u8 = undefined;
    const safe_name = sanitizeFilename(raw_filename, &safe_name_buf) catch {
        try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Invalid filename\n");
        outcome.status_code = 400;
        return;
    };
    if (cfg.require_allowed_extension and !isAllowedBookExtension(safe_name)) {
        try sendSimpleResponse(conn, 415, "Unsupported Media Type", "text/plain", "Unsupported book format\n");
        outcome.status_code = 415;
        return;
    }

    // 3. Stream file payload directly to StorageSink while scanning for `\r\n--<boundary>`.
    const sink = store.beginUpload(safe_name, part_ct, null) catch |err| {
        const code: u16 = if (err == error.OutOfSpace) 507 else 500;
        try sendSimpleResponse(conn, code, "Storage Error", "text/plain", "Cannot begin upload\n");
        outcome.status_code = code;
        return;
    };
    var committed = false;
    defer if (!committed) sink.abort();

    var hasher = Sha256.init(.{});
    var written: u64 = 0;
    var found_end = false;

    while (!found_end) {
        const data = stream.avail();
        if (std.mem.indexOf(u8, data, end_delim)) |idx| {
            if (idx > 0) {
                if (written > cfg.max_upload_bytes or idx > cfg.max_upload_bytes - written) {
                    try sendSimpleResponse(conn, 413, "Payload Too Large", "text/plain", "Upload exceeds maximum size\n");
                    outcome.status_code = 413;
                    return;
                }
                try sink.writeAllAt(written, data[0..idx]);
                hasher.update(data[0..idx]);
                written += idx;
            }
            stream.consume(idx + end_delim.len);
            found_end = true;
            break;
        }

        // Flush everything except a tail of `end_delim.len - 1` bytes that might
        // be the start of a boundary split across TCP packets.
        const keep = end_delim.len - 1;
        if (data.len > keep) {
            const flush_len = data.len - keep;
            if (written > cfg.max_upload_bytes or flush_len > cfg.max_upload_bytes - written) {
                try sendSimpleResponse(conn, 413, "Payload Too Large", "text/plain", "Upload exceeds maximum size\n");
                outcome.status_code = 413;
                return;
            }
            try sink.writeAllAt(written, data[0..flush_len]);
            hasher.update(data[0..flush_len]);
            written += flush_len;
            stream.consume(flush_len);
        }

        const n = try stream.fill();
        if (n == 0) {
            try sendSimpleResponse(conn, 400, "Bad Request", "text/plain", "Truncated multipart upload\n");
            outcome.status_code = 400;
            return;
        }
    }

    const digest = hasher.finalResult();
    try sink.flush();
    try sink.commit(written, digest);
    committed = true;

    outcome.bytes_uploaded = written;
    outcome.uploaded_sha256 = digest;
    outcome.uploaded_filename_len = traits.copyBounded(&outcome.uploaded_filename_buf, safe_name);

    if (req.accept_json or std.mem.eql(u8, req.pathOnly(), "/api/upload")) {
        var hex_sha: [64]u8 = undefined;
        formatHexLower(&digest, &hex_sha);
        var resp_buf: [384]u8 = undefined;
        const json = std.fmt.bufPrint(
            &resp_buf,
            "{{\"uploaded\":true,\"filename\":\"{s}\",\"size\":{d},\"sha256\":\"{s}\"}}\n",
            .{ safe_name, written, hex_sha },
        ) catch return error.BufferTooSmall;
        try sendSimpleResponse(conn, 201, "Created", "application/json", json);
        outcome.status_code = 201;
    } else {
        try conn.writeAll("HTTP/1.1 303 See Other\r\nLocation: /?uploaded=1\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
        outcome.status_code = 303;
    }
}

fn sendIndexHtml(conn: traits.Connection, store: traits.LibraryStore, device_name: []const u8, target: []const u8) ServerError!void {
    try conn.writeAll(
        "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n" ++
            "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">" ++
            "<title>RA8 Book Drop</title>" ++
            "<style>body{font-family:sans-serif;max-width:720px;margin:24px auto;padding:0 16px}" ++
            "table{width:100%;border-collapse:collapse}th,td{border-bottom:1px solid #ccc;padding:6px;text-align:left}" ++
            ".drop{border:2px dashed #666;padding:16px;margin:16px 0}</style></head><body><h1>",
    );
    try writeHtmlEscaped(conn, device_name);
    try conn.writeAll(" - Book Drop</h1>");

    if (std.mem.indexOf(u8, target, "uploaded=1") != null) {
        try conn.writeAll("<p><strong>Book uploaded successfully.</strong></p>");
    } else if (std.mem.indexOf(u8, target, "deleted=1") != null) {
        try conn.writeAll("<p><strong>Book deleted.</strong></p>");
    }

    try conn.writeAll(
        "<div class=\"drop\"><form method=\"POST\" action=\"/upload\" enctype=\"multipart/form-data\">" ++
            "<input type=\"file\" name=\"file\" required> <button type=\"submit\">Upload Book</button></form></div>" ++
            "<h2>Library</h2><table><thead><tr><th>Title</th><th>File</th><th>Size</th><th>Action</th></tr></thead><tbody>",
    );

    const total = store.count();
    var idx: usize = 0;
    var entry: traits.BookEntry = .{};
    var num_buf: [32]u8 = undefined;
    while (idx < total) : (idx += 1) {
        entry = .{};
        store.getBook(idx, &entry) catch continue;
        try conn.writeAll("<tr><td>");
        try writeHtmlEscaped(conn, if (entry.title().len > 0) entry.title() else entry.filename());
        try conn.writeAll("</td><td>");
        try writeHtmlEscaped(conn, entry.filename());
        try conn.writeAll("</td><td>");
        const sz_str = std.fmt.bufPrint(&num_buf, "{d} B", .{entry.size_bytes}) catch "0 B";
        try conn.writeAll(sz_str);
        try conn.writeAll("</td><td><form method=\"POST\" action=\"/delete/");
        try writeHtmlEscaped(conn, entry.id());
        try conn.writeAll("\"><button type=\"submit\">Delete</button></form></td></tr>");
    }

    try conn.writeAll("</tbody></table></body></html>\n");
}

fn sendBooksJson(conn: traits.Connection, store: traits.LibraryStore) ServerError!void {
    try conn.writeAll("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n{\"books\":[");
    const total = store.count();
    var idx: usize = 0;
    var emitted: usize = 0;
    var entry: traits.BookEntry = .{};
    var num_buf: [32]u8 = undefined;
    while (idx < total) : (idx += 1) {
        entry = .{};
        store.getBook(idx, &entry) catch continue;
        if (emitted > 0) try conn.writeAll(",");
        emitted += 1;
        try conn.writeAll("{\"id\":\"");
        try writeJsonEscaped(conn, entry.id());
        try conn.writeAll("\",\"filename\":\"");
        try writeJsonEscaped(conn, entry.filename());
        try conn.writeAll("\",\"title\":\"");
        try writeJsonEscaped(conn, entry.title());
        try conn.writeAll("\",\"content_type\":\"");
        try writeJsonEscaped(conn, entry.contentType());
        const sz = std.fmt.bufPrint(&num_buf, "\",\"size\":{d}}}", .{entry.size_bytes}) catch return error.BufferTooSmall;
        try conn.writeAll(sz);
    }
    try conn.writeAll("]}\n");
}

fn sendSimpleResponse(
    conn: traits.Connection,
    status: u16,
    reason: []const u8,
    content_type: []const u8,
    body: []const u8,
) ServerError!void {
    var hdr_buf: [256]u8 = undefined;
    const hdr = std.fmt.bufPrint(
        &hdr_buf,
        "HTTP/1.1 {d} {s}\r\nContent-Type: {s}\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n",
        .{ status, reason, content_type, body.len },
    ) catch return error.BufferTooSmall;
    try conn.writeAll(hdr);
    if (body.len > 0) try conn.writeAll(body);
}

fn writeHtmlEscaped(conn: traits.Connection, s: []const u8) traits.TransportError!void {
    var seg_start: usize = 0;
    for (s, 0..) |c, i| {
        const rep: ?[]const u8 = switch (c) {
            '&' => "&amp;",
            '<' => "&lt;",
            '>' => "&gt;",
            '"' => "&quot;",
            '\'' => "&#39;",
            else => null,
        };
        if (rep) |r| {
            if (i > seg_start) try conn.writeAll(s[seg_start..i]);
            try conn.writeAll(r);
            seg_start = i + 1;
        }
    }
    if (seg_start < s.len) try conn.writeAll(s[seg_start..]);
}

fn writeJsonEscaped(conn: traits.Connection, s: []const u8) traits.TransportError!void {
    var seg_start: usize = 0;
    for (s, 0..) |c, i| {
        const rep: ?[]const u8 = switch (c) {
            '"' => "\\\"",
            '\\' => "\\\\",
            '\n' => "\\n",
            '\r' => "\\r",
            '\t' => "\\t",
            else => if (c < 0x20) "" else null,
        };
        if (rep) |r| {
            if (i > seg_start) try conn.writeAll(s[seg_start..i]);
            if (r.len > 0) try conn.writeAll(r);
            seg_start = i + 1;
        }
    }
    if (seg_start < s.len) try conn.writeAll(s[seg_start..]);
}

fn parseRequestHead(raw: []const u8, auth_cfg: traits.AuthConfig, out: *ParsedRequestHead) error{MalformedRequest}!void {
    var lines = std.mem.splitSequence(u8, raw, "\r\n");
    const req_line = lines.next() orelse return error.MalformedRequest;
    const sp1 = std.mem.indexOfScalar(u8, req_line, ' ') orelse return error.MalformedRequest;
    const rest = req_line[sp1 + 1 ..];
    const sp2 = std.mem.indexOfScalar(u8, rest, ' ') orelse return error.MalformedRequest;
    const method = req_line[0..sp1];
    const target = rest[0..sp2];
    const version = rest[sp2 + 1 ..];
    if (method.len == 0 or target.len == 0 or !http.asciiStartsWithIgnoreCase(version, "HTTP/1.")) {
        return error.MalformedRequest;
    }

    out.method_len = traits.copyBounded(&out.method_buf, method);
    out.target_len = traits.copyBounded(&out.target_buf, target);

    while (lines.next()) |line| {
        if (line.len == 0) continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.MalformedRequest;
        const name = http.trimHttpWs(line[0..colon]);
        const value = http.trimHttpWs(line[colon + 1 ..]);

        if (http.asciiEqlIgnoreCase(name, "Content-Length")) {
            const parsed_cl = std.fmt.parseInt(u64, value, 10) catch return error.MalformedRequest;
            if (out.has_content_length and out.content_length != parsed_cl) {
                return error.MalformedRequest;
            }
            out.content_length = parsed_cl;
            out.has_content_length = true;
        } else if (http.asciiEqlIgnoreCase(name, "Content-Type")) {
            out.content_type_len = traits.copyBounded(&out.content_type_buf, value);
        } else if (http.asciiEqlIgnoreCase(name, "Authorization")) {
            out.auth_len = traits.copyBounded(&out.auth_buf, value);
        } else if (http.asciiEqlIgnoreCase(name, "Accept")) {
            if (http.asciiContainsIgnoreCase(value, "application/json")) out.accept_json = true;
        } else if (http.asciiEqlIgnoreCase(name, "Expect")) {
            if (http.asciiContainsIgnoreCase(value, "100-continue")) out.expect_continue = true;
        } else if (auth_cfg == .api_key_header and http.asciiEqlIgnoreCase(name, auth_cfg.api_key_header.header_name)) {
            out.api_key_len = traits.copyBounded(&out.api_key_buf, value);
        }
    }
}

fn checkAuth(req: *const ParsedRequestHead, auth_cfg: traits.AuthConfig) bool {
    switch (auth_cfg) {
        .none => return true,
        .basic => |cred| {
            var raw_pair: [192]u8 = undefined;
            const pair = std.fmt.bufPrint(&raw_pair, "{s}:{s}", .{ cred.username, cred.password }) catch return false;
            var b64_buf: [256]u8 = undefined;
            const b64 = http.base64Encode(pair, &b64_buf) catch return false;
            var expected_buf: [272]u8 = undefined;
            const expected = std.fmt.bufPrint(&expected_buf, "Basic {s}", .{b64}) catch return false;
            return constantTimeSliceEql(req.auth_buf[0..req.auth_len], expected);
        },
        .bearer => |tok| {
            var expected_buf: [256]u8 = undefined;
            const expected = std.fmt.bufPrint(&expected_buf, "Bearer {s}", .{tok}) catch return false;
            return constantTimeSliceEql(req.auth_buf[0..req.auth_len], expected);
        },
        .api_key_header => |kv| {
            return constantTimeSliceEql(req.api_key_buf[0..req.api_key_len], kv.value);
        },
        .kosync => return false,
    }
}

fn constantTimeSliceEql(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    var diff: u8 = 0;
    for (a, b) |x, y| {
        diff |= @intFromBool(!std.crypto.timing_safe.eql([1]u8, .{x}, .{y}));
    }
    return diff == 0;
}

fn extractBoundary(content_type: []const u8, out: []u8) ?[]const u8 {
    if (!http.asciiContainsIgnoreCase(content_type, "multipart/form-data")) return null;
    var it = std.mem.splitScalar(u8, content_type, ';');
    while (it.next()) |param| {
        const p = http.trimHttpWs(param);
        if (http.asciiStartsWithIgnoreCase(p, "boundary=")) {
            var val = http.trimHttpWs(p["boundary=".len..]);
            if (val.len >= 2 and val[0] == '"' and val[val.len - 1] == '"') {
                val = val[1 .. val.len - 1];
            }
            if (val.len == 0 or val.len > out.len) return null;
            @memcpy(out[0..val.len], val);
            return out[0..val.len];
        }
    }
    return null;
}

fn extractPartFilename(headers: []const u8, out: []u8) ?[]const u8 {
    var lines = std.mem.splitSequence(u8, headers, "\r\n");
    while (lines.next()) |line| {
        if (!http.asciiStartsWithIgnoreCase(line, "Content-Disposition:")) continue;
        var parts = std.mem.splitScalar(u8, line, ';');
        while (parts.next()) |part| {
            const p = http.trimHttpWs(part);
            if (http.asciiStartsWithIgnoreCase(p, "filename=")) {
                var val = http.trimHttpWs(p["filename=".len..]);
                if (val.len >= 2 and val[0] == '"' and val[val.len - 1] == '"') {
                    val = val[1 .. val.len - 1];
                }
                if (val.len == 0) return null;
                const n = traits.copyBounded(out, val);
                return out[0..n];
            }
        }
    }
    return null;
}

fn extractPartContentType(headers: []const u8, out: []u8) ?[]const u8 {
    var lines = std.mem.splitSequence(u8, headers, "\r\n");
    while (lines.next()) |line| {
        if (http.asciiStartsWithIgnoreCase(line, "Content-Type:")) {
            const val = http.trimHttpWs(line["Content-Type:".len..]);
            if (val.len == 0) return null;
            const n = traits.copyBounded(out, val);
            return out[0..n];
        }
    }
    return null;
}

fn formatHexLower(bytes: []const u8, out: []u8) void {
    const hex = "0123456789abcdef";
    for (bytes, 0..) |b, i| {
        out[i * 2] = hex[b >> 4];
        out[i * 2 + 1] = hex[b & 0x0F];
    }
}

test "sanitizeFilename strips traversal paths and forbidden characters" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings("dune.epub", try sanitizeFilename("../../../etc/dune.epub", &buf));
    try std.testing.expectEqualStrings("my book.pdf", try sanitizeFilename("C:\\Users\\a\\my book.pdf", &buf));
    try std.testing.expectEqualStrings("a.b.cbz", try sanitizeFilename("..a..b.cbz", &buf));
    try std.testing.expectError(error.InvalidName, sanitizeFilename("../../../../", &buf));
}

test "isAllowedBookExtension recognizes supported ebook formats" {
    try std.testing.expect(isAllowedBookExtension("book.EPUB"));
    try std.testing.expect(isAllowedBookExtension("manga.cb7"));
    try std.testing.expect(isAllowedBookExtension("scan.djvu"));
    try std.testing.expect(!isAllowedBookExtension("payload.exe"));
}

test "extractBoundary handles quoted and unquoted boundaries" {
    var buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings(
        "----RA8Boundary123",
        extractBoundary("multipart/form-data; boundary=\"----RA8Boundary123\"", &buf).?,
    );
    try std.testing.expectEqualStrings(
        "abc999",
        extractBoundary("multipart/form-data; charset=utf-8; boundary=abc999", &buf).?,
    );
}
