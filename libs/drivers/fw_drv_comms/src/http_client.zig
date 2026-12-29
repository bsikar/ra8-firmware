//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap HTTP/1.1 + RFC 9112 chunked streaming client over a clean
//! `Transport` vtable. Supports OPDS 1.2 Atom feeds, KOSync JSON PUT/GET,
//! conditional `If-None-Match` / `304 Not Modified` ETag caching, keep-alive
//! connection reuse tracking, OPDS TLS-pinning verification hooks, resumable
//! OTA `Range` downloads, strict smuggling & header-injection refusals, and
//! bounded redirect caps.

const std = @import("std");
const tls_pin = @import("tls_pin.zig");

pub const MAX_REQ_HEADERS: usize = 8;
pub const MAX_LOCATION_LEN: usize = 160;
pub const MAX_CONTENT_TYPE_LEN: usize = 64;
pub const MAX_ETAG_LEN: usize = 48;
pub const MAX_CHUNK_TRAILERS: usize = 16;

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
    ConnectionClosed,
    UnreadBody,
    TlsPinRejected,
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
    if_none_match: ?[]const u8 = null,
    close_connection: bool = false,
    body: []const u8 = "",
};

pub const ResponseHead = struct {
    status_code: u16 = 0,
    http_minor: u8 = 1,
    keep_alive: bool = true,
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

    pub fn isNotModified(self: *const ResponseHead) bool {
        return self.status_code == 304;
    }
};

pub const ConditionalStatus = enum(u8) {
    not_modified = 0,
    updated = 1,
};

