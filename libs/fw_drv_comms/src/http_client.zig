//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap HTTP/1.1 + RFC 9112 chunked streaming client over a clean
//! `Transport` vtable. Supports OPDS 1.2 Atom feeds, KOSync JSON PUT/GET,
//! and resumable OTA `Range` downloads with strict smuggling & header-injection
//! refusals and bounded redirect caps.

const std = @import("std");

pub const MAX_REQ_HEADERS: usize = 8;
pub const MAX_LOCATION_LEN: usize = 160;
pub const MAX_CONTENT_TYPE_LEN: usize = 64;
pub const MAX_ETAG_LEN: usize = 48;

pub const HttpError = error{
    TransportFailed,
    InvalidRequest,
    HeaderInjection,
    BufferTooSmall,
    HeadersTooLarge,
    MalformedStatusLine,
    MalformedHeader,
    SmugglingDetected,
    MalformedChunk,
    UnexpectedEof,
    TooManyRedirects,
};

pub const Transport = struct {
    ptr: *anyopaque,
    writeAll: *const fn (ptr: *anyopaque, bytes: []const u8) HttpError!void,
    readSome: *const fn (ptr: *anyopaque, out: []u8) HttpError!usize,
};

pub const Method = enum(u8) {
    get = 0,
    post = 1,
    put = 2,
    head = 3,
    delete = 4,

    pub fn wireName(self: Method) []const u8 {
        return switch (self) {
            .get => "GET",
            .post => "POST",
            .put => "PUT",
            .head => "HEAD",
            .delete => "DELETE",
        };
    }
};

pub const Header = struct {
    name: []const u8,
    value: []const u8,
};

pub const ByteRange = struct {
    start: u64,
    end_inclusive: u64,
};

pub const Request = struct {
    method: Method = .get,
    host: []const u8,
    path: []const u8 = "/",
    headers: []const Header = &.{},
    range: ?ByteRange = null,
    authorization: ?[]const u8 = null,
    content_type: ?[]const u8 = null,
    body: []const u8 = "",
};

pub const ResponseHead = struct {
    status_code: u16 = 0,
    content_length: ?u64 = null,
    chunked: bool = false,
    location_buf: [MAX_LOCATION_LEN]u8 = @splat(0),
    location_len: u16 = 0,
    content_type_buf: [MAX_CONTENT_TYPE_LEN]u8 = @splat(0),
    content_type_len: u8 = 0,
    etag_buf: [MAX_ETAG_LEN]u8 = @splat(0),
    etag_len: u8 = 0,

    pub fn location(self: *const ResponseHead) []const u8 {
        return self.location_buf[0..self.location_len];
    }

    pub fn contentType(self: *const ResponseHead) []const u8 {
        return self.content_type_buf[0..self.content_type_len];
    }

    pub fn etag(self: *const ResponseHead) []const u8 {
        return self.etag_buf[0..self.etag_len];
    }

    pub fn isRedirect(self: *const ResponseHead) bool {
        return self.status_code == 301 or self.status_code == 302 or
            self.status_code == 303 or self.status_code == 307 or self.status_code == 308;
    }
};

const ChunkState = enum(u8) {
    read_size_line,
    read_data,
    read_data_crlf,
    read_trailers,
    done,
};

