//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding RFC 9110 / RFC 9112 HTTP/1.1 server with bounded
//! buffers, zero heap allocation, keep-alive connection handling, chunked
//! request body decoding, request-smuggling guards, and RFC 6455 WebSocket
//! upgrade support over `StreamTransport`.

const std = @import("std");
const types = @import("types.zig");
const transport_mod = @import("transport.zig");
const http1 = @import("http1.zig");
const websocket = @import("websocket.zig");

pub const max_headers: usize = 24;
pub const max_header_bytes: usize = 4096;

pub const Method = enum {
    GET,
    HEAD,
    POST,
    PUT,
    DELETE,
    PATCH,
    OPTIONS,

    pub fn parse(token: []const u8) ?Method {
        if (std.mem.eql(u8, token, "GET")) return .GET;
        if (std.mem.eql(u8, token, "HEAD")) return .HEAD;
        if (std.mem.eql(u8, token, "POST")) return .POST;
        if (std.mem.eql(u8, token, "PUT")) return .PUT;
        if (std.mem.eql(u8, token, "DELETE")) return .DELETE;
        if (std.mem.eql(u8, token, "PATCH")) return .PATCH;
        if (std.mem.eql(u8, token, "OPTIONS")) return .OPTIONS;
        return null;
    }

    pub fn asBytes(self: Method) []const u8 {
        return switch (self) {
            .GET => "GET",
            .HEAD => "HEAD",
            .POST => "POST",
            .PUT => "PUT",
            .DELETE => "DELETE",
            .PATCH => "PATCH",
            .OPTIONS => "OPTIONS",
        };
    }
};

pub const StatusCode = enum(u16) {
    switching_protocols = 101,
    ok = 200,
    created = 201,
    accepted = 202,
    no_content = 204,
    bad_request = 400,
    unauthorized = 401,
    forbidden = 403,
    not_found = 404,
    method_not_allowed = 405,
    conflict = 409,
    content_too_large = 413,
    unsupported_media_type = 415,
    unprocessable_content = 422,
    internal_server_error = 500,
    service_unavailable = 503,

    pub fn code(self: StatusCode) u16 {
        return @backingInt(self);
    }

    pub fn reasonPhrase(self: StatusCode) []const u8 {
        return switch (self) {
            .switching_protocols => "Switching Protocols",
            .ok => "OK",
            .created => "Created",
            .accepted => "Accepted",
            .no_content => "No Content",
            .bad_request => "Bad Request",
            .unauthorized => "Unauthorized",
            .forbidden => "Forbidden",
            .not_found => "Not Found",
            .method_not_allowed => "Method Not Allowed",
            .conflict => "Conflict",
            .content_too_large => "Content Too Large",
            .unsupported_media_type => "Unsupported Media Type",
            .unprocessable_content => "Unprocessable Content",
            .internal_server_error => "Internal Server Error",
            .service_unavailable => "Service Unavailable",
        };
    }
};

pub const RequestHead = struct {
    method: Method,
    raw_target: []const u8,
    path: []const u8,
    query: []const u8,
    version_minor: u8,
    headers: [max_headers]http1.Header = undefined,
    header_count: usize = 0,
    header_bytes: usize = 0,
    host: ?[]const u8 = null,
    content_length: ?usize = null,
    chunked: bool = false,
    keep_alive: bool = true,
    upgrade_websocket: bool = false,
    ws_key: ?[]const u8 = null,

    pub fn headerSlice(self: *const RequestHead) []const http1.Header {
        return self.headers[0..self.header_count];
    }

    pub fn getHeader(self: *const RequestHead, name: []const u8) ?[]const u8 {
        for (self.headers[0..self.header_count]) |hdr| {
            if (eqlIgnoreCase(hdr.name, name)) return hdr.value;
        }
        return null;
    }

    /// Look up a `key=value` parameter inside `query` without allocation.
    pub fn queryParam(self: *const RequestHead, key: []const u8) ?[]const u8 {
        if (self.query.len == 0 or key.len == 0) return null;
        var rest = self.query;
        while (rest.len > 0) {
            const amp = std.mem.indexOfScalar(u8, rest, '&') orelse rest.len;
            const part = rest[0..amp];
            if (std.mem.indexOfScalar(u8, part, '=')) |eq| {
                if (std.mem.eql(u8, part[0..eq], key)) return part[eq + 1 ..];
            } else if (std.mem.eql(u8, part, key)) {
                return "";
            }
            rest = if (amp < rest.len) rest[amp + 1 ..] else "";
        }
        return null;
    }
};