pub const ConditionalResult = struct {
    status: ConditionalStatus,
    head: ResponseHead,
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

    // Active body streaming and keep-alive state
    head: ResponseHead = .{},
    body_bytes_read: u64 = 0,
    body_done: bool = true,
    chunk_state: ChunkState = .done,
    chunk_remaining: u64 = 0,
    chunk_trailers_seen: usize = 0,
    connection_reusable: bool = true,
    protocol_faulted: bool = false,
    requests_on_conn: u32 = 0,
    pin_verifier: ?tls_pin.TlsPinVerifier = null,

    /// Initialize an `HttpClient` in place without returning a 2+ KiB struct by value.
    pub fn initInPlace(self: *HttpClient, transport: Transport) void {
        self.transport = transport;
        self.rx_pos = 0;
        self.rx_len = 0;
        self.head = .{};
        self.body_bytes_read = 0;
        self.body_done = true;
        self.chunk_state = .done;
        self.chunk_remaining = 0;
        self.chunk_trailers_seen = 0;
        self.connection_reusable = true;
        self.protocol_faulted = false;
        self.requests_on_conn = 0;
        self.pin_verifier = null;
    }

    pub fn init(transport: Transport) HttpClient {
        var client: HttpClient = undefined;
        client.initInPlace(transport);
        return client;
    }

    /// Attach an optional OPDS TLS-pinning verifier hook.
    pub fn setPinVerifier(self: *HttpClient, verifier: ?tls_pin.TlsPinVerifier) void {
        self.pin_verifier = verifier;
    }

    /// Verify peer TLS certificate/SPKI SHA-256 digest against the attached pin hook.
    pub fn verifyPeerPin(
        self: *HttpClient,
        host: []const u8,
        port: u16,
        kind: tls_pin.PinKind,
        presented_sha256: *const [tls_pin.SHA256_LEN]u8,
    ) HttpError!void {
        const v = self.pin_verifier orelse return;
        v.verify(host, port, kind, presented_sha256) catch {
            self.protocol_faulted = true;
            self.connection_reusable = false;
            return HttpError.TlsPinRejected;
        };
    }

    /// True when the current HTTP/1.1 connection is clean, drained, and eligible for keep-alive reuse.
    pub fn canReuseConnection(self: *const HttpClient) bool {
        return self.body_done and self.connection_reusable and !self.protocol_faulted;
    }

    /// Reset framing and keep-alive state after establishing a fresh underlying `Transport`.
    pub fn resetConnection(self: *HttpClient) void {
        self.rx_pos = 0;
        self.rx_len = 0;
        self.head = .{};
        self.body_bytes_read = 0;
        self.body_done = true;
        self.chunk_state = .done;
        self.chunk_remaining = 0;
        self.chunk_trailers_seen = 0;
        self.connection_reusable = true;
        self.protocol_faulted = false;
        self.requests_on_conn = 0;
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

        const conn_hdr = if (req.close_connection) "close" else "keep-alive";
        var pos: usize = 0;
        pos += try appendFmt(out[pos..], "{s} {s} HTTP/1.1\r\nHost: {s}\r\nConnection: {s}\r\n", .{
            req.method.wireName(),
            req.path,
            req.host,
            conn_hdr,
        });

        if (req.range) |r| {
            if (r.end_inclusive < r.start) return HttpError.InvalidRequest;
            pos += try appendFmt(out[pos..], "Range: bytes={d}-{d}\r\n", .{ r.start, r.end_inclusive });
        }
        if (req.if_none_match) |inm| {
            if (inm.len > 0) {
                if (!isCleanHeaderValue(inm)) return HttpError.HeaderInjection;
                pos += try appendFmt(out[pos..], "If-None-Match: {s}\r\n", .{inm});
            }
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
        if (self.protocol_faulted or !self.connection_reusable) return HttpError.ConnectionClosed;
        if (!self.body_done) return HttpError.UnreadBody;

        // Format the request header inside the unused tail of `self.rx_buf`
        // rather than reserving a 1 KiB buffer on the RTOS thread stack.
        self.compactRx();
        const max_req_hdr: usize = 1024;
        const avail = self.rx_buf.len - self.rx_len;
        if (avail >= max_req_hdr) {
            const wire_hdr = try formatRequest(req, self.rx_buf[self.rx_len..][0..max_req_hdr]);
            self.transport.writeAll(self.transport.ptr, wire_hdr) catch |err| {
                self.connection_reusable = false;
                return err;
            };
        } else if (formatRequest(req, self.rx_buf[self.rx_len..])) |wire_hdr| {
            self.transport.writeAll(self.transport.ptr, wire_hdr) catch |err| {
                self.connection_reusable = false;
                return err;
            };
        } else |err| switch (err) {
            HttpError.BufferTooSmall => {
                // Rare >1 KiB pipelined-RX case: stream validated header lines without a 1 KiB stack buffer.
                try self.writeRequestStreamed(req, max_req_hdr);
            },
            else => return err,
        }
        if (req.body.len > 0) {
            self.transport.writeAll(self.transport.ptr, req.body) catch |err| {
                self.connection_reusable = false;
                return err;
            };
        }

        // Read until `\r\n\r\n` header terminator.
        const hdr_end = self.readHeadersEnd() catch |err| {
            self.protocol_faulted = true;
            self.connection_reusable = false;
            return err;
        };
        const parsed = parseResponseHead(self.rx_buf[self.rx_pos..hdr_end]) catch |err| {
            self.protocol_faulted = true;
            self.connection_reusable = false;
            return err;
        };
        self.rx_pos = hdr_end + 4;
        self.head = parsed;
        self.body_bytes_read = 0;
        self.chunk_trailers_seen = 0;
        self.requests_on_conn +|= 1;

        const has_no_body = (req.method == .head or parsed.status_code == 204 or parsed.status_code == 304);
        if (has_no_body) {
            self.body_done = true;
            self.chunk_state = .done;
            self.connection_reusable = parsed.keep_alive and !req.close_connection;
        } else if (parsed.chunked) {
            self.body_done = false;
            self.chunk_state = .read_size_line;
            self.chunk_remaining = 0;
            self.connection_reusable = parsed.keep_alive and !req.close_connection;
        } else if (parsed.content_length) |cl| {
            self.body_done = (cl == 0);
            self.chunk_state = .done;
            self.connection_reusable = parsed.keep_alive and !req.close_connection;
        } else {
            // Close-delimited body (no Content-Length or Transfer-Encoding): cannot reuse socket.
            self.body_done = false;
            self.chunk_state = .done;
            self.connection_reusable = false;
        }
        return parsed;
    }

    /// Issue a conditional GET/HEAD using `cached_etag` via `If-None-Match` and
    /// return `.not_modified` on HTTP `304` (keeping the keep-alive stream clean).
    pub fn sendConditional(
        self: *HttpClient,
        initial_req: Request,
        cached_etag: ?[]const u8,
    ) HttpError!ConditionalResult {
        var req = initial_req;
        if (cached_etag) |et| {
            if (et.len > 0) req.if_none_match = et;
        }
        const head = try self.send(req);
        if (head.isNotModified()) {
            return .{ .status = .not_modified, .head = head };
        }
        return .{ .status = .updated, .head = head };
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

            // Drain any tiny redirect body before issuing next request (bounded against DoS).
            var drain_buf: [128]u8 = undefined;
            var drained: usize = 0;
            const max_redirect_drain: usize = 64 * 1024;
            while (!self.body_done) {
                const n = try self.readBody(&drain_buf);
                if (n == 0) break;
                drained += n;
                if (drained > max_redirect_drain) return HttpError.HeadersTooLarge;
            }

            const loc = head.location();
            if (loc.len == 0) return HttpError.MalformedHeader;
            if (std.mem.startsWith(u8, loc, "http://") or std.mem.startsWith(u8, loc, "https://")) {
                const is_plain_http = std.mem.startsWith(u8, loc, "http://");
                const scheme_end = (std.mem.indexOf(u8, loc, "://") orelse return HttpError.MalformedHeader) + 3;
                const rest = loc[scheme_end..];
                const auth_end = std.mem.indexOfAny(u8, rest, "/?#") orelse rest.len;
                const new_host = rest[0..auth_end];
                if (new_host.len == 0 or std.mem.indexOfScalar(u8, new_host, '@') != null) {
                    return HttpError.MalformedHeader;
                }
                const tail = rest[auth_end..];
                const frag = std.mem.indexOfScalar(u8, tail, '#') orelse tail.len;
                const clean_tail = tail[0..frag];
                const need_slash = clean_tail.len == 0 or clean_tail[0] != '/';
                const new_path_len = clean_tail.len + @as(usize, if (need_slash) 1 else 0);
                if (new_host.len > host_buf.len or new_path_len > path_buf.len) {
                    return HttpError.BufferTooSmall;
                }
                if (is_plain_http or !std.ascii.eqlIgnoreCase(new_host, req.host)) {
                    req.authorization = null; // Never leak credentials across hosts or plain HTTP!
                }
                @memcpy(host_buf[0..new_host.len], new_host);
                if (need_slash) {
                    path_buf[0] = '/';
                    @memcpy(path_buf[1..][0..clean_tail.len], clean_tail);
                } else {
                    @memcpy(path_buf[0..clean_tail.len], clean_tail);
                }
                req.host = host_buf[0..new_host.len];
                req.path = path_buf[0..new_path_len];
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
            return self.readChunkedBody(out) catch |err| {
                self.protocol_faulted = true;
                self.connection_reusable = false;
                return err;
            };
        }

        if (self.head.content_length) |cl| {
            if (self.body_bytes_read >= cl) {
                self.body_done = true;
                return 0;
            }
            const rem: usize = @intCast(@min(cl - self.body_bytes_read, out.len));
            const n = self.pullBytes(out[0..rem]) catch |err| {
                self.protocol_faulted = true;
                self.connection_reusable = false;
                return err;
            };
            if (n == 0) {
                self.protocol_faulted = true;
                self.connection_reusable = false;
                return HttpError.UnexpectedEof;
            }
            self.body_bytes_read += n;
            if (self.body_bytes_read >= cl) self.body_done = true;
            return n;
        }

        // Read until transport EOF (close-delimited).
        const n = self.pullBytes(out) catch |err| {
            self.connection_reusable = false;
            return err;
        };
        if (n == 0) {
            self.body_done = true;
            self.connection_reusable = false;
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
                    const semi = std.mem.indexOfScalar(u8, line, ';') orelse line.len;
                    if (semi < line.len and !isCleanHeaderValue(line[semi + 1 ..])) {
                        return HttpError.MalformedChunk;
                    }
                    // RFC 9112 section 7.1: chunk-size is 1*HEXDIG (reject `_`, `+`, `-`, interior spaces).
                    const hex = std.mem.trimEnd(u8, line[0..semi], " \t");
                    const sz = try parseStrictHexU64(hex);
                    if (sz == 0) {
                        self.chunk_state = .read_trailers;
                        self.chunk_trailers_seen = 0;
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
                    self.body_bytes_read = std.math.add(u64, self.body_bytes_read, n) catch
                        return HttpError.MalformedChunk;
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
                    if (self.chunk_trailers_seen >= MAX_CHUNK_TRAILERS) {
                        return HttpError.MalformedChunk;
                    }
                    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return HttpError.MalformedChunk;
                    const tname = line[0..colon];
                    const tval = std.mem.trim(u8, line[colon + 1 ..], " \t");
                    if (tname.len == 0 or !isCleanHeaderName(tname) or !isCleanHeaderValue(tval)) {
                        return HttpError.MalformedChunk;
                    }
                    self.chunk_trailers_seen += 1;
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

    noinline fn writeRequestStreamed(self: *HttpClient, req: Request, max_total: usize) HttpError!void {
        if (req.host.len == 0 or req.path.len == 0 or req.path[0] != '/') {
            return HttpError.InvalidRequest;
        }
        if (!isCleanHeaderValue(req.host) or !isCleanRequestTarget(req.path)) {
            return HttpError.HeaderInjection;
        }
        if (req.headers.len > MAX_REQ_HEADERS) return HttpError.InvalidRequest;
        if (req.range) |r| {
            if (r.end_inclusive < r.start) return HttpError.InvalidRequest;
        }
        if (req.if_none_match) |inm| {
            if (inm.len > 0 and !isCleanHeaderValue(inm)) return HttpError.HeaderInjection;
        }
        if (req.authorization) |auth| {
            if (!isCleanHeaderValue(auth)) return HttpError.HeaderInjection;
        }
        if (req.content_type) |ct| {
            if (!isCleanHeaderValue(ct)) return HttpError.HeaderInjection;
        }
        for (req.headers) |h| {
            if (h.name.len == 0 or !isCleanHeaderName(h.name) or !isCleanHeaderValue(h.value)) {
                return HttpError.HeaderInjection;
            }
        }

        const conn_hdr = if (req.close_connection) "close" else "keep-alive";
        var total: usize = 0;
        var line_buf: [256]u8 = undefined;

        const first = std.fmt.bufPrint(&line_buf, "{s} {s} HTTP/1.1\r\nHost: {s}\r\nConnection: {s}\r\n", .{
            req.method.wireName(),
            req.path,
            req.host,
            conn_hdr,
        }) catch return HttpError.BufferTooSmall;
        try self.writeCheckedHeaderChunk(first, &total, max_total);

        if (req.range) |r| {
            const line = std.fmt.bufPrint(&line_buf, "Range: bytes={d}-{d}\r\n", .{ r.start, r.end_inclusive }) catch
                return HttpError.BufferTooSmall;
            try self.writeCheckedHeaderChunk(line, &total, max_total);
        }
        if (req.if_none_match) |inm| {
            if (inm.len > 0) {
                const line = std.fmt.bufPrint(&line_buf, "If-None-Match: {s}\r\n", .{inm}) catch
                    return HttpError.BufferTooSmall;
                try self.writeCheckedHeaderChunk(line, &total, max_total);
            }
        }
        if (req.authorization) |auth| {
            const line = std.fmt.bufPrint(&line_buf, "Authorization: {s}\r\n", .{auth}) catch
                return HttpError.BufferTooSmall;
            try self.writeCheckedHeaderChunk(line, &total, max_total);
        }
        if (req.content_type) |ct| {
            const line = std.fmt.bufPrint(&line_buf, "Content-Type: {s}\r\n", .{ct}) catch
                return HttpError.BufferTooSmall;
            try self.writeCheckedHeaderChunk(line, &total, max_total);
        }
        if (req.body.len > 0 or req.method == .post or req.method == .put) {
            const line = std.fmt.bufPrint(&line_buf, "Content-Length: {d}\r\n", .{req.body.len}) catch
                return HttpError.BufferTooSmall;
            try self.writeCheckedHeaderChunk(line, &total, max_total);
        }
        for (req.headers) |h| {
            const line = std.fmt.bufPrint(&line_buf, "{s}: {s}\r\n", .{ h.name, h.value }) catch
                return HttpError.BufferTooSmall;
            try self.writeCheckedHeaderChunk(line, &total, max_total);
        }
        try self.writeCheckedHeaderChunk("\r\n", &total, max_total);
    }

    fn writeCheckedHeaderChunk(self: *HttpClient, chunk: []const u8, total: *usize, max_total: usize) HttpError!void {
        if (total.* + chunk.len > max_total) return HttpError.BufferTooSmall;
        total.* += chunk.len;
        self.transport.writeAll(self.transport.ptr, chunk) catch |err| {
            self.connection_reusable = false;
            return err;
        };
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

/// RFC 9110 section 8.8.3.2 strong ETag comparison (both must be non-weak quoted tags and byte-equal).
pub fn etagStrongMatches(a: []const u8, b: []const u8) bool {
    if (a.len < 2 or b.len < 2) return false;
    if (std.mem.startsWith(u8, a, "W/") or std.mem.startsWith(u8, b, "W/")) return false;
    if (a[0] != '"' or a[a.len - 1] != '"' or b[0] != '"' or b[b.len - 1] != '"') return false;
    return std.mem.eql(u8, a, b);
}

/// RFC 9110 section 8.8.3.2 weak ETag comparison (ignores optional `W/` prefix on either tag).
pub fn etagWeakMatches(a: []const u8, b: []const u8) bool {
    const oa = stripWeakPrefix(a);
    const ob = stripWeakPrefix(b);
    if (oa.len < 2 or ob.len < 2) return false;
    if (oa[0] != '"' or oa[oa.len - 1] != '"' or ob[0] != '"' or ob[ob.len - 1] != '"') return false;
    return std.mem.eql(u8, oa, ob);
}

/// Strict HTTP/1.1 response header parser enforcing RFC 9112 smuggling rules
/// (rejects combined `Transfer-Encoding` + `Content-Length`, duplicate/conflicting
/// `Transfer-Encoding`, or conflicting `Content-Length` headers) and tracking keep-alive.
pub fn parseResponseHead(raw: []const u8) HttpError!ResponseHead {
    var head = ResponseHead{};
    var lines = std.mem.splitSequence(u8, raw, "\r\n");
    const status_line = lines.next() orelse return HttpError.MalformedStatusLine;

    if (std.mem.startsWith(u8, status_line, "HTTP/1.1 ")) {
        head.http_minor = 1;
        head.keep_alive = true;
    } else if (std.mem.startsWith(u8, status_line, "HTTP/1.0 ")) {
        head.http_minor = 0;
        head.keep_alive = false;
    } else {
        return HttpError.MalformedStatusLine;
    }
    if (status_line.len < 12) return HttpError.MalformedStatusLine;
    if (status_line.len > 12 and status_line[12] != ' ') return HttpError.MalformedStatusLine;
    for (status_line[9..12]) |ch| {
        if (ch < '0' or ch > '9') return HttpError.MalformedStatusLine;
    }
    head.status_code = std.fmt.parseInt(u16, status_line[9..12], 10) catch
        return HttpError.MalformedStatusLine;

    var saw_cl = false;
    var saw_te = false;
    var saw_conn_close = false;
    var saw_conn_keep_alive = false;

    while (lines.next()) |line| {
        if (line.len == 0) continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return HttpError.MalformedHeader;
        const name = line[0..colon];
        const value = std.mem.trim(u8, line[colon + 1 ..], " \t");
        if (name.len == 0 or !isCleanHeaderName(name) or !isCleanHeaderValue(value)) {
            return HttpError.MalformedHeader;
        }

        if (std.ascii.eqlIgnoreCase(name, "Content-Length")) {
            const parsed_cl = parseStrictDecU64(value) catch return HttpError.MalformedHeader;
            if (saw_cl and head.content_length.? != parsed_cl) {
                return HttpError.SmugglingDetected;
            }
            head.content_length = parsed_cl;
            saw_cl = true;
        } else if (std.ascii.eqlIgnoreCase(name, "Transfer-Encoding")) {
            if (saw_te) return HttpError.SmugglingDetected;
            saw_te = true;
            if (!isValidChunkedTransferEncoding(value)) {
                return HttpError.SmugglingDetected;
            }
            head.chunked = true;
        } else if (std.ascii.eqlIgnoreCase(name, "Connection")) {
            var tok_it = std.mem.splitScalar(u8, value, ',');
            while (tok_it.next()) |raw_tok| {
                const tok = std.mem.trim(u8, raw_tok, " \t");
                if (std.ascii.eqlIgnoreCase(tok, "close")) {
                    saw_conn_close = true;
                } else if (std.ascii.eqlIgnoreCase(tok, "keep-alive")) {
                    saw_conn_keep_alive = true;
                }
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

    if (saw_conn_close) {
        head.keep_alive = false;
    } else if (saw_conn_keep_alive) {
        head.keep_alive = true;
    }
    return head;
}

fn stripWeakPrefix(tag: []const u8) []const u8 {
    return if (std.mem.startsWith(u8, tag, "W/")) tag[2..] else tag;
}

fn parseStrictHexU64(hex: []const u8) HttpError!u64 {
    if (hex.len == 0 or hex.len > 12) return HttpError.MalformedChunk;
    var val: u64 = 0;
    for (hex) |ch| {
        const digit: u64 = switch (ch) {
            '0'...'9' => ch - '0',
            'a'...'f' => ch - 'a' + 10,
            'A'...'F' => ch - 'A' + 10,
            else => return HttpError.MalformedChunk,
        };
        val = (val << 4) | digit;
    }
    return val;
}

fn parseStrictDecU64(dec: []const u8) HttpError!u64 {
    if (dec.len == 0 or dec.len > 20) return HttpError.MalformedHeader;
    var val: u64 = 0;
    for (dec) |ch| {
        if (ch < '0' or ch > '9') return HttpError.MalformedHeader;
        val = std.math.mul(u64, val, 10) catch return HttpError.MalformedHeader;
        val = std.math.add(u64, val, ch - '0') catch return HttpError.MalformedHeader;
    }
    return val;
}

fn isValidChunkedTransferEncoding(value: []const u8) bool {
    var chunked_count: usize = 0;
    var last_was_chunked = false;
    var tok_it = std.mem.splitScalar(u8, value, ',');
    while (tok_it.next()) |raw_tok| {
        const tok = std.mem.trim(u8, raw_tok, " \t");
        if (tok.len == 0) return false;
        if (std.ascii.eqlIgnoreCase(tok, "chunked")) {
            chunked_count += 1;
            last_was_chunked = true;
        } else {
            last_was_chunked = false;
        }
    }
    return chunked_count == 1 and last_was_chunked;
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

fn appendBytes(dst: []u8, src: []const u8) HttpError!usize {
    if (src.len > dst.len) return HttpError.BufferTooSmall;
    @memcpy(dst[0..src.len], src);
    return src.len;
}

fn appendFmt(dst: []u8, comptime fmt: []const u8, args: anytype) HttpError!usize {
    const s = std.fmt.bufPrint(dst, fmt, args) catch return HttpError.BufferTooSmall;
    return s.len;
}

test "HttpClient OTA Range download and KOSync JSON PUT with Content-Length" {
    var tr = MockHttpTransport{};
    tr.pushRx(
        "HTTP/1.1 206 Partial Content\r\n" ++
            "Content-Type: application/octet-stream\r\n" ++
            "ETag: \"v1.2.0\"\r\n" ++
            "Content-Length: 8\r\n" ++
            "\r\n" ++
            "ABCD1234",
    );

    var client = comms.HttpClient.init(tr.transport());
    const head = try client.send(.{
        .method = .get,
        .host = "ota.example.org",
        .path = "/fw/ereader.bin",
        .range = .{ .start = 1024, .end_inclusive = 1031 },
    });
    try testing.expectEqual(@as(u16, 206), head.status_code);
    try testing.expectEqual(@as(?u64, 8), head.content_length);
    try testing.expectEqualStrings("\"v1.2.0\"", head.etag());
    try testing.expect(std.mem.indexOf(u8, tr.txSlice(), "Range: bytes=1024-1031\r\n") != null);

    var body: [16]u8 = undefined;
    const n = try client.readBody(&body);
    try testing.expectEqualStrings("ABCD1234", body[0..n]);
    try testing.expectEqual(@as(usize, 0), try client.readBody(&body));

    // Follow up with a KOSync JSON PUT over the same keep-alive connection.
    tr.pushRx("HTTP/1.1 200 OK\r\nContent-Length: 11\r\n\r\n{\"ok\":true}");
    const put_head = try client.send(.{
        .method = .put,
        .host = "sync.example.org",
        .path = "/syncs/progress",
        .content_type = "application/json",
        .body = "{\"pct\":0.42}",
    });
    try testing.expectEqual(@as(u16, 200), put_head.status_code);
    const n2 = try client.readBody(&body);
    try testing.expectEqualStrings("{\"ok\":true}", body[0..n2]);
}

test "HttpClient streams split-packet RFC 9112 chunked OPDS feed without heap allocation" {
    var tr = MockHttpTransport{ .max_chunk = 3 }; // hostile 3-byte TCP fragments!
    tr.pushRx(
        "HTTP/1.1 200 OK\r\n" ++
            "Content-Type: application/atom+xml\r\n" ++
            "Transfer-Encoding: chunked\r\n" ++
            "\r\n" ++
            "6;ext=1\r\n<feed>\r\n" ++
            "D\r\n<title>Books<\r\n" ++
            "E\r\n/title></feed>\r\n" ++
            "0\r\n" ++
            "X-Trailer: ok\r\n" ++
            "\r\n",
    );

    var client = comms.HttpClient.init(tr.transport());
    const head = try client.send(.{
        .method = .get,
        .host = "opds.example.org",
        .path = "/opds",
    });
    try testing.expect(head.chunked);
    try testing.expectEqualStrings("application/atom+xml", head.contentType());

    var assembled: [64]u8 = undefined;
    var total: usize = 0;
    var small: [5]u8 = undefined;
    while (true) {
        const n = try client.readBody(&small);
        if (n == 0) break;
        @memcpy(assembled[total .. total + n], small[0..n]);
        total += n;
    }
    try testing.expectEqualStrings("<feed><title>Books</title></feed>", assembled[0..total]);
}

test "HttpClient refuses CL+TE request smuggling, conflicting CLs, and header injection" {
    // 1. Combined Transfer-Encoding + Content-Length MUST be rejected!
    const smuggled =
        "HTTP/1.1 200 OK\r\n" ++
        "Transfer-Encoding: chunked\r\n" ++
        "Content-Length: 5\r\n";
    try testing.expectError(comms.HttpError.SmugglingDetected, comms.http_client.parseResponseHead(smuggled));

    // 2. Duplicate conflicting Content-Length headers rejected!
    const dup_cl =
        "HTTP/1.1 200 OK\r\n" ++
        "Content-Length: 5\r\n" ++
        "Content-Length: 10\r\n";
    try testing.expectError(comms.HttpError.SmugglingDetected, comms.http_client.parseResponseHead(dup_cl));

    // 3. CRLF header injection in path, host, or custom header rejected!
    var req_buf: [512]u8 = undefined;
    try testing.expectError(comms.HttpError.HeaderInjection, comms.HttpClient.formatRequest(.{
        .host = "opds.example.org\r\nX-Evil: 1",
        .path = "/feed",
    }, &req_buf));
    try testing.expectError(comms.HttpError.HeaderInjection, comms.HttpClient.formatRequest(.{
        .host = "opds.example.org",
        .path = "/feed HTTP/1.1\r\nEvil: 1",
    }, &req_buf));
}

test "HttpClient redirect follower caps hops and strips Authorization on cross-host redirect" {
    var tr = MockHttpTransport{};
    tr.pushRx(
        "HTTP/1.1 302 Found\r\n" ++
            "Location: https://cdn.example.net/book.epub\r\n" ++
            "Content-Length: 0\r\n\r\n" ++
            "HTTP/1.1 200 OK\r\n" ++
            "Content-Length: 4\r\n\r\nEPUB",
    );

    var client = comms.HttpClient.init(tr.transport());
    const final_head = try client.sendFollowingRedirects(.{
        .host = "opds.example.org",
        .path = "/dl/1",
        .authorization = "Bearer topsecret",
    }, 3);
    try testing.expectEqual(@as(u16, 200), final_head.status_code);

    // Verify Authorization appeared in request 1 (opds.example.org) ONLY, NOT in request 2 (cdn.example.net)!
    const tx = tr.txSlice();
    const second_get = std.mem.indexOf(u8, tx, "GET /book.epub HTTP/1.1").?;
    try testing.expect(std.mem.indexOf(u8, tx[0..second_get], "Authorization: Bearer topsecret") != null);
    try testing.expect(std.mem.indexOf(u8, tx[second_get..], "Authorization:") == null);

    // Exceeding redirect cap returns TooManyRedirects.
    var tr2 = MockHttpTransport{};
    tr2.pushRx(
        "HTTP/1.1 301 Moved\r\nLocation: /a\r\nContent-Length: 0\r\n\r\n" ++
            "HTTP/1.1 301 Moved\r\nLocation: /b\r\nContent-Length: 0\r\n\r\n",
    );
    var client2 = comms.HttpClient.init(tr2.transport());
    try testing.expectError(comms.HttpError.TooManyRedirects, client2.sendFollowingRedirects(.{
        .host = "opds.example.org",
        .path = "/start",
    }, 1));
}

test "HttpClient enforces keep-alive lifecycle, Connection: close, HTTP/1.0 default close, and unread body guard" {
    var tr = MockHttpTransport{};
    tr.pushRx(
        "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nPART" ++
            "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 2\r\n\r\nOK",
    );

    var client = comms.HttpClient.init(tr.transport());
    _ = try client.send(.{ .host = "opds.example.org", .path = "/1" });

    // Refuses next send while previous response body is still unread!
    try testing.expect(!client.canReuseConnection());
    try testing.expectError(comms.HttpError.UnreadBody, client.send(.{ .host = "opds.example.org", .path = "/2" }));

    var buf: [8]u8 = undefined;
    const n1 = try client.readBody(&buf);
    try testing.expectEqualStrings("PART", buf[0..n1]);
    try testing.expect(client.canReuseConnection());

    // Second request receives `Connection: close` -> body readable, but further reuse blocked until resetConnection!
    const h2 = try client.send(.{ .host = "opds.example.org", .path = "/2" });
    try testing.expect(!h2.keep_alive);
    const n2 = try client.readBody(&buf);
    try testing.expectEqualStrings("OK", buf[0..n2]);
    try testing.expect(!client.canReuseConnection());
    try testing.expectError(comms.HttpError.ConnectionClosed, client.send(.{ .host = "opds.example.org", .path = "/3" }));

    // HTTP/1.0 defaults to non-keep-alive unless Connection: keep-alive is explicit.
    const h10 = try comms.http_client.parseResponseHead("HTTP/1.0 200 OK\r\nContent-Length: 0\r\n");
    try testing.expectEqual(@as(u8, 0), h10.http_minor);
    try testing.expect(!h10.keep_alive);

    // After reconnecting transport, resetConnection restores reuse cleanly.
    client.resetConnection();
    tr.rx_pos = 0;
    tr.rx_len = 0;
    tr.pushRx("HTTP/1.1 204 No Content\r\n\r\n");
    const h3 = try client.send(.{ .host = "opds.example.org", .path = "/ping" });
    try testing.expectEqual(@as(u16, 204), h3.status_code);
    try testing.expect(client.canReuseConnection());
}

test "HttpClient conditional If-None-Match 304 Not Modified preserves keep-alive and compares weak/strong ETags" {
    var tr = MockHttpTransport{};
    tr.pushRx(
        "HTTP/1.1 304 Not Modified\r\n" ++
            "ETag: W/\"feed-42\"\r\n" ++
            "\r\n" ++
            "HTTP/1.1 200 OK\r\n" ++
            "ETag: \"feed-43\"\r\n" ++
            "Content-Length: 6\r\n" ++
            "\r\n" ++
            "<feed>",
    );

    var client = comms.HttpClient.init(tr.transport());
    const r1 = try client.sendConditional(.{ .host = "opds.example.org", .path = "/catalog.atom" }, "W/\"feed-42\"");
    try testing.expectEqual(comms.ConditionalStatus.not_modified, r1.status);
    try testing.expect(r1.head.isNotModified());
    try testing.expect(client.body_done);
    try testing.expect(client.canReuseConnection());
    try testing.expect(std.mem.indexOf(u8, tr.txSlice(), "If-None-Match: W/\"feed-42\"\r\n") != null);

    // Strong vs weak ETag comparison per RFC 9110 section 8.8.3.2.
    try testing.expect(comms.http_client.etagWeakMatches("W/\"feed-42\"", "\"feed-42\""));
    try testing.expect(!comms.http_client.etagStrongMatches("W/\"feed-42\"", "\"feed-42\""));
    try testing.expect(comms.http_client.etagStrongMatches("\"feed-43\"", "\"feed-43\""));

    // Next request on the SAME keep-alive connection cleanly parses the pipelined 200 response!
    const r2 = try client.sendConditional(.{ .host = "opds.example.org", .path = "/catalog.atom" }, "W/\"feed-42\"");
    try testing.expectEqual(comms.ConditionalStatus.updated, r2.status);
    try testing.expectEqualStrings("\"feed-43\"", r2.head.etag());
    var body: [16]u8 = undefined;
    const n = try client.readBody(&body);
    try testing.expectEqualStrings("<feed>", body[0..n]);
}

test "HttpClient strict RFC 9112 chunked hardening rejects underscore/plus sizes, bad trailers, and duplicate TE" {
    // 1. Duplicate Transfer-Encoding or double chunked smuggling rejected.
    try testing.expectError(
        comms.HttpError.SmugglingDetected,
        comms.http_client.parseResponseHead("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nTransfer-Encoding: chunked\r\n"),
    );
    try testing.expectError(
        comms.HttpError.SmugglingDetected,
        comms.http_client.parseResponseHead("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked, gzip\r\n"),
    );

    // 2. Zig parseInt accepts `1_0` and `+4`, so strict hex parser MUST reject both!
    var tr1 = MockHttpTransport{};
    tr1.pushRx("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n1_0\r\nabcdefghijklmnop\r\n0\r\n\r\n");
    var c1 = comms.HttpClient.init(tr1.transport());
    _ = try c1.send(.{ .host = "opds.example.org", .path = "/bad1" });
    var out: [32]u8 = undefined;
    try testing.expectError(comms.HttpError.MalformedChunk, c1.readBody(&out));
    try testing.expect(!c1.canReuseConnection());

    var tr2 = MockHttpTransport{};
    tr2.pushRx("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n+4\r\nabcd\r\n0\r\n\r\n");
    var c2 = comms.HttpClient.init(tr2.transport());
    _ = try c2.send(.{ .host = "opds.example.org", .path = "/bad2" });
    try testing.expectError(comms.HttpError.MalformedChunk, c2.readBody(&out));

    // 3. Malformed trailer without colon rejected and latches protocol fault.
    var tr3 = MockHttpTransport{};
    tr3.pushRx("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nhi\r\n0\r\nGarbageTrailerLine\r\n\r\n");
    var c3 = comms.HttpClient.init(tr3.transport());
    _ = try c3.send(.{ .host = "opds.example.org", .path = "/bad3" });
    const got = try c3.readBody(&out);
    try testing.expectEqualStrings("hi", out[0..got]);
    try testing.expectError(comms.HttpError.MalformedChunk, c3.readBody(&out));
    try testing.expect(!c3.canReuseConnection());
}

test "HttpClient rejects non-digit status codes and parses query-only redirect authority safely" {
    try testing.expectError(comms.HttpError.MalformedStatusLine, comms.http_client.parseResponseHead("HTTP/1.1 +20 OK"));
    try testing.expectError(comms.HttpError.MalformedStatusLine, comms.http_client.parseResponseHead("HTTP/1.1 2_0 OK"));
    try testing.expectError(comms.HttpError.MalformedStatusLine, comms.http_client.parseResponseHead("HTTP/1.1 200Extra"));

    var tr = MockHttpTransport{};
    tr.pushRx("HTTP/1.1 302 Found\r\nLocation: http://cdn.example.org?page=2#sec\r\nContent-Length: 0\r\n\r\n");
    tr.pushRx("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nOK");
    var client = comms.HttpClient.init(tr.transport());
    const head = try client.sendFollowingRedirects(.{
        .host = "opds.example.org",
        .path = "/feed",
        .authorization = "Bearer topsecret",
    }, 2);
    try testing.expectEqual(@as(u16, 200), head.status_code);
    try testing.expect(std.mem.indexOf(u8, tr.txSlice(), "GET /?page=2 HTTP/1.1\r\nHost: cdn.example.org\r\n") != null);
    try testing.expect(std.mem.indexOf(u8, tr.txSlice(), "topsecret") == null or
        std.mem.lastIndexOf(u8, tr.txSlice(), "topsecret").? < std.mem.indexOf(u8, tr.txSlice(), "cdn.example.org").?);

    // Reject userinfo '@' authority in redirect target.
    var tr2 = MockHttpTransport{};
    tr2.pushRx("HTTP/1.1 302 Found\r\nLocation: https://user@evil.example/x\r\nContent-Length: 0\r\n\r\n");
    var c2 = comms.HttpClient.init(tr2.transport());
    try testing.expectError(comms.HttpError.MalformedHeader, c2.sendFollowingRedirects(.{
        .host = "opds.example.org",
        .path = "/feed",
    }, 2));
}

test "HttpClient.initInPlace initializes without by-value copy and handles pipelined responses" {
    var tr = MockHttpTransport{};
    tr.pushRx("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nOK");
    tr.pushRx("HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nNEXT");

    var client: comms.HttpClient = undefined;
    client.initInPlace(tr.transport());

    const h1 = try client.send(.{ .host = "opds.example.org", .path = "/one" });
    try testing.expectEqual(@as(u16, 200), h1.status_code);
    var body1: [8]u8 = undefined;
    const n1 = try client.readBody(&body1);
    try testing.expectEqualStrings("OK", body1[0..n1]);
    try testing.expect(client.canReuseConnection());

    const h2 = try client.send(.{ .host = "opds.example.org", .path = "/two" });
    try testing.expectEqual(@as(u16, 200), h2.status_code);
    var body2: [8]u8 = undefined;
    const n2 = try client.readBody(&body2);
    try testing.expectEqualStrings("NEXT", body2[0..n2]);
}

const comms = @import("root.zig");
const testing = std.testing;

const MockHttpTransport = struct {
    tx_buf: [2048]u8 = @splat(0),
    tx_len: usize = 0,
    rx_buf: [4096]u8 = @splat(0),
    rx_pos: usize = 0,
    rx_len: usize = 0,
    max_chunk: usize = 4096,

    fn transport(self: *MockHttpTransport) comms.Transport {
        return .{
            .ptr = @ptrCast(self),
            .writeAll = writeAllFn,
            .readSome = readSomeFn,
        };
    }

    fn pushRx(self: *MockHttpTransport, s: []const u8) void {
        const n = @min(s.len, self.rx_buf.len - self.rx_len);
        @memcpy(self.rx_buf[self.rx_len .. self.rx_len + n], s[0..n]);
        self.rx_len += n;
    }

    fn txSlice(self: *const MockHttpTransport) []const u8 {
        return self.tx_buf[0..self.tx_len];
    }

    fn writeAllFn(raw: *anyopaque, bytes: []const u8) comms.HttpError!void {
        const self: *MockHttpTransport = @ptrCast(@alignCast(raw));
        if (self.tx_len + bytes.len > self.tx_buf.len) return comms.HttpError.BufferTooSmall;
        @memcpy(self.tx_buf[self.tx_len .. self.tx_len + bytes.len], bytes);
        self.tx_len += bytes.len;
    }

    fn readSomeFn(raw: *anyopaque, out: []u8) comms.HttpError!usize {
        const self: *MockHttpTransport = @ptrCast(@alignCast(raw));
        if (self.rx_pos >= self.rx_len) return 0;
        const avail = self.rx_len - self.rx_pos;
        const n = @min(@min(avail, out.len), self.max_chunk);
        @memcpy(out[0..n], self.rx_buf[self.rx_pos .. self.rx_pos + n]);
        self.rx_pos += n;
        return n;
    }
};