/// Zero-heap streaming HTTP/1.1 client backed by caller-owned scratch buffers.
pub const HttpClient = struct {
    transport: Transport,
    rx_buf: [2048]u8 = @splat(0),
    rx_pos: usize = 0,
    rx_len: usize = 0,

    // Active body streaming state
    head: ResponseHead = .{},
    body_bytes_read: u64 = 0,
    body_done: bool = true,
    chunk_state: ChunkState = .done,
    chunk_remaining: u64 = 0,

    pub fn init(transport: Transport) HttpClient {
        return .{ .transport = transport };
    }

    /// Format and validate an HTTP/1.1 request into `out` (zero heap, blocks header injection).
    pub fn formatRequest(req: Request, out: []u8) HttpError![]const u8 {
        if (req.host.len == 0 or req.path.len == 0 or req.path[0] != '/') {
            return HttpError.InvalidRequest;
        }
        if (!isCleanHeaderValue(req.host) or !isCleanRequestTarget(req.path)) {
            return HttpError.HeaderInjection;
        }
        if (req.headers.len > MAX_REQ_HEADERS) return HttpError.InvalidRequest;

        var pos: usize = 0;
        pos += try appendFmt(out[pos..], "{s} {s} HTTP/1.1\r\nHost: {s}\r\nConnection: keep-alive\r\n", .{
            req.method.wireName(),
            req.path,
            req.host,
        });

        if (req.range) |r| {
            if (r.end_inclusive < r.start) return HttpError.InvalidRequest;
            pos += try appendFmt(out[pos..], "Range: bytes={d}-{d}\r\n", .{ r.start, r.end_inclusive });
        }
        if (req.authorization) |auth| {
            if (!isCleanHeaderValue(auth)) return HttpError.HeaderInjection;
            pos += try appendFmt(out[pos..], "Authorization: {s}\r\n", .{auth});
        }
        if (req.content_type) |ct| {
            if (!isCleanHeaderValue(ct)) return HttpError.HeaderInjection;
            pos += try appendFmt(out[pos..], "Content-Type: {s}\r\n", .{ct});
        }
        if (req.body.len > 0 or req.method == .post or req.method == .put) {
            pos += try appendFmt(out[pos..], "Content-Length: {d}\r\n", .{req.body.len});
        }
        for (req.headers) |h| {
            if (h.name.len == 0 or !isCleanHeaderName(h.name) or !isCleanHeaderValue(h.value)) {
                return HttpError.HeaderInjection;
            }
            pos += try appendFmt(out[pos..], "{s}: {s}\r\n", .{ h.name, h.value });
        }
        pos += try appendBytes(out[pos..], "\r\n");
        return out[0..pos];
    }

    /// Send request and parse response headers (body can then be streamed via `readBody`).
    pub fn send(self: *HttpClient, req: Request) HttpError!ResponseHead {
        var req_buf: [1024]u8 = undefined;
        const wire_hdr = try formatRequest(req, &req_buf);
        try self.transport.writeAll(self.transport.ptr, wire_hdr);
        if (req.body.len > 0) {
            try self.transport.writeAll(self.transport.ptr, req.body);
        }

        // Read until `\r\n\r\n` header terminator.
        const hdr_end = try self.readHeadersEnd();
        const parsed = try parseResponseHead(self.rx_buf[self.rx_pos..hdr_end]);
        self.rx_pos = hdr_end + 4;
        self.head = parsed;
        self.body_bytes_read = 0;

        if (req.method == .head or parsed.status_code == 204 or parsed.status_code == 304) {
            self.body_done = true;
            self.chunk_state = .done;
        } else if (parsed.chunked) {
            self.body_done = false;
            self.chunk_state = .read_size_line;
            self.chunk_remaining = 0;
        } else if (parsed.content_length) |cl| {
            self.body_done = (cl == 0);
            self.chunk_state = .done;
        } else {
            self.body_done = false;
            self.chunk_state = .done;
        }
        return parsed;
    }

    /// Follow HTTP 3xx redirects up to `max_redirects`, stripping `Authorization`
    /// if the redirect target switches host!
    pub fn sendFollowingRedirects(self: *HttpClient, initial_req: Request, max_redirects: u8) HttpError!ResponseHead {
        var req = initial_req;
        var path_buf: [MAX_LOCATION_LEN]u8 = undefined;
        var host_buf: [96]u8 = undefined;

        var hops: u8 = 0;
        while (true) {
            const head = try self.send(req);
            if (!head.isRedirect()) return head;
            if (hops >= max_redirects) return HttpError.TooManyRedirects;

            // Drain any tiny redirect body before issuing next request.
            var drain_buf: [128]u8 = undefined;
            while (!self.body_done) {
                const n = try self.readBody(&drain_buf);
                if (n == 0) break;
            }

            const loc = head.location();
            if (loc.len == 0) return HttpError.MalformedHeader;
            if (std.mem.startsWith(u8, loc, "http://") or std.mem.startsWith(u8, loc, "https://")) {
                const scheme_end = (std.mem.indexOf(u8, loc, "://") orelse return HttpError.MalformedHeader) + 3;
                const rest = loc[scheme_end..];
                const slash = std.mem.indexOfScalar(u8, rest, '/') orelse rest.len;
                const new_host = rest[0..slash];
                const new_path = if (slash < rest.len) rest[slash..] else "/";
                if (new_host.len == 0 or new_host.len > host_buf.len or new_path.len > path_buf.len) {
                    return HttpError.BufferTooSmall;
                }
                if (!std.mem.eql(u8, new_host, req.host)) {
                    req.authorization = null; // Never leak credentials across hosts!
                }
                @memcpy(host_buf[0..new_host.len], new_host);
                @memcpy(path_buf[0..new_path.len], new_path);
                req.host = host_buf[0..new_host.len];
                req.path = path_buf[0..new_path.len];
            } else if (loc[0] == '/') {
                if (loc.len > path_buf.len) return HttpError.BufferTooSmall;
                @memcpy(path_buf[0..loc.len], loc);
                req.path = path_buf[0..loc.len];
            } else {
                return HttpError.MalformedHeader;
            }

            if (head.status_code == 303) {
                req.method = .get;
                req.body = "";
            }
            hops += 1;
        }
    }

    /// Stream decoded response body bytes into `out`. Returns `0` at clean EOF.
    pub fn readBody(self: *HttpClient, out: []u8) HttpError!usize {
        if (self.body_done or out.len == 0) return 0;

        if (self.head.chunked) {
            return self.readChunkedBody(out);
        }

        if (self.head.content_length) |cl| {
            if (self.body_bytes_read >= cl) {
                self.body_done = true;
                return 0;
            }
            const rem: usize = @intCast(@min(cl - self.body_bytes_read, out.len));
            const n = try self.pullBytes(out[0..rem]);
            if (n == 0) return HttpError.UnexpectedEof;
            self.body_bytes_read += n;
            if (self.body_bytes_read >= cl) self.body_done = true;
            return n;
        }

        // Read until transport EOF.
        const n = try self.pullBytes(out);
        if (n == 0) {
            self.body_done = true;
            return 0;
        }
        self.body_bytes_read += n;
        return n;
    }

    fn readChunkedBody(self: *HttpClient, out: []u8) HttpError!usize {
        while (true) {
            switch (self.chunk_state) {
                .done => {
                    self.body_done = true;
                    return 0;
                },
                .read_size_line => {
                    var line_buf: [64]u8 = undefined;
                    const line = try self.readLineCrlf(&line_buf);
                    // Ignore optional chunk extension (`;ext=val`).
                    const semi = std.mem.indexOfScalar(u8, line, ';') orelse line.len;
                    const hex = std.mem.trim(u8, line[0..semi], " \t");
                    if (hex.len == 0 or hex.len > 12) return HttpError.MalformedChunk;
                    const sz = std.fmt.parseInt(u64, hex, 16) catch return HttpError.MalformedChunk;
                    if (sz == 0) {
                        self.chunk_state = .read_trailers;
                    } else {
                        self.chunk_remaining = sz;
                        self.chunk_state = .read_data;
                    }
                },
                .read_data => {
                    const want: usize = @intCast(@min(self.chunk_remaining, out.len));
                    const n = try self.pullBytes(out[0..want]);
                    if (n == 0) return HttpError.UnexpectedEof;
                    self.chunk_remaining -= n;
                    self.body_bytes_read += n;
                    if (self.chunk_remaining == 0) {
                        self.chunk_state = .read_data_crlf;
                    }
                    return n;
                },
                .read_data_crlf => {
                    var crlf: [2]u8 = undefined;
                    try self.pullExact(&crlf);
                    if (crlf[0] != '\r' or crlf[1] != '\n') return HttpError.MalformedChunk;
                    self.chunk_state = .read_size_line;
                },
                .read_trailers => {
                    var line_buf: [128]u8 = undefined;
                    const line = try self.readLineCrlf(&line_buf);
                    if (line.len == 0) {
                        self.chunk_state = .done;
                        self.body_done = true;
                        return 0;
                    }
                },
            }
        }
    }

    fn readHeadersEnd(self: *HttpClient) HttpError!usize {
        self.compactRx();
        while (true) {
            if (std.mem.indexOf(u8, self.rx_buf[self.rx_pos..self.rx_len], "\r\n\r\n")) |rel| {
                return self.rx_pos + rel;
            }
            if (self.rx_len >= self.rx_buf.len) return HttpError.HeadersTooLarge;
            const n = try self.transport.readSome(self.transport.ptr, self.rx_buf[self.rx_len..]);
            if (n == 0) return HttpError.UnexpectedEof;
            self.rx_len += n;
        }
    }

    fn pullBytes(self: *HttpClient, out: []u8) HttpError!usize {
        if (self.rx_pos < self.rx_len) {
            const avail = self.rx_len - self.rx_pos;
            const n = @min(avail, out.len);
            @memcpy(out[0..n], self.rx_buf[self.rx_pos .. self.rx_pos + n]);
            self.rx_pos += n;
            return n;
        }
        self.rx_pos = 0;
        self.rx_len = 0;
        return self.transport.readSome(self.transport.ptr, out);
    }

    fn pullExact(self: *HttpClient, out: []u8) HttpError!void {
        var off: usize = 0;
        while (off < out.len) {
            const n = try self.pullBytes(out[off..]);
            if (n == 0) return HttpError.UnexpectedEof;
            off += n;
        }
    }

    fn readLineCrlf(self: *HttpClient, out: []u8) HttpError![]const u8 {
        var pos: usize = 0;
        while (true) {
            var b: [1]u8 = undefined;
            const n = try self.pullBytes(&b);
            if (n == 0) return HttpError.UnexpectedEof;
            if (b[0] == '\n') {
                if (pos == 0 or out[pos - 1] != '\r') return HttpError.MalformedChunk;
                return out[0 .. pos - 1];
            }
            if (pos >= out.len) return HttpError.MalformedChunk;
            out[pos] = b[0];
            pos += 1;
        }
    }

    fn compactRx(self: *HttpClient) void {
        if (self.rx_pos == 0) return;
        const rem = self.rx_len - self.rx_pos;
        if (rem > 0) {
            std.mem.copyForwards(u8, self.rx_buf[0..rem], self.rx_buf[self.rx_pos..self.rx_len]);
        }
        self.rx_pos = 0;
        self.rx_len = rem;
    }
};

