//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding RFC 9110 / RFC 9112 HTTP/1.1 client with keep-alive
//! connection pooling, stateful chunked transfer decoding, byte-range requests
//! (206 Partial Content), redirect following, and pluggable TLS transport.

const std = @import("std");
const types = @import("types.zig");
const transport_mod = @import("transport.zig");

pub const Scheme = enum { http, https };

pub const Method = enum {
    GET,
    HEAD,
    POST,
    PUT,
    DELETE,
    PATCH,

    pub fn asBytes(self: Method) []const u8 {
        return switch (self) {
            .GET => "GET",
            .HEAD => "HEAD",
            .POST => "POST",
            .PUT => "PUT",
            .DELETE => "DELETE",
            .PATCH => "PATCH",
        };
    }
};

pub const Header = struct {
    name: []const u8,
    value: []const u8,
};

pub const ByteRange = struct {
    start: u64,
    end: ?u64 = null,
};

pub const ContentRange = struct {
    start: u64,
    end: u64,
    total: ?u64,
};

pub const ParsedUrl = struct {
    scheme: Scheme,
    host: []const u8,
    port: u16,
    path: []const u8,
    is_ipv6_literal: bool = false,
};

/// Parse an HTTP/HTTPS URL (`http://host[:port][/path]` or `https://[::1]:8443/p`).
pub fn parseUrl(url: []const u8) types.Error!ParsedUrl {
    var scheme: Scheme = .http;
    var rest: []const u8 = undefined;
    if (startsWithIgnoreCase(url, "http://")) {
        scheme = .http;
        rest = url[7..];
    } else if (startsWithIgnoreCase(url, "https://")) {
        scheme = .https;
        rest = url[8..];
    } else {
        return error.InvalidAddress;
    }
    if (rest.len == 0) return error.InvalidAddress;
    for (rest) |ch| {
        if (ch <= 0x20 or ch >= 0x7f) return error.InvalidAddress;
    }

    const path_idx = std.mem.indexOfAny(u8, rest, "/?#") orelse rest.len;
    const authority = rest[0..path_idx];
    const path = if (path_idx < rest.len and rest[path_idx] == '/') rest[path_idx..] else "/";
    if (authority.len == 0) return error.InvalidAddress;

    const default_port: u16 = if (scheme == .https) 443 else 80;
    if (authority[0] == '[') {
        const close_idx = std.mem.indexOfScalar(u8, authority, ']') orelse return error.InvalidAddress;
        const host = authority[1..close_idx];
        if (host.len == 0) return error.InvalidAddress;
        var port = default_port;
        if (close_idx + 1 < authority.len) {
            if (authority[close_idx + 1] != ':') return error.InvalidAddress;
            port = parsePort(authority[close_idx + 2 ..]) orelse return error.InvalidAddress;
        }
        return .{ .scheme = scheme, .host = host, .port = port, .path = path, .is_ipv6_literal = true };
    }

    if (std.mem.lastIndexOfScalar(u8, authority, ':')) |colon| {
        const host = authority[0..colon];
        if (host.len == 0) return error.InvalidAddress;
        const port = parsePort(authority[colon + 1 ..]) orelse return error.InvalidAddress;
        return .{ .scheme = scheme, .host = host, .port = port, .path = path };
    }

    return .{ .scheme = scheme, .host = authority, .port = default_port, .path = path };
}

fn parsePort(s: []const u8) ?u16 {
    if (s.len == 0 or s.len > 5) return null;
    return std.fmt.parseInt(u16, s, 10) catch null;
}

pub const RequestOptions = struct {
    method: Method = .GET,
    url: []const u8,
    headers: []const Header = &.{},
    range: ?ByteRange = null,
    body: []const u8 = &.{},
    keep_alive: bool = true,
    follow_redirects: bool = true,
    max_redirects: u8 = 5,
    allow_https_downgrade: bool = false,
};

