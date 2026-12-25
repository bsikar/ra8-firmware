//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap, freestanding HTTP/1.1 client primitives, RFC 3986 URL parser and
//! relative resolver, Base64 / percent-encoding helpers, and incremental
//! response reader (fixed Content-Length, Transfer-Encoding: chunked, and
//! close-delimited bodies).

const std = @import("std");
const traits = @import("traits.zig");

pub const HttpError = traits.TransportError || error{
    InvalidUrl,
    BufferTooSmall,
    HeaderInjection,
    MalformedStatusLine,
    MalformedHeader,
    HeadersTooLarge,
    InvalidChunkedEncoding,
    UnsupportedTransferEncoding,
    TooManyRedirects,
    InsecureScheme,
};

/// Parsed HTTP/HTTPS URL borrowing slices from the source string.
pub const ParsedUrl = struct {
    scheme: traits.Scheme,
    host: []const u8,
    port: u16,
    path_and_query: []const u8,
    user: ?[]const u8 = null,
    pass: ?[]const u8 = null,

    pub fn endpoint(self: ParsedUrl) traits.Endpoint {
        return .{
            .scheme = self.scheme,
            .host = self.host,
            .port = self.port,
        };
    }

    pub fn pathOnly(self: ParsedUrl) []const u8 {
        if (std.mem.indexOfScalar(u8, self.path_and_query, '?')) |q| {
            return if (q == 0) "/" else self.path_and_query[0..q];
        }
        return self.path_and_query;
    }
};

/// Parse `http://` or `https://` URL (stripping any `#fragment`).
pub fn parseUrl(raw_input: []const u8) HttpError!ParsedUrl {
    const raw = if (std.mem.indexOfScalar(u8, raw_input, '#')) |hash|
        raw_input[0..hash]
    else
        raw_input;

    var scheme: traits.Scheme = undefined;
    var rest: []const u8 = undefined;
    if (asciiStartsWithIgnoreCase(raw, "https://")) {
        scheme = .https;
        rest = raw[8..];
    } else if (asciiStartsWithIgnoreCase(raw, "http://")) {
        scheme = .http;
        rest = raw[7..];
    } else {
        return error.InvalidUrl;
    }

    if (rest.len == 0) return error.InvalidUrl;

    const path_pos = std.mem.indexOfAny(u8, rest, "/?");
    const authority = if (path_pos) |idx| rest[0..idx] else rest;
    const path_and_query = if (path_pos) |idx| rest[idx..] else "/";
    if (authority.len == 0) return error.InvalidUrl;

    var user: ?[]const u8 = null;
    var pass: ?[]const u8 = null;
    var host_port = authority;
    if (std.mem.lastIndexOfScalar(u8, authority, '@')) |at| {
        const userinfo = authority[0..at];
        host_port = authority[at + 1 ..];
        if (std.mem.indexOfScalar(u8, userinfo, ':')) |colon| {
            user = userinfo[0..colon];
            pass = userinfo[colon + 1 ..];
        } else {
            user = userinfo;
        }
    }

    var host: []const u8 = undefined;
    var port: u16 = scheme.defaultPort();
    if (host_port.len == 0) return error.InvalidUrl;

    if (host_port[0] == '[') {
        const close = std.mem.indexOfScalar(u8, host_port, ']') orelse return error.InvalidUrl;
        host = host_port[1..close];
        if (host.len == 0) return error.InvalidUrl;
        const after = host_port[close + 1 ..];
        if (after.len > 0) {
            if (after[0] != ':' or after.len == 1) return error.InvalidUrl;
            port = std.fmt.parseInt(u16, after[1..], 10) catch return error.InvalidUrl;
        }
    } else if (std.mem.lastIndexOfScalar(u8, host_port, ':')) |colon| {
        host = host_port[0..colon];
        const port_str = host_port[colon + 1 ..];
        if (host.len == 0 or port_str.len == 0) return error.InvalidUrl;
        port = std.fmt.parseInt(u16, port_str, 10) catch return error.InvalidUrl;
    } else {
        host = host_port;
    }

    if (host.len == 0 or containsCrLf(host) or containsCrLf(path_and_query)) {
        return error.InvalidUrl;
    }

    return .{
        .scheme = scheme,
        .host = host,
        .port = port,
        .path_and_query = path_and_query,
        .user = user,
        .pass = pass,
    };
}