/// Parse an HTTP/1.x request head from `buf`.
/// Returns `null` when the header terminator (`\r\n\r\n`) has not arrived yet.
/// Rejects malformed lines, control bytes, conflicting Content-Length headers,
/// simultaneous Transfer-Encoding + Content-Length (smuggling guard), and
/// HTTP/1.1 requests missing a Host header.
pub fn parseRequestHead(buf: []const u8) types.Error!?RequestHead {
    const end_idx = std.mem.indexOf(u8, buf, "\r\n\r\n") orelse {
        if (buf.len >= max_header_bytes) return error.MessageTooLarge;
        return null;
    };
    const header_bytes = end_idx + 4;
    if (header_bytes > max_header_bytes) return error.MessageTooLarge;

    const head_bytes = buf[0..end_idx];
    const first_crlf = std.mem.indexOf(u8, head_bytes, "\r\n") orelse head_bytes.len;
    const req_line = head_bytes[0..first_crlf];
    if (hasBareCrOrLf(req_line)) return error.MalformedPacket;

    const sp1 = std.mem.indexOfScalar(u8, req_line, ' ') orelse return error.MalformedPacket;
    const method = Method.parse(req_line[0..sp1]) orelse return error.UnsupportedProtocol;

    const after_method = req_line[sp1 + 1 ..];
    const sp2 = std.mem.indexOfScalar(u8, after_method, ' ') orelse return error.MalformedPacket;
    const raw_target = after_method[0..sp2];
    const version = after_method[sp2 + 1 ..];

    if (raw_target.len == 0) return error.MalformedPacket;
    if (raw_target[0] != '/' and !(method == .OPTIONS and std.mem.eql(u8, raw_target, "*"))) {
        return error.MalformedPacket;
    }
    for (raw_target) |ch| {
        if (ch <= 0x20 or ch >= 0x7f) return error.MalformedPacket;
    }

    const version_minor: u8 = if (std.mem.eql(u8, version, "HTTP/1.1"))
        1
    else if (std.mem.eql(u8, version, "HTTP/1.0"))
        0
    else
        return error.UnsupportedProtocol;

    const q_idx = std.mem.indexOfScalar(u8, raw_target, '?');
    const path = if (q_idx) |idx| raw_target[0..idx] else raw_target;
    const query = if (q_idx) |idx| raw_target[idx + 1 ..] else "";

    var out: RequestHead = .{
        .method = method,
        .raw_target = raw_target,
        .path = path,
        .query = query,
        .version_minor = version_minor,
        .header_bytes = header_bytes,
        .keep_alive = version_minor == 1,
    };

    var saw_upgrade_hdr = false;
    var saw_conn_upgrade = false;
    var saw_ws_version_13 = false;
    var saw_transfer_encoding = false;

    var pos: usize = if (first_crlf < head_bytes.len) first_crlf + 2 else head_bytes.len;
    while (pos < head_bytes.len) {
        const next_rel = std.mem.indexOf(u8, head_bytes[pos..], "\r\n") orelse (head_bytes.len - pos);
        const line = head_bytes[pos .. pos + next_rel];
        pos += next_rel;
        if (pos < head_bytes.len) pos += 2;
        if (line.len == 0) continue;
        if (hasBareCrOrLf(line)) return error.MalformedPacket;

        const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.MalformedPacket;
        const name = line[0..colon];
        if (name.len == 0 or !isValidHeaderName(name)) return error.MalformedPacket;
        const value = trimOws(line[colon + 1 ..]);
        if (!isValidHeaderValue(value)) return error.MalformedPacket;

        if (out.header_count >= max_headers) return error.MessageTooLarge;
        out.headers[out.header_count] = .{ .name = name, .value = value };
        out.header_count += 1;

        if (eqlIgnoreCase(name, "Host")) {
            if (out.host != null or value.len == 0) return error.MalformedPacket;
            out.host = value;
        } else if (eqlIgnoreCase(name, "Content-Length")) {
            const cl = parseContentLength(value) orelse return error.MalformedPacket;
            if (out.content_length) |prev| {
                if (prev != cl) return error.MalformedPacket;
            } else {
                out.content_length = cl;
            }
        } else if (eqlIgnoreCase(name, "Transfer-Encoding")) {
            saw_transfer_encoding = true;
            if (containsTokenIgnoreCase(value, "chunked")) {
                out.chunked = true;
            } else {
                return error.UnsupportedProtocol;
            }
        } else if (eqlIgnoreCase(name, "Connection")) {
            if (containsTokenIgnoreCase(value, "close")) out.keep_alive = false;
            if (containsTokenIgnoreCase(value, "keep-alive")) out.keep_alive = true;
            if (containsTokenIgnoreCase(value, "upgrade")) saw_conn_upgrade = true;
        } else if (eqlIgnoreCase(name, "Upgrade")) {
            if (containsTokenIgnoreCase(value, "websocket")) saw_upgrade_hdr = true;
        } else if (eqlIgnoreCase(name, "Sec-WebSocket-Key")) {
            if (value.len == 0) return error.MalformedPacket;
            out.ws_key = value;
        } else if (eqlIgnoreCase(name, "Sec-WebSocket-Version")) {
            if (std.mem.eql(u8, value, "13")) saw_ws_version_13 = true;
        }
    }

    if (version_minor == 1 and out.host == null) return error.MalformedPacket;
    if (saw_transfer_encoding and out.content_length != null) return error.MalformedPacket;

    if (saw_upgrade_hdr and saw_conn_upgrade and out.ws_key != null and saw_ws_version_13 and method == .GET) {
        out.upgrade_websocket = true;
    }

    return out;
}