/// Format a complete RFC 9112 HTTP/1.1 request into `out`.
pub fn formatRequest(out: []u8, url: ParsedUrl, opts: RequestOptions) types.Error!usize {
    if (url.path.len == 0 or url.host.len == 0) return error.MalformedPacket;
    for (url.path) |ch| {
        if (ch <= 0x20 or ch >= 0x7f) return error.MalformedPacket;
    }
    for (url.host) |ch| {
        if (ch <= 0x20 or ch >= 0x7f) return error.MalformedPacket;
    }
    var pos: usize = 0;
    try appendSlice(out, &pos, opts.method.asBytes());
    try appendSlice(out, &pos, " ");
    try appendSlice(out, &pos, url.path);
    try appendSlice(out, &pos, " HTTP/1.1\r\nHost: ");
    if (url.is_ipv6_literal) try appendSlice(out, &pos, "[");
    try appendSlice(out, &pos, url.host);
    if (url.is_ipv6_literal) try appendSlice(out, &pos, "]");
    const default_port: u16 = if (url.scheme == .https) 443 else 80;
    if (url.port != default_port) {
        try appendSlice(out, &pos, ":");
        var pbuf: [8]u8 = undefined;
        const pstr = std.fmt.bufPrint(&pbuf, "{d}", .{url.port}) catch return error.BufferTooSmall;
        try appendSlice(out, &pos, pstr);
    }
    try appendSlice(out, &pos, "\r\nConnection: ");
    try appendSlice(out, &pos, if (opts.keep_alive) "keep-alive\r\n" else "close\r\n");

    if (opts.range) |r| {
        try appendSlice(out, &pos, "Range: bytes=");
        var rbuf: [48]u8 = undefined;
        const rstr = if (r.end) |e|
            std.fmt.bufPrint(&rbuf, "{d}-{d}\r\n", .{ r.start, e }) catch return error.BufferTooSmall
        else
            std.fmt.bufPrint(&rbuf, "{d}-\r\n", .{r.start}) catch return error.BufferTooSmall;
        try appendSlice(out, &pos, rstr);
    }

    if (opts.body.len > 0 or opts.method == .POST or opts.method == .PUT or opts.method == .PATCH) {
        var cbuf: [40]u8 = undefined;
        const cstr = std.fmt.bufPrint(&cbuf, "Content-Length: {d}\r\n", .{opts.body.len}) catch return error.BufferTooSmall;
        try appendSlice(out, &pos, cstr);
    }

    for (opts.headers) |h| {
        // Reject CRLF header injection.
        if (containsCrLf(h.name) or containsCrLf(h.value)) return error.MalformedPacket;
        try appendSlice(out, &pos, h.name);
        try appendSlice(out, &pos, ": ");
        try appendSlice(out, &pos, h.value);
        try appendSlice(out, &pos, "\r\n");
    }

    try appendSlice(out, &pos, "\r\n");
    try appendSlice(out, &pos, opts.body);
    return pos;
}

pub const ResponseHead = struct {
    status_code: u16,
    header_bytes: usize,
    content_length: ?u64 = null,
    chunked: bool = false,
    keep_alive: bool = true,
    location: ?[]const u8 = null,
    content_range: ?ContentRange = null,
    etag: ?[]const u8 = null,
};

/// Parse HTTP/1.1 response status line and headers up to `\r\n\r\n`.
/// Returns `null` if the full header block has not arrived yet.
pub fn parseResponseHead(buf: []const u8) types.Error!?ResponseHead {
    const end_idx = std.mem.indexOf(u8, buf, "\r\n\r\n") orelse return null;
    const head = buf[0..end_idx];
    const first_crlf = std.mem.indexOf(u8, head, "\r\n") orelse head.len;
    const status_line = head[0..first_crlf];

    if (status_line.len < 12 or !std.mem.startsWith(u8, status_line, "HTTP/1.")) {
        return error.MalformedPacket;
    }
    const minor = status_line[7];
    if (minor != '0' and minor != '1') return error.MalformedPacket;
    if (status_line[8] != ' ') return error.MalformedPacket;
    const code = std.fmt.parseInt(u16, status_line[9..12], 10) catch return error.MalformedPacket;
    if (code < 100 or code > 599) return error.MalformedPacket;

    var res: ResponseHead = .{
        .status_code = code,
        .header_bytes = end_idx + 4,
        .keep_alive = (minor == '1'),
    };

    var pos: usize = if (first_crlf < head.len) first_crlf + 2 else head.len;
    while (pos < head.len) {
        const next_crlf = std.mem.indexOfPos(u8, head, pos, "\r\n") orelse head.len;
        const line = head[pos..next_crlf];
        pos = if (next_crlf < head.len) next_crlf + 2 else head.len;
        if (line.len == 0) continue;

        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.MalformedPacket;
        const name = trimOws(line[0..colon]);
        const value = trimOws(line[colon + 1 ..]);
        if (name.len == 0) return error.MalformedPacket;

        if (eqlIgnoreCase(name, "content-length")) {
            const cl = std.fmt.parseInt(u64, value, 10) catch return error.MalformedPacket;
            // RFC 9112 §6.3: conflicting Content-Length headers are a smuggling error.
            if (res.content_length) |prev| {
                if (prev != cl) return error.MalformedPacket;
            }
            res.content_length = cl;
        } else if (eqlIgnoreCase(name, "transfer-encoding")) {
            if (containsIgnoreCase(value, "chunked")) res.chunked = true;
        } else if (eqlIgnoreCase(name, "connection")) {
            if (containsIgnoreCase(value, "keep-alive")) {
                if (!containsIgnoreCase(value, "close")) res.keep_alive = true;
            }
            if (containsIgnoreCase(value, "close")) res.keep_alive = false;
        } else if (eqlIgnoreCase(name, "location")) {
            res.location = value;
        } else if (eqlIgnoreCase(name, "etag")) {
            res.etag = value;
        } else if (eqlIgnoreCase(name, "content-range")) {
            res.content_range = parseContentRange(value);
        }
    }

    // RFC 9112 §6.3: Transfer-Encoding overrides Content-Length; disallow reuse if both appeared.
    if (res.chunked) {
        if (res.content_length != null) res.keep_alive = false;
        res.content_length = null;
    }
    return res;
}