/// Resolve an absolute, protocol-relative, root-relative, query-only, or
/// path-relative `href` against `base` into caller-owned `out`.
pub fn resolveUrl(base: ParsedUrl, raw_href: []const u8, out: []u8) HttpError![]const u8 {
    const href = if (std.mem.indexOfScalar(u8, raw_href, '#')) |hash|
        raw_href[0..hash]
    else
        raw_href;
    if (href.len == 0) return formatOriginPath(base, base.path_and_query, out);

    if (asciiStartsWithIgnoreCase(href, "http://") or asciiStartsWithIgnoreCase(href, "https://")) {
        if (href.len > out.len) return error.BufferTooSmall;
        @memcpy(out[0..href.len], href);
        return out[0..href.len];
    }

    if (std.mem.startsWith(u8, href, "//")) {
        const prefix = base.scheme.name();
        const total = prefix.len + 1 + href.len;
        if (total > out.len) return error.BufferTooSmall;
        @memcpy(out[0..prefix.len], prefix);
        out[prefix.len] = ':';
        @memcpy(out[prefix.len + 1 .. total], href);
        return out[0..total];
    }

    if (href[0] == '/') {
        return formatOriginPath(base, href, out);
    }

    if (href[0] == '?') {
        const base_path = base.pathOnly();
        var path_buf: [512]u8 = undefined;
        if (base_path.len + href.len > path_buf.len) return error.BufferTooSmall;
        @memcpy(path_buf[0..base_path.len], base_path);
        @memcpy(path_buf[base_path.len .. base_path.len + href.len], href);
        return formatOriginPath(base, path_buf[0 .. base_path.len + href.len], out);
    }

    // Relative path: combine base directory with href and normalize `.` / `..`.
    const base_path = base.pathOnly();
    const slash_idx = std.mem.lastIndexOfScalar(u8, base_path, '/') orelse 0;
    const base_dir = if (base_path.len > 0) base_path[0 .. slash_idx + 1] else "/";

    const q_idx = std.mem.indexOfScalar(u8, href, '?');
    const rel_path = if (q_idx) |q| href[0..q] else href;
    const rel_query = if (q_idx) |q| href[q..] else "";

    var combined: [512]u8 = undefined;
    if (base_dir.len + rel_path.len > combined.len) return error.BufferTooSmall;
    @memcpy(combined[0..base_dir.len], base_dir);
    @memcpy(combined[base_dir.len .. base_dir.len + rel_path.len], rel_path);

    var norm_buf: [512]u8 = undefined;
    const norm_path = try normalizePath(combined[0 .. base_dir.len + rel_path.len], &norm_buf);
    if (norm_path.len + rel_query.len > combined.len) return error.BufferTooSmall;
    @memcpy(combined[0..norm_path.len], norm_path);
    @memcpy(combined[norm_path.len .. norm_path.len + rel_query.len], rel_query);
    return formatOriginPath(base, combined[0 .. norm_path.len + rel_query.len], out);
}

fn formatOriginPath(base: ParsedUrl, path_and_query: []const u8, out: []u8) HttpError![]const u8 {
    const is_ipv6 = std.mem.indexOfScalar(u8, base.host, ':') != null;
    const default_port = base.scheme.defaultPort();
    const res = if (is_ipv6 and base.port != default_port)
        std.fmt.bufPrint(out, "{s}://[{s}]:{d}{s}", .{ base.scheme.name(), base.host, base.port, path_and_query })
    else if (is_ipv6)
        std.fmt.bufPrint(out, "{s}://[{s}]{s}", .{ base.scheme.name(), base.host, path_and_query })
    else if (base.port != default_port)
        std.fmt.bufPrint(out, "{s}://{s}:{d}{s}", .{ base.scheme.name(), base.host, base.port, path_and_query })
    else
        std.fmt.bufPrint(out, "{s}://{s}{s}", .{ base.scheme.name(), base.host, path_and_query });
    return res catch return error.BufferTooSmall;
}

fn normalizePath(input: []const u8, out: []u8) HttpError![]const u8 {
    var segs: [32][]const u8 = undefined;
    var seg_count: usize = 0;
    const trailing_slash = input.len > 1 and input[input.len - 1] == '/';

    var it = std.mem.splitScalar(u8, input, '/');
    while (it.next()) |seg| {
        if (seg.len == 0 or std.mem.eql(u8, seg, ".")) continue;
        if (std.mem.eql(u8, seg, "..")) {
            if (seg_count > 0) seg_count -= 1;
            continue;
        }
        if (seg_count >= segs.len) return error.BufferTooSmall;
        segs[seg_count] = seg;
        seg_count += 1;
    }

    var pos: usize = 0;
    if (seg_count == 0) {
        if (out.len < 1) return error.BufferTooSmall;
        out[0] = '/';
        return out[0..1];
    }
    for (segs[0..seg_count]) |seg| {
        if (pos + 1 + seg.len > out.len) return error.BufferTooSmall;
        out[pos] = '/';
        pos += 1;
        @memcpy(out[pos .. pos + seg.len], seg);
        pos += seg.len;
    }
    if (trailing_slash) {
        if (pos + 1 > out.len) return error.BufferTooSmall;
        out[pos] = '/';
        pos += 1;
    }
    return out[0..pos];
}