/// Format an HTTP/1.1 response header block into `out`.
/// When `content_length` is `null`, emits `Transfer-Encoding: chunked`.
pub fn formatResponseHead(
    out: []u8,
    status: StatusCode,
    content_type: ?[]const u8,
    content_length: ?usize,
    keep_alive: bool,
    extra_headers: []const http1.Header,
) types.Error!usize {
    var pos: usize = 0;
    try append(out, &pos, "HTTP/1.1 ");
    try appendDecimal(out, &pos, status.code());
    try append(out, &pos, " ");
    try append(out, &pos, status.reasonPhrase());
    try append(out, &pos, "\r\n");

    if (content_type) |ct| {
        if (hasCrLf(ct)) return error.MalformedPacket;
        try append(out, &pos, "Content-Type: ");
        try append(out, &pos, ct);
        try append(out, &pos, "\r\n");
    }

    if (content_length) |cl| {
        try append(out, &pos, "Content-Length: ");
        try appendDecimal(out, &pos, cl);
        try append(out, &pos, "\r\n");
    } else {
        try append(out, &pos, "Transfer-Encoding: chunked\r\n");
    }

    try append(out, &pos, if (keep_alive) "Connection: keep-alive\r\n" else "Connection: close\r\n");

    for (extra_headers) |hdr| {
        if (!isValidHeaderName(hdr.name) or !isValidHeaderValue(hdr.value)) {
            return error.MalformedPacket;
        }
        try append(out, &pos, hdr.name);
        try append(out, &pos, ": ");
        try append(out, &pos, hdr.value);
        try append(out, &pos, "\r\n");
    }

    try append(out, &pos, "\r\n");
    return pos;
}