/// Parse `Content-Range: bytes <start>-<end>/<total|*>` header value.
pub fn parseContentRange(val: []const u8) ?ContentRange {
    if (!startsWithIgnoreCase(val, "bytes ")) return null;
    const rest = trimOws(val[6..]);
    const dash = std.mem.indexOfScalar(u8, rest, '-') orelse return null;
    const slash = std.mem.indexOfScalarPos(u8, rest, dash + 1, '/') orelse return null;
    const start = std.fmt.parseInt(u64, rest[0..dash], 10) catch return null;
    const end = std.fmt.parseInt(u64, rest[dash + 1 .. slash], 10) catch return null;
    if (end < start) return null;
    const total_str = rest[slash + 1 ..];
    const total: ?u64 = if (std.mem.eql(u8, total_str, "*"))
        null
    else
        std.fmt.parseInt(u64, total_str, 10) catch return null;
    return .{ .start = start, .end = end, .total = total };
}

/// Stateful zero-alloc RFC 9112 Section 7.1 chunked transfer-encoding decoder.
pub const ChunkedDecoder = struct {
    const State = enum {
        size_hex,
        size_ext,
        size_lf,
        data,
        data_cr,
        data_lf,
        trailer_start,
        trailer_line,
        trailer_line_lf,
        trailer_end_lf,
        done,
    };

    pub const max_chunk_ext_bytes: usize = 256;
    pub const max_trailer_bytes: usize = 2048;

    state: State = .size_hex,
    chunk_remaining: u64 = 0,
    saw_hex_digit: bool = false,
    ext_bytes: usize = 0,
    trailer_bytes: usize = 0,

    pub const StepResult = struct {
        consumed: usize,
        written: usize,
        done: bool,
    };

    pub fn decode(self: *ChunkedDecoder, input: []const u8, out: []u8) types.Error!StepResult {
        var in_pos: usize = 0;
        var out_pos: usize = 0;

        while (in_pos < input.len and self.state != .done) {
            const b = input[in_pos];
            switch (self.state) {
                .size_hex => {
                    if (hexVal(b)) |nib| {
                        self.saw_hex_digit = true;
                        if (self.chunk_remaining > (std.math.maxInt(u64) >> 4)) {
                            return error.MalformedPacket;
                        }
                        self.chunk_remaining = (self.chunk_remaining << 4) | nib;
                        in_pos += 1;
                    } else if (b == ';' or b == ' ' or b == '\t') {
                        if (!self.saw_hex_digit) return error.MalformedPacket;
                        self.ext_bytes = 0;
                        self.state = .size_ext;
                        in_pos += 1;
                    } else if (b == '\r') {
                        if (!self.saw_hex_digit) return error.MalformedPacket;
                        self.state = .size_lf;
                        in_pos += 1;
                    } else {
                        return error.MalformedPacket;
                    }
                },
                .size_ext => {
                    in_pos += 1;
                    if (b == '\r') {
                        self.state = .size_lf;
                    } else if (b == '\n') {
                        return error.MalformedPacket;
                    } else {
                        self.ext_bytes += 1;
                        if (self.ext_bytes > max_chunk_ext_bytes) return error.MessageTooLarge;
                    }
                },
                .size_lf => {
                    if (b != '\n') return error.MalformedPacket;
                    in_pos += 1;
                    self.saw_hex_digit = false;
                    self.state = if (self.chunk_remaining == 0) .trailer_start else .data;
                },
                .data => {
                    const avail_out = out.len - out_pos;
                    if (avail_out == 0) break;
                    const take: usize = @intCast(@min(@min(@as(u64, input.len - in_pos), self.chunk_remaining), @as(u64, avail_out)));
                    @memcpy(out[out_pos .. out_pos + take], input[in_pos .. in_pos + take]);
                    in_pos += take;
                    out_pos += take;
                    self.chunk_remaining -= take;
                    if (self.chunk_remaining == 0) self.state = .data_cr;
                },
                .data_cr => {
                    if (b != '\r') return error.MalformedPacket;
                    in_pos += 1;
                    self.state = .data_lf;
                },
                .data_lf => {
                    if (b != '\n') return error.MalformedPacket;
                    in_pos += 1;
                    self.state = .size_hex;
                },
                .trailer_start => {
                    in_pos += 1;
                    if (b == '\r') {
                        self.state = .trailer_end_lf;
                    } else if (b == '\n') {
                        return error.MalformedPacket;
                    } else {
                        self.trailer_bytes += 1;
                        if (self.trailer_bytes > max_trailer_bytes) return error.MessageTooLarge;
                        self.state = .trailer_line;
                    }
                },
                .trailer_line => {
                    in_pos += 1;
                    if (b == '\r') {
                        self.state = .trailer_line_lf;
                    } else if (b == '\n') {
                        return error.MalformedPacket;
                    } else {
                        self.trailer_bytes += 1;
                        if (self.trailer_bytes > max_trailer_bytes) return error.MessageTooLarge;
                    }
                },
                .trailer_line_lf => {
                    if (b != '\n') return error.MalformedPacket;
                    in_pos += 1;
                    self.trailer_bytes += 1;
                    if (self.trailer_bytes > max_trailer_bytes) return error.MessageTooLarge;
                    self.state = .trailer_start;
                },
                .trailer_end_lf => {
                    if (b != '\n') return error.MalformedPacket;
                    in_pos += 1;
                    self.state = .done;
                },
                .done => break,
            }
        }
        return .{ .consumed = in_pos, .written = out_pos, .done = self.state == .done };
    }
};