/// Standard Base64 encoder (RFC 4648) into caller-owned buffer.
pub fn base64Encode(input: []const u8, out: []u8) HttpError![]const u8 {
    const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const out_len = ((input.len + 2) / 3) * 4;
    if (out_len > out.len) return error.BufferTooSmall;

    var i: usize = 0;
    var o: usize = 0;
    while (i + 3 <= input.len) : (i += 3) {
        const v: u24 = (@as(u24, input[i]) << 16) | (@as(u24, input[i + 1]) << 8) | @as(u24, input[i + 2]);
        out[o] = alphabet[(v >> 18) & 0x3F];
        out[o + 1] = alphabet[(v >> 12) & 0x3F];
        out[o + 2] = alphabet[(v >> 6) & 0x3F];
        out[o + 3] = alphabet[v & 0x3F];
        o += 4;
    }
    const rem = input.len - i;
    if (rem == 1) {
        const v: u24 = @as(u24, input[i]) << 16;
        out[o] = alphabet[(v >> 18) & 0x3F];
        out[o + 1] = alphabet[(v >> 12) & 0x3F];
        out[o + 2] = '=';
        out[o + 3] = '=';
        o += 4;
    } else if (rem == 2) {
        const v: u24 = (@as(u24, input[i]) << 16) | (@as(u24, input[i + 1]) << 8);
        out[o] = alphabet[(v >> 18) & 0x3F];
        out[o + 1] = alphabet[(v >> 12) & 0x3F];
        out[o + 2] = alphabet[(v >> 6) & 0x3F];
        out[o + 3] = '=';
        o += 4;
    }
    return out[0..o];
}

/// RFC 3986 percent-encoding for query values.
pub fn urlEncode(input: []const u8, out: []u8) HttpError![]const u8 {
    const hex = "0123456789ABCDEF";
    var pos: usize = 0;
    for (input) |c| {
        const unreserved = (c >= 'A' and c <= 'Z') or
            (c >= 'a' and c <= 'z') or
            (c >= '0' and c <= '9') or
            c == '-' or c == '_' or c == '.' or c == '~';
        if (unreserved) {
            if (pos + 1 > out.len) return error.BufferTooSmall;
            out[pos] = c;
            pos += 1;
        } else {
            if (pos + 3 > out.len) return error.BufferTooSmall;
            out[pos] = '%';
            out[pos + 1] = hex[c >> 4];
            out[pos + 2] = hex[c & 0x0F];
            pos += 3;
        }
    }
    return out[0..pos];
}

/// Percent-decoding (`+` optionally treated as space for form/query decoding).
pub fn urlDecode(input: []const u8, plus_as_space: bool, out: []u8) HttpError![]const u8 {
    var pos: usize = 0;
    var i: usize = 0;
    while (i < input.len) {
        if (pos >= out.len) return error.BufferTooSmall;
        if (input[i] == '%' and i + 2 < input.len) {
            const hi = hexVal(input[i + 1]) orelse return error.InvalidUrl;
            const lo = hexVal(input[i + 2]) orelse return error.InvalidUrl;
            out[pos] = (@as(u8, hi) << 4) | lo;
            pos += 1;
            i += 3;
        } else if (plus_as_space and input[i] == '+') {
            out[pos] = ' ';
            pos += 1;
            i += 1;
        } else {
            out[pos] = input[i];
            pos += 1;
            i += 1;
        }
    }
    return out[0..pos];
}

pub fn hexVal(c: u8) ?u4 {
    if (c >= '0' and c <= '9') return @intCast(c - '0');
    if (c >= 'a' and c <= 'f') return @intCast(c - 'a' + 10);
    if (c >= 'A' and c <= 'F') return @intCast(c - 'A' + 10);
    return null;
}

pub fn asciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

pub fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (asciiLower(ca) != asciiLower(cb)) return false;
    }
    return true;
}

pub fn asciiStartsWithIgnoreCase(haystack: []const u8, prefix: []const u8) bool {
    if (haystack.len < prefix.len) return false;
    return asciiEqlIgnoreCase(haystack[0..prefix.len], prefix);
}