/// Zero-heap response writer bound to a single `StreamTransport` and caller
/// scratch buffer.
pub const ResponseWriter = struct {
    stream: transport_mod.StreamTransport,
    tx_buf: []u8,
    responded: bool = false,
    keep_alive: bool = false,
    upgraded_websocket: bool = false,

    pub fn sendBytes(
        self: *ResponseWriter,
        status: StatusCode,
        content_type: ?[]const u8,
        body: []const u8,
        keep_alive: bool,
        extra_headers: []const http1.Header,
    ) types.Error!void {
        if (self.responded) return error.InvalidState;
        const head_len = try formatResponseHead(
            self.tx_buf,
            status,
            content_type,
            body.len,
            keep_alive,
            extra_headers,
        );
        try self.stream.writeAll(self.tx_buf[0..head_len]);
        if (body.len > 0) try self.stream.writeAll(body);
        self.responded = true;
        self.keep_alive = keep_alive;
    }

    pub fn sendHeadOnly(
        self: *ResponseWriter,
        status: StatusCode,
        content_type: ?[]const u8,
        declared_body_len: usize,
        keep_alive: bool,
        extra_headers: []const http1.Header,
    ) types.Error!void {
        if (self.responded) return error.InvalidState;
        const head_len = try formatResponseHead(
            self.tx_buf,
            status,
            content_type,
            declared_body_len,
            keep_alive,
            extra_headers,
        );
        try self.stream.writeAll(self.tx_buf[0..head_len]);
        self.responded = true;
        self.keep_alive = keep_alive;
    }

    pub fn sendJson(
        self: *ResponseWriter,
        status: StatusCode,
        json_body: []const u8,
        keep_alive: bool,
    ) types.Error!void {
        const extra = [_]http1.Header{
            .{ .name = "Cache-Control", .value = "no-store" },
        };
        try self.sendBytes(status, "application/json", json_body, keep_alive, &extra);
    }

    pub fn sendHtml(
        self: *ResponseWriter,
        status: StatusCode,
        html_body: []const u8,
        keep_alive: bool,
    ) types.Error!void {
        const extra = [_]http1.Header{
            .{ .name = "Cache-Control", .value = "no-cache" },
        };
        try self.sendBytes(status, "text/html; charset=utf-8", html_body, keep_alive, &extra);
    }

    pub fn sendText(
        self: *ResponseWriter,
        status: StatusCode,
        text_body: []const u8,
        keep_alive: bool,
    ) types.Error!void {
        try self.sendBytes(status, "text/plain; charset=utf-8", text_body, keep_alive, &.{});
    }

    pub fn upgradeWebSocket(
        self: *ResponseWriter,
        ws_key: []const u8,
        subprotocol: ?[]const u8,
    ) types.Error!void {
        if (self.responded) return error.InvalidState;
        const n = try websocket.buildServerHandshake(self.tx_buf, ws_key, subprotocol);
        try self.stream.writeAll(self.tx_buf[0..n]);
        self.responded = true;
        self.keep_alive = false;
        self.upgraded_websocket = true;
    }
};

pub const ServeOutcome = enum {
    keep_alive,
    close,
    upgraded_websocket,
    eof,
};