/// Bounded static HTTP/1.1 keep-alive connection pool (zero heap alloc).
pub fn ConnectionPool(comptime max_conns: usize) type {
    return struct {
        const Self = @This();
        pub const max_host_len: usize = 128;
        pub const default_idle_timeout_ms: u64 = 30_000;

        const Entry = struct {
            in_use: bool = false,
            host_len: u8 = 0,
            host: [max_host_len]u8 = @splat(0),
            port: u16 = 0,
            use_tls: bool = false,
            last_used_ms: u64 = 0,
            conn: ?transport_mod.StreamTransport = null,
        };

        entries: [max_conns]Entry = @splat(.{}),
        idle_timeout_ms: u64 = default_idle_timeout_ms,
        reused_hits: u32 = 0,
        new_dials: u32 = 0,

        pub fn acquire(
            self: *Self,
            dialer: transport_mod.Dialer,
            host: []const u8,
            port: u16,
            use_tls: bool,
            now_ms: u64,
        ) types.Error!transport_mod.StreamTransport {
            self.evictExpired(now_ms);
            for (&self.entries) |*e| {
                if (!e.in_use or e.conn == null) continue;
                if (e.port == port and e.use_tls == use_tls and
                    eqlIgnoreCase(e.host[0..e.host_len], host))
                {
                    const conn = e.conn.?;
                    e.in_use = false;
                    e.conn = null;
                    self.reused_hits +|= 1;
                    return conn;
                }
            }
            self.new_dials +|= 1;
            return dialer.connect(host, port, use_tls, now_ms);
        }

        pub fn release(
            self: *Self,
            host: []const u8,
            port: u16,
            use_tls: bool,
            conn: transport_mod.StreamTransport,
            keep_alive: bool,
            now_ms: u64,
        ) void {
            if (!keep_alive or host.len > max_host_len) {
                conn.close();
                return;
            }
            var target: ?*Entry = null;
            var oldest_ms: u64 = std.math.maxInt(u64);
            for (&self.entries) |*e| {
                if (!e.in_use) {
                    target = e;
                    break;
                }
                if (e.last_used_ms < oldest_ms) {
                    oldest_ms = e.last_used_ms;
                    target = e;
                }
            }
            if (target) |slot| {
                if (slot.in_use) {
                    if (slot.conn) |old| old.close();
                }
                slot.in_use = true;
                slot.host_len = @intCast(host.len);
                @memcpy(slot.host[0..host.len], host);
                slot.port = port;
                slot.use_tls = use_tls;
                slot.last_used_ms = now_ms;
                slot.conn = conn;
            } else {
                conn.close();
            }
        }

        pub fn evictExpired(self: *Self, now_ms: u64) void {
            for (&self.entries) |*e| {
                if (!e.in_use) continue;
                if (now_ms >= e.last_used_ms and (now_ms - e.last_used_ms) >= self.idle_timeout_ms) {
                    if (e.conn) |c| c.close();
                    e.in_use = false;
                    e.conn = null;
                }
            }
        }

        pub fn closeAll(self: *Self) void {
            for (&self.entries) |*e| {
                if (e.in_use) {
                    if (e.conn) |c| c.close();
                    e.in_use = false;
                    e.conn = null;
                }
            }
        }
    };
}

pub const Response = struct {
    status_code: u16,
    body_len: usize,
    content_range: ?ContentRange = null,
    redirects_followed: u8 = 0,
    used_tls: bool = false,
};