pub fn asciiContainsIgnoreCase(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (asciiEqlIgnoreCase(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

pub fn trimHttpWs(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

pub fn containsCrLf(s: []const u8) bool {
    return std.mem.indexOfAny(u8, s, "\r\n") != null;
}

/// Parsed HTTP `Content-Range` header (RFC 9110 §14.4).
pub const ContentRange = struct {
    start: u64 = 0,
    end: u64 = 0,
    total: ?u64 = null,
    unsatisfied: bool = false,
};

pub fn parseContentRange(raw: []const u8) ?ContentRange {
    const val = trimHttpWs(raw);
    if (!asciiStartsWithIgnoreCase(val, "bytes ")) return null;
    const spec = trimHttpWs(val[6..]);
    const slash = std.mem.indexOfScalar(u8, spec, '/') orelse return null;
    const range_part = trimHttpWs(spec[0..slash]);
    const total_part = trimHttpWs(spec[slash + 1 ..]);

    const total: ?u64 = if (std.mem.eql(u8, total_part, "*"))
        null
    else
        std.fmt.parseInt(u64, total_part, 10) catch return null;

    if (std.mem.eql(u8, range_part, "*")) {
        return .{ .unsatisfied = true, .total = total };
    }
    const dash = std.mem.indexOfScalar(u8, range_part, '-') orelse return null;
    const start = std.fmt.parseInt(u64, trimHttpWs(range_part[0..dash]), 10) catch return null;
    const end = std.fmt.parseInt(u64, trimHttpWs(range_part[dash + 1 ..]), 10) catch return null;
    if (end < start or end == std.math.maxInt(u64)) return null;
    if (total) |tot| {
        if (end >= tot) return null;
    }
    return .{ .start = start, .end = end, .total = total, .unsatisfied = false };
}

/// Parsed HTTP/1.1 response status and selected headers.
pub const ResponseHead = struct {
    status_code: u16 = 0,
    content_length: ?u64 = null,
    content_range: ?ContentRange = null,
    chunked: bool = false,
    accept_ranges_bytes: bool = false,
    connection_close: bool = false,
    location_buf: [512]u8 = @splat(0),
    location_len: usize = 0,
    etag_buf: [128]u8 = @splat(0),
    etag_len: usize = 0,
    content_type_buf: [128]u8 = @splat(0),
    content_type_len: usize = 0,

    pub fn location(self: *const ResponseHead) ?[]const u8 {
        return if (self.location_len > 0) self.location_buf[0..self.location_len] else null;
    }

    pub fn etag(self: *const ResponseHead) ?[]const u8 {
        return if (self.etag_len > 0) self.etag_buf[0..self.etag_len] else null;
    }

    pub fn contentType(self: *const ResponseHead) ?[]const u8 {
        return if (self.content_type_len > 0) self.content_type_buf[0..self.content_type_len] else null;
    }

    pub fn isRedirect(self: *const ResponseHead) bool {
        return switch (self.status_code) {
            301, 302, 303, 307, 308 => true,
            else => false,
        };
    }
};

/// Outbound HTTP/1.1 request descriptor.
pub const RequestSpec = struct {
    method: []const u8 = "GET",
    url: ParsedUrl,
    auth: traits.AuthConfig = .none,
    extra_headers: []const traits.Header = &.{},
    content_type: ?[]const u8 = null,
    body: []const u8 = "",
    user_agent: []const u8 = "RA8-Firmware-Sync/1.0",
};

const BufWriter = struct {
    buf: []u8,
    pos: usize = 0,

    fn writeSlice(self: *BufWriter, s: []const u8) HttpError!void {
        if (self.pos + s.len > self.buf.len) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + s.len], s);
        self.pos += s.len;
    }

    fn print(self: *BufWriter, comptime fmt: []const u8, args: anytype) HttpError!void {
        const out = std.fmt.bufPrint(self.buf[self.pos..], fmt, args) catch return error.BufferTooSmall;
        self.pos += out.len;
    }

    fn written(self: *const BufWriter) []const u8 {
        return self.buf[0..self.pos];
    }
};

/// Format a complete HTTP/1.1 request into caller-provided `out`.
pub fn formatRequest(spec: RequestSpec, out: []u8) HttpError![]const u8 {
    if (containsCrLf(spec.method) or containsCrLf(spec.url.host) or
        containsCrLf(spec.url.path_and_query) or containsCrLf(spec.user_agent))
    {
        return error.HeaderInjection;
    }

    var w: BufWriter = .{ .buf = out };
    if (spec.url.path_and_query.len > 0 and spec.url.path_and_query[0] == '?') {
        try w.print("{s} /{s} HTTP/1.1\r\n", .{ spec.method, spec.url.path_and_query });
    } else {
        try w.print("{s} {s} HTTP/1.1\r\n", .{ spec.method, spec.url.path_and_query });
    }

    const is_ipv6 = std.mem.indexOfScalar(u8, spec.url.host, ':') != null;
    if (spec.url.port != spec.url.scheme.defaultPort()) {
        if (is_ipv6) {
            try w.print("Host: [{s}]:{d}\r\n", .{ spec.url.host, spec.url.port });
        } else {
            try w.print("Host: {s}:{d}\r\n", .{ spec.url.host, spec.url.port });
        }
    } else if (is_ipv6) {
        try w.print("Host: [{s}]\r\n", .{spec.url.host});
    } else {
        try w.print("Host: {s}\r\n", .{spec.url.host});
    }

    try w.print("User-Agent: {s}\r\nConnection: close\r\n", .{spec.user_agent});

    switch (spec.auth) {
        .none => {},
        .basic => |cred| {
            if (containsCrLf(cred.username) or containsCrLf(cred.password)) {
                return error.HeaderInjection;
            }
            var raw_cred: [256]u8 = undefined;
            const pair = std.fmt.bufPrint(&raw_cred, "{s}:{s}", .{ cred.username, cred.password }) catch
                return error.BufferTooSmall;
            var b64_buf: [384]u8 = undefined;
            const encoded = try base64Encode(pair, &b64_buf);
            try w.print("Authorization: Basic {s}\r\n", .{encoded});
        },
        .bearer => |tok| {
            if (containsCrLf(tok)) return error.HeaderInjection;
            try w.print("Authorization: Bearer {s}\r\n", .{tok});
        },
        .api_key_header => |kv| {
            if (containsCrLf(kv.header_name) or containsCrLf(kv.value)) return error.HeaderInjection;
            try w.print("{s}: {s}\r\n", .{ kv.header_name, kv.value });
        },
        .kosync => |ks| {
            if (containsCrLf(ks.user) or containsCrLf(ks.key)) return error.HeaderInjection;
            try w.print("x-auth-user: {s}\r\nx-auth-key: {s}\r\n", .{ ks.user, ks.key });
        },
    }

    if (spec.content_type) |ct| {
        if (containsCrLf(ct)) return error.HeaderInjection;
        try w.print("Content-Type: {s}\r\n", .{ct});
    }

    if (spec.body.len > 0 or asciiEqlIgnoreCase(spec.method, "POST") or asciiEqlIgnoreCase(spec.method, "PUT")) {
        try w.print("Content-Length: {d}\r\n", .{spec.body.len});
    }

    for (spec.extra_headers) |hdr| {
        if (containsCrLf(hdr.name) or containsCrLf(hdr.value)) return error.HeaderInjection;
        try w.print("{s}: {s}\r\n", .{ hdr.name, hdr.value });
    }

    try w.writeSlice("\r\n");
    try w.writeSlice(spec.body);
    return w.written();
}

const ChunkPhase = enum {
    size_line,
    data,
    data_cr,
    data_lf,
    trailers,
    done,
};

/// Streaming HTTP/1.1 response reader using a caller-owned I/O scratch buffer.
pub const ResponseReader = struct {
    conn: traits.Connection,
    head: ResponseHead = .{},
    buf: []u8,
    buf_start: usize = 0,
    buf_end: usize = 0,
    body_remaining: ?u64 = null,
    chunk_phase: ChunkPhase = .size_line,
    chunk_rem: u64 = 0,
    chunk_line_buf: [32]u8 = @splat(0),
    chunk_line_len: usize = 0,
    chunk_saw_ext: bool = false,
    trailer_crlf_state: u8 = 0,
    eof: bool = false,
    closed: bool = false,

    pub fn close(self: *ResponseReader) void {
        if (!self.closed) {
            self.conn.close();
            self.closed = true;
        }
    }

    /// Read and parse HTTP response status line and headers into `self.head`.
    pub fn initAndReadHead(conn: traits.Connection, io_buf: []u8) HttpError!ResponseReader {
        var r: ResponseReader = .{
            .conn = conn,
            .buf = io_buf,
        };
        errdefer r.close();

        var header_end: ?usize = null;
        while (header_end == null) {
            if (r.buf_end >= r.buf.len) return error.HeadersTooLarge;
            const n = try r.conn.read(r.buf[r.buf_end..]);
            if (n == 0) return error.UnexpectedEof;
            r.buf_end += n;
            if (std.mem.indexOf(u8, r.buf[0..r.buf_end], "\r\n\r\n")) |idx| {
                header_end = idx;
            }
        }

        const hdr_bytes = r.buf[0..header_end.?];
        try parseResponseHead(hdr_bytes, &r.head);
        r.buf_start = header_end.? + 4;

        if (r.head.status_code == 204 or r.head.status_code == 304) {
            r.eof = true;
        } else if (r.head.chunked) {
            r.chunk_phase = .size_line;
        } else if (r.head.content_length) |cl| {
            r.body_remaining = cl;
            if (cl == 0) r.eof = true;
        }
        return r;
    }

    /// Read next decoded body chunk into `out`. Returns 0 on clean end of body.
    pub fn readBody(self: *ResponseReader, out: []u8) HttpError!usize {
        if (self.eof or out.len == 0) return 0;
        if (self.head.chunked) return self.readChunkedBody(out);

        if (self.body_remaining) |rem| {
            if (rem == 0) {
                self.eof = true;
                return 0;
            }
            const want: usize = @intCast(@min(@as(u64, out.len), rem));
            const n = try self.readRaw(out[0..want]);
            if (n == 0) return error.UnexpectedEof;
            self.body_remaining = rem - n;
            if (self.body_remaining.? == 0) self.eof = true;
            return n;
        }

        const n = try self.readRaw(out);
        if (n == 0) self.eof = true;
        return n;
    }

    /// Read full body into `out`. Fails with `BufferTooSmall` if larger.
    pub fn readAllBody(self: *ResponseReader, out: []u8) HttpError![]const u8 {
        var total: usize = 0;
        while (true) {
            if (total == out.len) {
                var probe: [1]u8 = undefined;
                const extra = try self.readBody(&probe);
                if (extra == 0) return out[0..total];
                return error.BufferTooSmall;
            }
            const n = try self.readBody(out[total..]);
            if (n == 0) return out[0..total];
            total += n;
        }
    }

    fn readRaw(self: *ResponseReader, out: []u8) HttpError!usize {
        if (self.buf_start < self.buf_end) {
            const avail = self.buf_end - self.buf_start;
            const n = @min(avail, out.len);
            @memcpy(out[0..n], self.buf[self.buf_start .. self.buf_start + n]);
            self.buf_start += n;
            if (self.buf_start == self.buf_end) {
                self.buf_start = 0;
                self.buf_end = 0;
            }
            return n;
        }
        return self.conn.read(out);
    }

    fn readByte(self: *ResponseReader) HttpError!u8 {
        if (self.buf_start == self.buf_end) {
            self.buf_start = 0;
            const n = try self.conn.read(self.buf);
            if (n == 0) return error.UnexpectedEof;
            self.buf_end = n;
        }
        const b = self.buf[self.buf_start];
        self.buf_start += 1;
        return b;
    }

    fn readChunkedBody(self: *ResponseReader, out: []u8) HttpError!usize {
        while (true) {
            switch (self.chunk_phase) {
                .size_line => {
                    const b = try self.readByte();
                    if (b == '\r') continue;
                    if (b == '\n') {
                        const raw = trimHttpWs(self.chunk_line_buf[0..self.chunk_line_len]);
                        if (raw.len == 0) return error.InvalidChunkedEncoding;
                        const sz = std.fmt.parseInt(u64, raw, 16) catch return error.InvalidChunkedEncoding;
                        self.chunk_line_len = 0;
                        self.chunk_saw_ext = false;
                        if (sz == 0) {
                            self.chunk_phase = .trailers;
                            self.trailer_crlf_state = 2;
                        } else {
                            self.chunk_rem = sz;
                            self.chunk_phase = .data;
                        }
                    } else if (b == ';') {
                        self.chunk_saw_ext = true;
                    } else if (!self.chunk_saw_ext) {
                        if (self.chunk_line_len >= self.chunk_line_buf.len) {
                            return error.InvalidChunkedEncoding;
                        }
                        self.chunk_line_buf[self.chunk_line_len] = b;
                        self.chunk_line_len += 1;
                    }
                },
                .data => {
                    const want: usize = @intCast(@min(@as(u64, out.len), self.chunk_rem));
                    const n = try self.readRaw(out[0..want]);
                    if (n == 0) return error.UnexpectedEof;
                    self.chunk_rem -= n;
                    if (self.chunk_rem == 0) self.chunk_phase = .data_cr;
                    return n;
                },
                .data_cr => {
                    const b = try self.readByte();
                    if (b == '\r') {
                        self.chunk_phase = .data_lf;
                    } else if (b == '\n') {
                        self.chunk_phase = .size_line;
                    } else {
                        return error.InvalidChunkedEncoding;
                    }
                },
                .data_lf => {
                    const b = try self.readByte();
                    if (b != '\n') return error.InvalidChunkedEncoding;
                    self.chunk_phase = .size_line;
                },
                .trailers => {
                    const b = try self.readByte();
                    if (b == '\r') {
                        self.trailer_crlf_state = if (self.trailer_crlf_state == 2) 3 else 1;
                    } else if (b == '\n') {
                        if (self.trailer_crlf_state >= 2) {
                            self.chunk_phase = .done;
                            self.eof = true;
                            return 0;
                        }
                        self.trailer_crlf_state = 2;
                    } else {
                        self.trailer_crlf_state = 0;
                    }
                },
                .done => {
                    self.eof = true;
                    return 0;
                },
            }
        }
    }
};

fn parseResponseHead(raw: []const u8, head: *ResponseHead) HttpError!void {
    var lines = std.mem.splitSequence(u8, raw, "\r\n");
    const status_line = lines.next() orelse return error.MalformedStatusLine;
    if (!asciiStartsWithIgnoreCase(status_line, "HTTP/1.")) return error.MalformedStatusLine;
    const sp1 = std.mem.indexOfScalar(u8, status_line, ' ') orelse return error.MalformedStatusLine;
    const after_sp1 = std.mem.trimStart(u8, status_line[sp1 + 1 ..], " ");
    if (after_sp1.len < 3 or (after_sp1.len > 3 and after_sp1[3] != ' ')) return error.MalformedStatusLine;
    head.status_code = std.fmt.parseInt(u16, after_sp1[0..3], 10) catch return error.MalformedStatusLine;

    while (lines.next()) |line| {
        if (line.len == 0) continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.MalformedHeader;
        const name = trimHttpWs(line[0..colon]);
        const value = trimHttpWs(line[colon + 1 ..]);

        if (asciiEqlIgnoreCase(name, "Content-Length")) {
            const parsed_cl = std.fmt.parseInt(u64, value, 10) catch return error.MalformedHeader;
            if (head.content_length) |prev_cl| {
                if (prev_cl != parsed_cl) return error.MalformedHeader;
            }
            head.content_length = parsed_cl;
        } else if (asciiEqlIgnoreCase(name, "Transfer-Encoding")) {
            if (asciiContainsIgnoreCase(value, "chunked")) {
                head.chunked = true;
            } else {
                return error.UnsupportedTransferEncoding;
            }
        } else if (asciiEqlIgnoreCase(name, "Content-Range")) {
            head.content_range = parseContentRange(value);
        } else if (asciiEqlIgnoreCase(name, "Accept-Ranges")) {
            if (asciiContainsIgnoreCase(value, "bytes")) head.accept_ranges_bytes = true;
        } else if (asciiEqlIgnoreCase(name, "Location")) {
            head.location_len = traits.copyBounded(&head.location_buf, value);
        } else if (asciiEqlIgnoreCase(name, "ETag")) {
            head.etag_len = traits.copyBounded(&head.etag_buf, value);
        } else if (asciiEqlIgnoreCase(name, "Content-Type")) {
            head.content_type_len = traits.copyBounded(&head.content_type_buf, value);
        } else if (asciiEqlIgnoreCase(name, "Connection")) {
            if (asciiContainsIgnoreCase(value, "close")) head.connection_close = true;
        }
    }
}

/// Open a transport connection, send an HTTP/1.1 request, and return a streaming
/// `ResponseReader` over `io_buf` (caller must `defer reader.close()`).
pub fn sendRequest(
    transport: traits.Transport,
    spec: RequestSpec,
    io_buf: []u8,
) HttpError!ResponseReader {
    const req_bytes = try formatRequest(spec, io_buf);
    const conn = try transport.open(spec.url.endpoint());
    errdefer conn.close();
    try conn.writeAll(req_bytes);
    return ResponseReader.initAndReadHead(conn, io_buf);
}

test "parseUrl handles schemes, ports, IPv6, credentials, and fragments" {
    const url1 = try parseUrl("https://calibre.local:8080/opds/new?page=2#top");
    try std.testing.expectEqual(traits.Scheme.https, url1.scheme);
    try std.testing.expectEqualStrings("calibre.local", url1.host);
    try std.testing.expectEqual(@as(u16, 8080), url1.port);
    try std.testing.expectEqualStrings("/opds/new?page=2", url1.path_and_query);
    try std.testing.expectEqualStrings("/opds/new", url1.pathOnly());

    const url2 = try parseUrl("http://alice:secret@[::1]:9000/api");
    try std.testing.expectEqual(traits.Scheme.http, url2.scheme);
    try std.testing.expectEqualStrings("::1", url2.host);
    try std.testing.expectEqual(@as(u16, 9000), url2.port);
    try std.testing.expectEqualStrings("alice", url2.user.?);
    try std.testing.expectEqualStrings("secret", url2.pass.?);
    try std.testing.expectEqualStrings("/api", url2.path_and_query);

    try std.testing.expectError(error.InvalidUrl, parseUrl("ftp://example.com/a"));
}

test "resolveUrl resolves absolute, root-relative, query, and dot-segment hrefs" {
    const base = try parseUrl("https://books.example.org:8443/opds/v1/catalog.xml?lang=en");
    var buf: [256]u8 = undefined;

    try std.testing.expectEqualStrings(
        "https://books.example.org:8443/opds/v1/next.xml",
        try resolveUrl(base, "next.xml", &buf),
    );
    try std.testing.expectEqualStrings(
        "https://books.example.org:8443/opds/other.xml?p=2",
        try resolveUrl(base, "../other.xml?p=2", &buf),
    );
    try std.testing.expectEqualStrings(
        "https://books.example.org:8443/get/epub/42",
        try resolveUrl(base, "/get/epub/42", &buf),
    );
    try std.testing.expectEqualStrings(
        "https://books.example.org:8443/opds/v1/catalog.xml?page=3",
        try resolveUrl(base, "?page=3", &buf),
    );
    try std.testing.expectEqualStrings(
        "https://cdn.example.org/cover.jpg",
        try resolveUrl(base, "//cdn.example.org/cover.jpg", &buf),
    );
}

test "base64Encode and urlEncode/urlDecode roundtrip" {
    var b64: [64]u8 = undefined;
    try std.testing.expectEqualStrings("dXNlcjpwYXNz", try base64Encode("user:pass", &b64));
    try std.testing.expectEqualStrings("Zm9v", try base64Encode("foo", &b64));
    try std.testing.expectEqualStrings("Zg==", try base64Encode("f", &b64));

    var enc: [64]u8 = undefined;
    const encoded = try urlEncode("dune & sons/1", &enc);
    try std.testing.expectEqualStrings("dune%20%26%20sons%2F1", encoded);
    var dec: [64]u8 = undefined;
    try std.testing.expectEqualStrings("dune & sons/1", try urlDecode(encoded, false, &dec));
}

test "parseContentRange handles normal, unknown total, and unsatisfied" {
    const r1 = parseContentRange("bytes 100-199/500").?;
    try std.testing.expectEqual(@as(u64, 100), r1.start);
    try std.testing.expectEqual(@as(u64, 199), r1.end);
    try std.testing.expectEqual(@as(?u64, 500), r1.total);
    try std.testing.expect(!r1.unsatisfied);

    const r2 = parseContentRange("bytes */500").?;
    try std.testing.expect(r2.unsatisfied);
    try std.testing.expectEqual(@as(?u64, 500), r2.total);

    // Reject out-of-bounds end >= total and maxInt(u64) overflow edge case.
    try std.testing.expectEqual(@as(?ContentRange, null), parseContentRange("bytes 0-500/500"));
    try std.testing.expectEqual(@as(?ContentRange, null), parseContentRange("bytes 0-18446744073709551615/*"));
}

test "formatRequest rejects CRLF injection and formats auth headers" {
    const url = try parseUrl("https://kosync.example.com/syncs/progress");
    var buf: [512]u8 = undefined;
    const req = try formatRequest(.{
        .method = "PUT",
        .url = url,
        .auth = .{ .kosync = .{ .user = "alice", .key = "0123456789abcdef0123456789abcdef" } },
        .content_type = "application/json",
        .body = "{\"progress\":\"10\"}",
    }, &buf);
    try std.testing.expect(std.mem.indexOf(u8, req, "PUT /syncs/progress HTTP/1.1\r\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, req, "x-auth-user: alice\r\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, req, "Content-Length: 17\r\n") != null);

    try std.testing.expectError(error.HeaderInjection, formatRequest(.{
        .method = "GET",
        .url = url,
        .extra_headers = &.{.{ .name = "X-Test", .value = "bad\r\nEvil: yes" }},
    }, &buf));
}

test "ResponseReader decodes chunked encoding under 1-byte fragmented reads" {
    const SliceConn = struct {
        data: []const u8,
        pos: usize = 0,

        fn writeFn(_: *anyopaque, _: []const u8) traits.TransportError!usize {
            return 0;
        }
        fn readFn(ctx: *anyopaque, out: []u8) traits.TransportError!usize {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (self.pos >= self.data.len) return 0;
            out[0] = self.data[self.pos];
            self.pos += 1;
            return 1;
        }
        fn closeFn(_: *anyopaque) void {}
        const vt: traits.Connection.VTable = .{ .write = writeFn, .read = readFn, .close = closeFn };
    };

    var sc: SliceConn = .{
        .data = "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nContent-Type: application/atom+xml\r\n\r\n" ++
            "5;ext=1\r\nHello\r\n7\r\n, OPDS!\r\n0\r\nX-Trailer: ok\r\n\r\n",
    };
    var io_buf: [256]u8 = undefined;
    var reader = try ResponseReader.initAndReadHead(.{ .ctx = &sc, .vtable = &SliceConn.vt }, &io_buf);
    defer reader.close();
    try std.testing.expectEqual(@as(u16, 200), reader.head.status_code);
    try std.testing.expect(reader.head.chunked);

    var body_buf: [64]u8 = undefined;
    const body = try reader.readAllBody(&body_buf);
    try std.testing.expectEqualStrings("Hello, OPDS!", body);
}