/// Bounded-buffer, zero-heap HTTP/1.1 connection server.
pub fn ServerSession(comptime rx_cap: usize, comptime body_cap: usize, comptime tx_cap: usize) type {
    comptime {
        std.debug.assert(rx_cap >= 256);
        std.debug.assert(tx_cap >= 256);
    }

    return struct {
        const Self = @This();

        rx_buf: [rx_cap]u8 = @splat(0),
        rx_len: usize = 0,
        body_buf: [body_cap]u8 = @splat(0),
        tx_buf: [tx_cap]u8 = @splat(0),

        pub fn reset(self: *Self) void {
            self.rx_len = 0;
        }

        pub fn bufferedBytes(self: *const Self) []const u8 {
            return self.rx_buf[0..self.rx_len];
        }

        /// Parse and dispatch one HTTP/1.1 request from `stream`.
        pub fn serveOne(
            self: *Self,
            stream: transport_mod.StreamTransport,
            handler_ctx: anytype,
            comptime handler_fn: fn (@TypeOf(handler_ctx), *const RequestHead, []const u8, *ResponseWriter) types.Error!void,
        ) types.Error!ServeOutcome {
            var writer: ResponseWriter = .{
                .stream = stream,
                .tx_buf = &self.tx_buf,
            };

            const head = while (true) {
                if (self.rx_len > 0) {
                    const parsed = parseRequestHead(self.rx_buf[0..self.rx_len]) catch |err| {
                        const st: StatusCode = if (err == error.MessageTooLarge)
                            .content_too_large
                        else
                            .bad_request;
                        writer.sendText(st, st.reasonPhrase(), false) catch {};
                        self.rx_len = 0;
                        return .close;
                    };
                    if (parsed) |h| break h;
                }
                if (self.rx_len == rx_cap) {
                    writer.sendText(.content_too_large, "Header Too Large", false) catch {};
                    self.rx_len = 0;
                    return .close;
                }
                const n = stream.read(self.rx_buf[self.rx_len..]) catch |err| switch (err) {
                    error.WouldBlock => {
                        if (self.rx_len == 0) return .eof;
                        return error.WouldBlock;
                    },
                    else => return err,
                };
                if (n == 0) {
                    if (self.rx_len == 0) return .eof;
                    writer.sendText(.bad_request, "Truncated Request", false) catch {};
                    self.rx_len = 0;
                    return .close;
                }
                self.rx_len += n;
            };

            var body_len: usize = 0;
            var consumed: usize = head.header_bytes;
            // Preserve `self.rx_buf[0..head.header_bytes]` immutable until `handler_fn`
            // returns so `RequestHead` slices (`path`, `host`, `headers`) are never
            // overwritten by subsequent wire reads for multi-read chunked bodies.
            var chunk_rx: [@min(rx_cap, 512)]u8 = undefined;
            var chunk_pos: usize = 0;
            var chunk_len: usize = 0;
            var used_chunk_rx = false;

            if (head.chunked) {
                var dec: http1.ChunkedDecoder = .{};
                var chunk_done = false;
                while (consumed < self.rx_len) {
                    const step = dec.decode(
                        self.rx_buf[consumed..self.rx_len],
                        self.body_buf[body_len..],
                    ) catch |err| {
                        const st: StatusCode = if (err == error.MessageTooLarge) .content_too_large else .bad_request;
                        writer.sendText(st, "Malformed Chunked Body", false) catch {};
                        self.rx_len = 0;
                        return .close;
                    };
                    consumed += step.consumed;
                    body_len += step.written;
                    if (step.done) {
                        chunk_done = true;
                        break;
                    }
                    if ((body_len == body_cap or (step.consumed == 0 and step.written == 0)) and !step.done) {
                        writer.sendText(.content_too_large, "Body Too Large", false) catch {};
                        self.rx_len = 0;
                        return .close;
                    }
                }
                if (!chunk_done) {
                    used_chunk_rx = true;
                    while (true) {
                        if (chunk_pos < chunk_len) {
                            const step = dec.decode(
                                chunk_rx[chunk_pos..chunk_len],
                                self.body_buf[body_len..],
                            ) catch |err| {
                                const st: StatusCode = if (err == error.MessageTooLarge) .content_too_large else .bad_request;
                                writer.sendText(st, "Malformed Chunked Body", false) catch {};
                                self.rx_len = 0;
                                return .close;
                            };
                            chunk_pos += step.consumed;
                            body_len += step.written;
                            if (step.done) break;
                            if ((body_len == body_cap or (step.consumed == 0 and step.written == 0)) and !step.done) {
                                writer.sendText(.content_too_large, "Body Too Large", false) catch {};
                                self.rx_len = 0;
                                return .close;
                            }
                        }
                        if (chunk_pos == chunk_len) {
                            chunk_pos = 0;
                            chunk_len = 0;
                        } else if (chunk_len == chunk_rx.len and chunk_pos > 0) {
                            const rem = chunk_len - chunk_pos;
                            std.mem.copyForwards(u8, chunk_rx[0..rem], chunk_rx[chunk_pos..chunk_len]);
                            chunk_len = rem;
                            chunk_pos = 0;
                        }
                        const n = try stream.read(chunk_rx[chunk_len..]);
                        if (n == 0) {
                            writer.sendText(.bad_request, "Truncated Chunked Body", false) catch {};
                            self.rx_len = 0;
                            return .close;
                        }
                        chunk_len += n;
                    }
                }
            } else if (head.content_length) |cl| {
                if (cl > body_cap) {
                    writer.sendText(.content_too_large, "Body Too Large", false) catch {};
                    self.rx_len = 0;
                    return .close;
                }
                const avail = self.rx_len - consumed;
                const copy_now = @min(avail, cl);
                if (copy_now > 0) {
                    @memcpy(self.body_buf[0..copy_now], self.rx_buf[consumed .. consumed + copy_now]);
                    consumed += copy_now;
                    body_len = copy_now;
                }
                while (body_len < cl) {
                    const n = try stream.read(self.body_buf[body_len..cl]);
                    if (n == 0) {
                        writer.sendText(.bad_request, "Truncated Body", false) catch {};
                        self.rx_len = 0;
                        return .close;
                    }
                    body_len += n;
                }
            }

            try handler_fn(handler_ctx, &head, self.body_buf[0..body_len], &writer);
            if (!writer.responded) {
                try writer.sendText(.internal_server_error, "No Response", false);
            }

            if (used_chunk_rx) {
                if (chunk_pos < chunk_len) {
                    const rem = chunk_len - chunk_pos;
                    @memcpy(self.rx_buf[0..rem], chunk_rx[chunk_pos..chunk_len]);
                    self.rx_len = rem;
                } else {
                    self.rx_len = 0;
                }
            } else if (consumed < self.rx_len) {
                const rem = self.rx_len - consumed;
                std.mem.copyForwards(u8, self.rx_buf[0..rem], self.rx_buf[consumed..self.rx_len]);
                self.rx_len = rem;
            } else {
                self.rx_len = 0;
            }

            if (writer.upgraded_websocket) return .upgraded_websocket;
            if (head.keep_alive and writer.keep_alive) return .keep_alive;
            return .close;
        }
    };
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (std.ascii.toLower(ca) != std.ascii.toLower(cb)) return false;
    }
    return true;
}