/// High-level HTTP/1.1 client with keep-alive pool, redirects, chunked & range support.
pub const Client = struct {
    pool: ConnectionPool(4) = .{},
    req_buf: [2048]u8 = @splat(0),
    rx_buf: [4096]u8 = @splat(0),
    url_buf: [256]u8 = @splat(0),

    pub fn execute(
        self: *Client,
        dialer: transport_mod.Dialer,
        opts: RequestOptions,
        body_out: []u8,
        now_ms: u64,
    ) types.Error!Response {
        var cur_opts = opts;
        var redirects: u8 = 0;
        var safe_headers: [32]Header = undefined;

        while (true) {
            const url = try parseUrl(cur_opts.url);
            const use_tls = (url.scheme == .https);
            const conn = try self.pool.acquire(dialer, url.host, url.port, use_tls, now_ms);
            var conn_released = false;
            errdefer if (!conn_released) conn.close();

            const req_len = try formatRequest(&self.req_buf, url, cur_opts);
            try conn.writeAll(self.req_buf[0..req_len]);

            const res = try self.readResponse(conn, cur_opts.method, body_out);

            conn_released = true;
            self.pool.release(url.host, url.port, use_tls, conn, cur_opts.keep_alive and res.head.keep_alive, now_ms);

            if (cur_opts.follow_redirects and isRedirectStatus(res.head.status_code)) {
                if (res.head.location) |loc| {
                    if (redirects >= cur_opts.max_redirects) return error.InvalidState;
                    redirects += 1;
                    // Snapshot origin before `resolveLocation` mutates `self.url_buf`.
                    var prev_host_buf: [256]u8 = undefined;
                    if (url.host.len > prev_host_buf.len) return error.BufferTooSmall;
                    @memcpy(prev_host_buf[0..url.host.len], url.host);
                    const prev_host = prev_host_buf[0..url.host.len];
                    const prev_scheme = url.scheme;
                    const prev_port = url.port;

                    const next_url = try resolveLocation(&self.url_buf, url, loc);
                    const next_parsed = try parseUrl(next_url);
                    if (prev_scheme == .https and next_parsed.scheme == .http and !cur_opts.allow_https_downgrade) {
                        return error.InvalidState;
                    }
                    const same_origin = (prev_scheme == next_parsed.scheme) and
                        (prev_port == next_parsed.port) and
                        eqlIgnoreCase(prev_host, next_parsed.host);
                    if (!same_origin and hasSensitiveHeader(cur_opts.headers)) {
                        var kept: usize = 0;
                        for (cur_opts.headers) |h| {
                            if (isSensitiveRedirectHeader(h.name)) continue;
                            if (kept >= safe_headers.len) return error.BufferTooSmall;
                            safe_headers[kept] = h;
                            kept += 1;
                        }
                        cur_opts.headers = safe_headers[0..kept];
                    }
                    cur_opts.url = next_url;
                    if (res.head.status_code == 303 or
                        ((res.head.status_code == 301 or res.head.status_code == 302) and cur_opts.method == .POST))
                    {
                        cur_opts.method = .GET;
                        cur_opts.body = &.{};
                    }
                    continue;
                }
            }

            return .{
                .status_code = res.head.status_code,
                .body_len = res.body_len,
                .content_range = res.head.content_range,
                .redirects_followed = redirects,
                .used_tls = conn.isEncrypted(),
            };
        }
    }

    const ReadResult = struct {
        head: ResponseHead,
        body_len: usize,
    };

    fn readResponse(
        self: *Client,
        conn: transport_mod.StreamTransport,
        method: Method,
        body_out: []u8,
    ) types.Error!ReadResult {
        // Read header bytes without over-reading past `\r\n\r\n` so keep-alive
        // connections never consume bytes belonging to the next response.
        var rx_len: usize = 0;
        var parsed_head: ?ResponseHead = null;

        while (parsed_head == null) {
            if (rx_len >= self.rx_buf.len) return error.BufferTooSmall;
            const n = try conn.read(self.rx_buf[rx_len .. rx_len + 1]);
            if (n == 0) return error.MalformedPacket;
            rx_len += n;
            if (rx_len >= 4 and std.mem.eql(u8, self.rx_buf[rx_len - 4 .. rx_len], "\r\n\r\n")) {
                parsed_head = try parseResponseHead(self.rx_buf[0..rx_len]);
            }
        }

        var head = parsed_head.?;
        if (method == .HEAD or head.status_code == 204 or head.status_code == 304) {
            return .{ .head = head, .body_len = 0 };
        }

        var body_pos: usize = 0;

        if (head.chunked) {
            var dec: ChunkedDecoder = .{};
            while (dec.state != .done) {
                var byte: [1]u8 = undefined;
                const n = try conn.read(&byte);
                if (n == 0) return error.MalformedPacket;
                const step = try dec.decode(&byte, body_out[body_pos..]);
                body_pos += step.written;
                if (step.consumed == 0 and body_pos == body_out.len) {
                    return error.BufferTooSmall;
                }
            }
            return .{ .head = head, .body_len = body_pos };
        }

        if (head.content_length) |cl| {
            if (cl > body_out.len) return error.BufferTooSmall;
            const target: usize = @intCast(cl);
            while (body_pos < target) {
                const n = try conn.read(body_out[body_pos..target]);
                if (n == 0) return error.MalformedPacket;
                body_pos += n;
            }
            return .{ .head = head, .body_len = body_pos };
        }

        // Read until EOF; close-delimited responses cannot be reused.
        head.keep_alive = false;
        while (body_pos < body_out.len) {
            const n = conn.read(body_out[body_pos..]) catch |err| {
                if (err == error.NotConnected) break;
                return err;
            };
            if (n == 0) break;
            body_pos += n;
        }
        return .{ .head = head, .body_len = body_pos };
    }
};