/// Strict HTTP/1.1 response header parser enforcing RFC 9112 smuggling rules
/// (rejects combined `Transfer-Encoding` + `Content-Length` or conflicting CLs).
pub fn parseResponseHead(raw: []const u8) HttpError!ResponseHead {
    var head = ResponseHead{};
    var lines = std.mem.splitSequence(u8, raw, "\r\n");
    const status_line = lines.next() orelse return HttpError.MalformedStatusLine;

    if (!std.mem.startsWith(u8, status_line, "HTTP/1.1 ") and
        !std.mem.startsWith(u8, status_line, "HTTP/1.0 "))
    {
        return HttpError.MalformedStatusLine;
    }
    if (status_line.len < 12) return HttpError.MalformedStatusLine;
    head.status_code = std.fmt.parseInt(u16, status_line[9..12], 10) catch
        return HttpError.MalformedStatusLine;

    var saw_cl = false;
    var saw_te = false;

    while (lines.next()) |line| {
        if (line.len == 0) continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return HttpError.MalformedHeader;
        const name = line[0..colon];
        const value = std.mem.trim(u8, line[colon + 1 ..], " \t");
        if (name.len == 0 or !isCleanHeaderName(name)) return HttpError.MalformedHeader;

        if (std.ascii.eqlIgnoreCase(name, "Content-Length")) {
            const parsed_cl = std.fmt.parseInt(u64, value, 10) catch return HttpError.MalformedHeader;
            if (saw_cl and head.content_length.? != parsed_cl) {
                return HttpError.SmugglingDetected;
            }
            head.content_length = parsed_cl;
            saw_cl = true;
        } else if (std.ascii.eqlIgnoreCase(name, "Transfer-Encoding")) {
            saw_te = true;
            if (containsAsciiIgnoreCase(value, "chunked")) {
                head.chunked = true;
            } else {
                return HttpError.MalformedHeader;
            }
        } else if (std.ascii.eqlIgnoreCase(name, "Location")) {
            const n = @min(value.len, head.location_buf.len);
            @memcpy(head.location_buf[0..n], value[0..n]);
            head.location_len = @intCast(n);
        } else if (std.ascii.eqlIgnoreCase(name, "Content-Type")) {
            const n = @min(value.len, head.content_type_buf.len);
            @memcpy(head.content_type_buf[0..n], value[0..n]);
            head.content_type_len = @intCast(n);
        } else if (std.ascii.eqlIgnoreCase(name, "ETag")) {
            const n = @min(value.len, head.etag_buf.len);
            @memcpy(head.etag_buf[0..n], value[0..n]);
            head.etag_len = @intCast(n);
        }
    }

    // RFC 9112 section 6.3: reject messages containing BOTH Transfer-Encoding and Content-Length.
    if (saw_te and saw_cl) return HttpError.SmugglingDetected;
    return head;
}

fn isCleanHeaderName(s: []const u8) bool {
    for (s) |ch| {
        if (ch <= 0x20 or ch >= 0x7F or ch == ':') return false;
    }
    return true;
}

fn isCleanHeaderValue(s: []const u8) bool {
    for (s) |ch| {
        if (ch == '\r' or ch == '\n' or ch == 0 or (ch < 0x20 and ch != '\t') or ch == 0x7F) return false;
    }
    return true;
}

fn isCleanRequestTarget(s: []const u8) bool {
    for (s) |ch| {
        if (ch <= 0x20 or ch >= 0x7F) return false;
    }
    return true;
}

fn containsAsciiIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (std.ascii.eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn appendBytes(dst: []u8, src: []const u8) HttpError!usize {
    if (src.len > dst.len) return HttpError.BufferTooSmall;
    @memcpy(dst[0..src.len], src);
    return src.len;
}

fn appendFmt(dst: []u8, comptime fmt: []const u8, args: anytype) HttpError!usize {
    const s = std.fmt.bufPrint(dst, fmt, args) catch return HttpError.BufferTooSmall;
    return s.len;
}