fn containsTokenIgnoreCase(haystack: []const u8, token: []const u8) bool {
    var rest = haystack;
    while (rest.len > 0) {
        const comma = std.mem.indexOfScalar(u8, rest, ',') orelse rest.len;
        const part = trimOws(rest[0..comma]);
        if (eqlIgnoreCase(part, token)) return true;
        rest = if (comma < rest.len) rest[comma + 1 ..] else "";
    }
    return false;
}

fn trimOws(s: []const u8) []const u8 {
    var start: usize = 0;
    var end: usize = s.len;
    while (start < end and (s[start] == ' ' or s[start] == '\t')) start += 1;
    while (end > start and (s[end - 1] == ' ' or s[end - 1] == '\t')) end -= 1;
    return s[start..end];
}

fn hasCrLf(s: []const u8) bool {
    return std.mem.indexOfAny(u8, s, "\r\n") != null;
}

fn hasBareCrOrLf(line: []const u8) bool {
    return hasCrLf(line);
}

fn isValidHeaderName(name: []const u8) bool {
    if (name.len == 0) return false;
    for (name) |c| {
        const ok = (c >= 'a' and c <= 'z') or
            (c >= 'A' and c <= 'Z') or
            (c >= '0' and c <= '9') or
            c == '-' or c == '_' or c == '.' or c == '!' or c == '#' or
            c == '$' or c == '%' or c == '&' or c == '\'' or c == '*' or
            c == '+' or c == '^' or c == '`' or c == '|' or c == '~';
        if (!ok) return false;
    }
    return true;
}

fn isValidHeaderValue(val: []const u8) bool {
    for (val) |c| {
        if (c == '\r' or c == '\n' or c == 0) return false;
        if (c < 0x20 and c != '\t') return false;
        if (c >= 0x7f) return false;
    }
    return true;
}

fn parseContentLength(s: []const u8) ?usize {
    if (s.len == 0) return null;
    var acc: usize = 0;
    for (s) |c| {
        if (c < '0' or c > '9') return null;
        acc = std.math.mul(usize, acc, 10) catch return null;
        acc = std.math.add(usize, acc, c - '0') catch return null;
    }
    return acc;
}

fn append(out: []u8, pos: *usize, s: []const u8) types.Error!void {
    if (pos.* + s.len > out.len) return error.BufferTooSmall;
    @memcpy(out[pos.* .. pos.* + s.len], s);
    pos.* += s.len;
}

fn appendDecimal(out: []u8, pos: *usize, value: usize) types.Error!void {
    var tmp: [24]u8 = undefined;
    var v = value;
    var idx: usize = tmp.len;
    if (v == 0) {
        idx -= 1;
        tmp[idx] = '0';
    } else {
        while (v > 0) {
            idx -= 1;
            tmp[idx] = @intCast('0' + (v % 10));
            v /= 10;
        }
    }
    try append(out, pos, tmp[idx..]);
}

// ============================================================================
// Unit & adversarial tests
// ============================================================================

test "parseRequestHead parses GET with query parameters and headers" {
    const raw =
        "GET /api/profiles?id=2&format=json HTTP/1.1\r\n" ++
        "Host: espresso.local\r\n" ++
        "Accept: application/json\r\n" ++
        "Connection: keep-alive\r\n" ++
        "\r\n";
    const head = (try parseRequestHead(raw)).?;
    try std.testing.expectEqual(Method.GET, head.method);
    try std.testing.expectEqualStrings("/api/profiles", head.path);
    try std.testing.expectEqualStrings("id=2&format=json", head.query);
    try std.testing.expectEqualStrings("2", head.queryParam("id").?);
    try std.testing.expectEqualStrings("json", head.queryParam("format").?);
    try std.testing.expect(head.queryParam("missing") == null);
    try std.testing.expectEqualStrings("espresso.local", head.host.?);
    try std.testing.expectEqualStrings("application/json", head.getHeader("accept").?);
    try std.testing.expect(head.keep_alive);
    try std.testing.expect(!head.upgrade_websocket);
}