fn isRedirectStatus(code: u16) bool {
    return code == 301 or code == 302 or code == 303 or code == 307 or code == 308;
}

fn isSensitiveRedirectHeader(name: []const u8) bool {
    return eqlIgnoreCase(name, "authorization") or
        eqlIgnoreCase(name, "cookie") or
        eqlIgnoreCase(name, "proxy-authorization");
}

fn hasSensitiveHeader(headers: []const Header) bool {
    for (headers) |h| {
        if (isSensitiveRedirectHeader(h.name)) return true;
    }
    return false;
}

fn resolveLocation(out: []u8, base: ParsedUrl, loc: []const u8) types.Error![]const u8 {
    if (startsWithIgnoreCase(loc, "http://") or startsWithIgnoreCase(loc, "https://")) {
        if (loc.len > out.len) return error.BufferTooSmall;
        std.mem.copyForwards(u8, out[0..loc.len], loc);
        return out[0..loc.len];
    }
    // Copy `base.host` (and `loc` if aliasing `out`) into stack storage so
    // chained relative redirects never invoke overlapping `@memcpy` on `out`.
    var host_copy: [256]u8 = undefined;
    if (base.host.len > host_copy.len) return error.BufferTooSmall;
    @memcpy(host_copy[0..base.host.len], base.host);
    const host_slice = host_copy[0..base.host.len];

    var loc_copy: [256]u8 = undefined;
    const out_start = @intFromPtr(out.ptr);
    const out_end = out_start + out.len;
    const loc_start = @intFromPtr(loc.ptr);
    const loc_slice: []const u8 = if (loc.len > 0 and loc_start >= out_start and loc_start < out_end) blk: {
        if (loc.len > loc_copy.len) return error.BufferTooSmall;
        @memcpy(loc_copy[0..loc.len], loc);
        break :blk loc_copy[0..loc.len];
    } else loc;

    var pos: usize = 0;
    try appendSlice(out, &pos, if (base.scheme == .https) "https://" else "http://");
    if (base.is_ipv6_literal) try appendSlice(out, &pos, "[");
    try appendSlice(out, &pos, host_slice);
    if (base.is_ipv6_literal) try appendSlice(out, &pos, "]");
    const default_port: u16 = if (base.scheme == .https) 443 else 80;
    if (base.port != default_port) {
        try appendSlice(out, &pos, ":");
        var pbuf: [8]u8 = undefined;
        const pstr = std.fmt.bufPrint(&pbuf, "{d}", .{base.port}) catch return error.BufferTooSmall;
        try appendSlice(out, &pos, pstr);
    }
    if (loc_slice.len == 0 or loc_slice[0] != '/') try appendSlice(out, &pos, "/");
    try appendSlice(out, &pos, loc_slice);
    return out[0..pos];
}

fn appendSlice(out: []u8, pos: *usize, s: []const u8) types.Error!void {
    if (pos.* + s.len > out.len) return error.BufferTooSmall;
    @memcpy(out[pos.* .. pos.* + s.len], s);
    pos.* += s.len;
}

fn trimOws(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t");
}

fn containsCrLf(s: []const u8) bool {
    return std.mem.indexOfAny(u8, s, "\r\n") != null;
}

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