test "parseRequestHead rejects request smuggling and malformed inputs" {
    try std.testing.expectError(
        error.MalformedPacket,
        parseRequestHead("GET / HTTP/1.1\r\n\r\n"),
    );
    try std.testing.expectError(
        error.MalformedPacket,
        parseRequestHead(
            "POST /api/ota HTTP/1.1\r\n" ++
                "Host: espresso.local\r\n" ++
                "Content-Length: 4\r\n" ++
                "Transfer-Encoding: chunked\r\n\r\n",
        ),
    );
    try std.testing.expectError(
        error.MalformedPacket,
        parseRequestHead(
            "POST /api/ota HTTP/1.1\r\n" ++
                "Host: espresso.local\r\n" ++
                "Content-Length: 4\r\n" ++
                "Content-Length: 8\r\n\r\n",
        ),
    );
    try std.testing.expectError(
        error.UnsupportedProtocol,
        parseRequestHead("GET / HTTP/2.0\r\nHost: espresso.local\r\n\r\n"),
    );
    try std.testing.expect((try parseRequestHead("GET / HTTP/1.1\r\nHost: a\r\n")) == null);
}

test "ServerSession handles keep-alive GET, POST Content-Length, and chunked POST" {
    const Pipe = transport_mod.MemoryPipe(2048);
    var pipe = Pipe.init(false);
    var cli = pipe.endA();
    var srv = pipe.endB();

    const reqs =
        "GET /ping HTTP/1.1\r\nHost: espresso.local\r\n\r\n" ++
        "POST /echo HTTP/1.1\r\nHost: espresso.local\r\nContent-Length: 5\r\n\r\nhello" ++
        "POST /echo HTTP/1.1\r\nHost: espresso.local\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n\r\n" ++
        "3\r\nfoo\r\n3\r\nbar\r\n0\r\n\r\n";
    _ = try cli.transport().write(reqs);

    const Handler = struct {
        calls: usize = 0,
        fn handle(
            self: *@This(),
            req: *const RequestHead,
            body: []const u8,
            w: *ResponseWriter,
        ) types.Error!void {
            self.calls += 1;
            if (std.mem.eql(u8, req.path, "/ping")) {
                try w.sendJson(.ok, "{\"ok\":true}", req.keep_alive);
            } else if (std.mem.eql(u8, req.path, "/echo")) {
                try w.sendText(.ok, body, req.keep_alive);
            } else {
                try w.sendText(.not_found, "not found", false);
            }
        }
    };

    var handler: Handler = .{};
    var sess: ServerSession(1024, 256, 512) = .{};

    try std.testing.expectEqual(
        ServeOutcome.keep_alive,
        try sess.serveOne(srv.transport(), &handler, Handler.handle),
    );
    try std.testing.expectEqual(
        ServeOutcome.keep_alive,
        try sess.serveOne(srv.transport(), &handler, Handler.handle),
    );
    try std.testing.expectEqual(
        ServeOutcome.close,
        try sess.serveOne(srv.transport(), &handler, Handler.handle),
    );
    try std.testing.expectEqual(@as(usize, 3), handler.calls);

    var resp_buf: [1024]u8 = undefined;
    const n = try cli.transport().read(&resp_buf);
    const resp = resp_buf[0..n];
    try std.testing.expect(std.mem.indexOf(u8, resp, "{\"ok\":true}") != null);
    try std.testing.expect(std.mem.indexOf(u8, resp, "\r\n\r\nhello") != null);
    try std.testing.expect(std.mem.indexOf(u8, resp, "\r\n\r\nfoobar") != null);
}

test "ServerSession upgrades GET /ws/telemetry to WebSocket with RFC 6455 accept key" {
    const Pipe = transport_mod.MemoryPipe(1024);
    var pipe = Pipe.init(false);
    var cli = pipe.endA();
    var srv = pipe.endB();

    const ws_req =
        "GET /ws/telemetry HTTP/1.1\r\n" ++
        "Host: espresso.local\r\n" ++
        "Upgrade: websocket\r\n" ++
        "Connection: Upgrade\r\n" ++
        "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n" ++
        "Sec-WebSocket-Version: 13\r\n" ++
        "\r\n";
    _ = try cli.transport().write(ws_req);

    const WsHandler = struct {
        fn handle(_: *@This(), req: *const RequestHead, _: []const u8, w: *ResponseWriter) types.Error!void {
            if (req.upgrade_websocket) {
                try w.upgradeWebSocket(req.ws_key.?, null);
            } else {
                try w.sendText(.bad_request, "expected ws", false);
            }
        }
    };

    var h: WsHandler = .{};
    var sess: ServerSession(512, 64, 512) = .{};
    try std.testing.expectEqual(
        ServeOutcome.upgraded_websocket,
        try sess.serveOne(srv.transport(), &h, WsHandler.handle),
    );

    var resp_buf: [512]u8 = undefined;
    const n = try cli.transport().read(&resp_buf);
    const validated = try websocket.validateServerHandshake(resp_buf[0..n], "dGhlIHNhbXBsZSBub25jZQ==");
    try std.testing.expect(validated != null);
}

test "ServerSession rejects oversized POST body with HTTP 413" {
    const Pipe = transport_mod.MemoryPipe(1024);
    var pipe = Pipe.init(false);
    var cli = pipe.endA();
    var srv = pipe.endB();
    _ = try cli.transport().write(
        "POST /api/ota HTTP/1.1\r\nHost: espresso.local\r\nContent-Length: 9999\r\n\r\n",
    );

    const Noop = struct {
        fn handle(_: *@This(), _: *const RequestHead, _: []const u8, _: *ResponseWriter) types.Error!void {
            unreachable;
        }
    };

    var h: Noop = .{};
    var sess: ServerSession(512, 64, 512) = .{};
    try std.testing.expectEqual(
        ServeOutcome.close,
        try sess.serveOne(srv.transport(), &h, Noop.handle),
    );

    var resp_buf: [256]u8 = undefined;
    const n = try cli.transport().read(&resp_buf);
    try std.testing.expect(std.mem.indexOf(u8, resp_buf[0..n], "413 Content Too Large") != null);
}

test "HTTP/1.1 server preserves RequestHead slices across multi-read chunked body" {
    const SegStream = struct {
        segments: []const []const u8,
        idx: usize = 0,
        tx_buf: [512]u8 = @splat(0),
        tx_len: usize = 0,

        fn readFn(ctx: *anyopaque, out: []u8) types.Error!usize {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            if (s.idx >= s.segments.len) return 0;
            const seg = s.segments[s.idx];
            s.idx += 1;
            const n = @min(out.len, seg.len);
            @memcpy(out[0..n], seg[0..n]);
            return n;
        }
        fn writeFn(ctx: *anyopaque, data: []const u8) types.Error!usize {
            const s: *@This() = @ptrCast(@alignCast(ctx));
            const n = @min(data.len, s.tx_buf.len - s.tx_len);
            @memcpy(s.tx_buf[s.tx_len .. s.tx_len + n], data[0..n]);
            s.tx_len += n;
            return data.len;
        }
        fn closeFn(_: *anyopaque) void {}
        fn isEncFn(_: *anyopaque) bool {
            return false;
        }
        fn asTransport(self: *@This()) transport_mod.StreamTransport {
            return .{
                .ctx = self,
                .vtable = &.{
                    .read = readFn,
                    .write = writeFn,
                    .close = closeFn,
                    .isEncrypted = isEncFn,
                },
            };
        }
    };

    const segs = [_][]const u8{
        "POST /api/protected HTTP/1.1\r\nHost: device.local\r\nX-Auth: token123\r\nTransfer-Encoding: chunked\r\n\r\n",
        "10\r\nGET /public HTTP\r\n",
        "5\r\nhello\r\n0\r\n\r\n",
    };
    var stream: SegStream = .{ .segments = &segs };
    var srv: ServerSession(512, 256, 512) = .{};

    const Ctx = struct {
        path_ok: bool = false,
        host_ok: bool = false,
        auth_ok: bool = false,
        body_ok: bool = false,
    };
    var ctx: Ctx = .{};

    const Handler = struct {
        fn handle(c: *Ctx, head: *const RequestHead, body: []const u8, w: *ResponseWriter) types.Error!void {
            c.path_ok = std.mem.eql(u8, head.path, "/api/protected");
            c.host_ok = if (head.host) |h| std.mem.eql(u8, h, "device.local") else false;
            c.auth_ok = if (head.getHeader("X-Auth")) |v| std.mem.eql(u8, v, "token123") else false;
            c.body_ok = std.mem.eql(u8, body, "GET /public HTTPhello");
            try w.sendText(.ok, "ok", true);
        }
    };

    const outcome = try srv.serveOne(stream.asTransport(), &ctx, Handler.handle);
    try std.testing.expectEqual(ServeOutcome.keep_alive, outcome);
    try std.testing.expect(ctx.path_ok);
    try std.testing.expect(ctx.host_ok);
    try std.testing.expect(ctx.auth_ok);
    try std.testing.expect(ctx.body_ok);
}