fn containsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (eqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

fn hexVal(c: u8) ?u4 {
    if (c >= '0' and c <= '9') return @intCast(c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(c - 'a' + 10);
    if (c >= 'A' and c <= 'F') return @intCast(c - 'A' + 10);
    return null;
}

const testing = std.testing;

test "HTTP/1.1 URL parser handles IPv4, IPv6, custom ports, and rejects bad URLs" {
    const url1 = try parseUrl("https://api.ra8.local:8443/v1/ota?fw=2");
    try testing.expectEqual(Scheme.https, url1.scheme);
    try testing.expectEqualStrings("api.ra8.local", url1.host);
    try testing.expectEqual(@as(u16, 8443), url1.port);
    try testing.expectEqualStrings("/v1/ota?fw=2", url1.path);

    const url2 = try parseUrl("http://[fe80::1]:8080/status");
    try testing.expect(url2.is_ipv6_literal);
    try testing.expectEqualStrings("fe80::1", url2.host);
    try testing.expectEqual(@as(u16, 8080), url2.port);

    try testing.expectError(error.InvalidAddress, parseUrl("ftp://example.com/file"));
}

test "HTTP/1.1 chunked decoder, keep-alive pooling, range 206, and redirect following" {
    const MockServer = struct {
        pipe: transport_mod.MemoryPipe(4096) = transport_mod.MemoryPipe(4096).init(true),
        end_a: transport_mod.MemoryPipe(4096).End = undefined,
        end_b: transport_mod.MemoryPipe(4096).End = undefined,
        call_idx: usize = 0,

        fn dial(
            ctx: *anyopaque,
            _: []const u8,
            _: u16,
            use_tls: bool,
            _: u64,
        ) types.Error!transport_mod.StreamTransport {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.pipe.reset(use_tls);
            self.end_a = self.pipe.endA();
            self.end_b = self.pipe.endB();
            self.call_idx += 1;
            // Preload 2 responses on one persistent connection: 302 redirect + 206 chunked!
            const tb = self.end_b.transport();
            try tb.writeAll(
                "HTTP/1.1 302 Found\r\n" ++
                    "Location: /final\r\n" ++
                    "Content-Length: 0\r\n" ++
                    "Connection: keep-alive\r\n\r\n" ++
                    "HTTP/1.1 206 Partial Content\r\n" ++
                    "Content-Range: bytes 10-20/100\r\n" ++
                    "Transfer-Encoding: chunked\r\n" ++
                    "Connection: keep-alive\r\n\r\n" ++
                    "5;ext=1\r\nhello\r\n" ++
                    "6\r\n-world\r\n" ++
                    "0\r\n\r\n",
            );
            return self.end_a.transport();
        }
    };

    var srv: MockServer = .{};
    const dialer: transport_mod.Dialer = .{ .ctx = &srv, .connectFn = MockServer.dial };
    var client: Client = .{};
    var body: [64]u8 = undefined;

    const resp = try client.execute(dialer, .{
        .url = "https://ota.ra8.local/start",
        .range = .{ .start = 10, .end = 20 },
    }, &body, 1000);

    try testing.expectEqual(@as(u16, 206), resp.status_code);
    try testing.expectEqual(@as(u8, 1), resp.redirects_followed);
    try testing.expect(resp.used_tls);
    try testing.expectEqualStrings("hello-world", body[0..resp.body_len]);
    try testing.expectEqual(@as(u64, 10), resp.content_range.?.start);
    try testing.expectEqual(@as(u64, 20), resp.content_range.?.end);
    try testing.expectEqual(@as(?u64, 100), resp.content_range.?.total);
    // Second hop reused the pooled keep-alive connection (1 dial, 1 reuse hit)!
    try testing.expectEqual(@as(u32, 1), client.pool.new_dials);
    try testing.expectEqual(@as(u32, 1), client.pool.reused_hits);
    client.pool.closeAll();
}

test "ChunkedDecoder caps chunk extensions and trailers against zero-progress DoS" {
    var dec: ChunkedDecoder = .{};
    var out: [64]u8 = undefined;
    var ext_input: [ChunkedDecoder.max_chunk_ext_bytes + 16]u8 = @splat('a');
    ext_input[0] = '1';
    ext_input[1] = ';';
    try std.testing.expectError(error.MessageTooLarge, dec.decode(&ext_input, &out));

    var dec2: ChunkedDecoder = .{};
    const zero_chunk = "0\r\n";
    _ = try dec2.decode(zero_chunk, &out);
    var trailer_chunk: [256]u8 = @splat('x');
    var hit_limit = false;
    for (0..16) |_| {
        _ = dec2.decode(&trailer_chunk, &out) catch |err| {
            try std.testing.expectEqual(error.MessageTooLarge, err);
            hit_limit = true;
            break;
        };
    }
    try std.testing.expect(hit_limit);
}

test "HTTP client chained relative redirects, cross-origin header stripping, HTTPS downgrade block, and conn close on format error" {
    const MockServer = struct {
        responses: []const []const u8,
        idx: usize = 0,
        last_req_buf: [2048]u8 = @splat(0),
        last_req_len: usize = 0,
        cur_rx: []const u8 = &.{},
        cur_rx_pos: usize = 0,
        closed_count: usize = 0,
        last_tls: bool = false,

        fn dial(ctx: *anyopaque, _: []const u8, _: u16, use_tls: bool, _: u64) types.Error!transport_mod.StreamTransport {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            s.last_tls = use_tls;
            return .{
                .ctx = s,
                .vtable = &.{
                    .read = readFn,
                    .write = writeFn,
                    .close = closeFn,
                    .isEncrypted = isEncFn,
                },
            };
        }
        fn writeFn(ctx: *anyopaque, data: []const u8) types.Error!usize {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            const n = @min(data.len, s.last_req_buf.len);
            @memcpy(s.last_req_buf[0..n], data[0..n]);
            s.last_req_len = n;
            if (s.idx < s.responses.len) {
                s.cur_rx = s.responses[s.idx];
                s.cur_rx_pos = 0;
                s.idx += 1;
            }
            return data.len;
        }
        fn readFn(ctx: *anyopaque, out: []u8) types.Error!usize {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            if (s.cur_rx_pos >= s.cur_rx.len) return 0;
            const n = @min(out.len, s.cur_rx.len - s.cur_rx_pos);
            @memcpy(out[0..n], s.cur_rx[s.cur_rx_pos .. s.cur_rx_pos + n]);
            s.cur_rx_pos += n;
            return n;
        }
        fn closeFn(ctx: *anyopaque) void {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            s.closed_count += 1;
        }
        fn isEncFn(ctx: *anyopaque) bool {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            return s.last_tls;
        }
    };

    // 1. Chained relative redirects (hop 1 -> hop 2 -> 200 OK) must not panic on overlapping @memcpy.
    {
        const resps = [_][]const u8{
            "HTTP/1.1 302 Found\r\nLocation: /step2\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            "HTTP/1.1 302 Found\r\nLocation: /step3\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok",
        };
        var srv: MockServer = .{ .responses = &resps };
        var cli: Client = .{};
        var body: [32]u8 = undefined;
        const r = try cli.execute(.{ .ctx = &srv, .connectFn = MockServer.dial }, .{
            .url = "http://example.com:8080/step1",
        }, &body, 100);
        try std.testing.expectEqual(@as(u16, 200), r.status_code);
        try std.testing.expectEqual(@as(u8, 2), r.redirects_followed);
        try std.testing.expectEqualStrings("ok", body[0..r.body_len]);
    }

    // 2. Cross-origin redirect strips Authorization and Cookie, preserves benign headers.
    {
        const resps = [_][]const u8{
            "HTTP/1.1 302 Found\r\nLocation: https://other.example/dest\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok",
        };
        var srv: MockServer = .{ .responses = &resps };
        var cli: Client = .{};
        var body: [32]u8 = undefined;
        const hdrs = [_]Header{
            .{ .name = "Authorization", .value = "Bearer secret" },
            .{ .name = "Cookie", .value = "sid=topsecret" },
            .{ .name = "Accept", .value = "application/json" },
        };
        const r = try cli.execute(.{ .ctx = &srv, .connectFn = MockServer.dial }, .{
            .url = "https://origin.example/start",
            .headers = &hdrs,
        }, &body, 100);
        try std.testing.expectEqual(@as(u16, 200), r.status_code);
        const last_req = srv.last_req_buf[0..srv.last_req_len];
        try std.testing.expect(std.mem.indexOf(u8, last_req, "Authorization") == null);
        try std.testing.expect(std.mem.indexOf(u8, last_req, "Cookie") == null);
        try std.testing.expect(std.mem.indexOf(u8, last_req, "Accept: application/json") != null);
    }

    // 3. HTTPS -> HTTP downgrade rejected by default.
    {
        const resps = [_][]const u8{
            "HTTP/1.1 302 Found\r\nLocation: http://origin.example/plain\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
        };
        var srv: MockServer = .{ .responses = &resps };
        var cli: Client = .{};
        var body: [32]u8 = undefined;
        try std.testing.expectError(error.InvalidState, cli.execute(.{ .ctx = &srv, .connectFn = MockServer.dial }, .{
            .url = "https://origin.example/secure",
        }, &body, 100));
    }

    // 4. formatRequest failure closes acquired connection via errdefer.
    {
        var srv: MockServer = .{ .responses = &.{} };
        var cli: Client = .{};
        var body: [32]u8 = undefined;
        const bad_hdrs = [_]Header{.{ .name = "X-Bad", .value = "a\r\nb" }};
        try std.testing.expectError(error.MalformedPacket, cli.execute(.{ .ctx = &srv, .connectFn = MockServer.dial }, .{
            .url = "http://example.com/",
            .headers = &bad_hdrs,
        }, &body, 100));
        try std.testing.expectEqual(@as(usize, 1), srv.closed_count);
    }
}
