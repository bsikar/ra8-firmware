//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap HTTP/1.1 local book-drop server:
//! - Constant-time 6-digit PIN authentication with attempt lockout
//! - Strict filename & extension validation (blocks `..`, `/`, `\`, NUL, hidden)
//! - Bounded streaming upload with incremental SHA-256 verification
//! - Clean abort on truncated upload or oversized `Content-Length`.

const std = @import("std");
const http_mod = @import("http_client.zig");

const Transport = http_mod.Transport;
const HttpError = http_mod.HttpError;

pub const PIN_LEN: usize = 6;
pub const MAX_FILENAME_LEN: usize = 96;
pub const DEFAULT_MAX_UPLOAD_BYTES: u64 = 64 * 1024 * 1024;
pub const DEFAULT_MAX_FAILED_ATTEMPTS: u8 = 5;

pub const LanServerError = error{
    InvalidPinFormat,
    PinLockedOut,
    Unauthorized,
    InvalidFilename,
    UnsupportedExtension,
    PayloadTooLarge,
    SmugglingDetected,
    MalformedRequest,
    MethodNotAllowed,
    NotFound,
    SinkFailed,
    TransportFailed,
    TruncatedUpload,
};

pub const UploadSink = struct {
    ptr: *anyopaque,
    begin: *const fn (ptr: *anyopaque, filename: []const u8, expected_len: u64) LanServerError!void,
    writeChunk: *const fn (ptr: *anyopaque, bytes: []const u8) LanServerError!void,
    finish: *const fn (ptr: *anyopaque, sha256: *const [32]u8, total_bytes: u64) LanServerError!void,
    abort: *const fn (ptr: *anyopaque) void,
};

pub const LanServerConfig = struct {
    pin: [PIN_LEN]u8 = "123456".*,
    max_upload_bytes: u64 = DEFAULT_MAX_UPLOAD_BYTES,
    max_failed_attempts: u8 = DEFAULT_MAX_FAILED_ATTEMPTS,
};

pub const HandledRequest = struct {
    status_code: u16 = 0,
    uploaded_bytes: u64 = 0,
    sha256: [32]u8 = @splat(0),
    filename_buf: [MAX_FILENAME_LEN]u8 = @splat(0),
    filename_len: u8 = 0,

    pub fn filename(self: *const HandledRequest) []const u8 {
        return self.filename_buf[0..self.filename_len];
    }
};

pub const LanDropServer = struct {
    cfg: LanServerConfig,
    failed_attempts: u8 = 0,
    locked_out: bool = false,
    accepted_uploads: u32 = 0,
    rejected_requests: u32 = 0,
    rx_buf: [1536]u8 = @splat(0),

    /// Initialize a `LanDropServer` in place without returning a 1.5+ KiB struct by value.
    pub fn initInPlace(self: *LanDropServer, cfg: LanServerConfig) LanServerError!void {
        if (!isValidSixDigitPin(&cfg.pin)) return LanServerError.InvalidPinFormat;
        self.cfg = cfg;
        self.failed_attempts = 0;
        self.locked_out = false;
        self.accepted_uploads = 0;
        self.rejected_requests = 0;
    }

    pub fn init(cfg: LanServerConfig) LanServerError!LanDropServer {
        var srv: LanDropServer = undefined;
        try srv.initInPlace(cfg);
        return srv;
    }

    pub fn rotatePin(self: *LanDropServer, new_pin: [PIN_LEN]u8) LanServerError!void {
        if (!isValidSixDigitPin(&new_pin)) return LanServerError.InvalidPinFormat;
        self.cfg.pin = new_pin;
        self.failed_attempts = 0;
        self.locked_out = false;
    }

    pub fn isLockedOut(self: *const LanDropServer) bool {
        return self.locked_out;
    }

    /// Handle a single HTTP/1.1 request over `transport`, streaming any upload
    /// directly into `sink` without heap allocation.
    pub fn handleConnection(self: *LanDropServer, transport: Transport, sink: UploadSink) LanServerError!HandledRequest {
        var rx_len: usize = 0;
        var hdr_end: ?usize = null;
        while (hdr_end == null) {
            if (rx_len >= self.rx_buf.len) {
                try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"headers_too_large\"}");
                self.rejected_requests += 1;
                return LanServerError.MalformedRequest;
            }
            const avail = self.rx_buf.len - rx_len;
            const n = transport.readSome(transport.ptr, self.rx_buf[rx_len..]) catch
                return LanServerError.TransportFailed;
            if (n == 0) return LanServerError.MalformedRequest;
            if (n > avail) return LanServerError.TransportFailed;
            rx_len += n;
            hdr_end = std.mem.indexOf(u8, self.rx_buf[0..rx_len], "\r\n\r\n");
        }

        const header_slice = self.rx_buf[0..hdr_end.?];
        const body_prefix = self.rx_buf[hdr_end.? + 4 .. rx_len];

        var lines = std.mem.splitSequence(u8, header_slice, "\r\n");
        const req_line = lines.next() orelse return LanServerError.MalformedRequest;
        var parts = std.mem.splitScalar(u8, req_line, ' ');
        const method_str = parts.next() orelse return LanServerError.MalformedRequest;
        const target = parts.next() orelse return LanServerError.MalformedRequest;
        const version = parts.next() orelse return LanServerError.MalformedRequest;
        if (parts.next() != null or
            (!std.mem.eql(u8, version, "HTTP/1.1") and !std.mem.eql(u8, version, "HTTP/1.0")))
        {
            try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"bad_http_version\"}");
            self.rejected_requests +|= 1;
            return LanServerError.MalformedRequest;
        }

        // Parse request headers cleanly with smuggling refusal.
        var content_length: ?u64 = null;
        var saw_te = false;
        var pin_hdr: []const u8 = "";
        var filename_hdr: []const u8 = "";

        while (lines.next()) |line| {
            if (line.len == 0) continue;
            const colon = std.mem.indexOfScalar(u8, line, ':') orelse {
                try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"malformed_header\"}");
                self.rejected_requests += 1;
                return LanServerError.MalformedRequest;
            };
            const name = line[0..colon];
            const val = std.mem.trim(u8, line[colon + 1 ..], " \t");
            if (std.ascii.eqlIgnoreCase(name, "Content-Length")) {
                const cl = parseStrictDecU64(val) orelse {
                    try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"bad_content_length\"}");
                    self.rejected_requests +|= 1;
                    return LanServerError.MalformedRequest;
                };
                if (content_length != null and content_length.? != cl) {
                    try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"smuggling\"}");
                    self.rejected_requests += 1;
                    return LanServerError.SmugglingDetected;
                }
                content_length = cl;
            } else if (std.ascii.eqlIgnoreCase(name, "Transfer-Encoding")) {
                saw_te = true;
            } else if (std.ascii.eqlIgnoreCase(name, "X-Pin")) {
                pin_hdr = val;
            } else if (std.ascii.eqlIgnoreCase(name, "X-Filename")) {
                filename_hdr = val;
            }
        }

        if (saw_te) {
            try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"unsupported_transfer_encoding\"}");
            self.rejected_requests += 1;
            return LanServerError.SmugglingDetected;
        }

        // Route dispatch.
        if (std.mem.eql(u8, target, "/") or std.mem.eql(u8, target, "/status")) {
            if (!std.mem.eql(u8, method_str, "GET")) {
                try writeSimpleResponse(transport, 405, "Method Not Allowed", "{\"error\":\"method_not_allowed\"}");
                self.rejected_requests += 1;
                return LanServerError.MethodNotAllowed;
            }
            var json_buf: [160]u8 = undefined;
            const body = std.fmt.bufPrint(
                &json_buf,
                "{{\"ready\":true,\"locked\":{s},\"max_upload_bytes\":{d},\"uploads\":{d}}}",
                .{ if (self.locked_out) "true" else "false", self.cfg.max_upload_bytes, self.accepted_uploads },
            ) catch "{}";
            try writeSimpleResponse(transport, 200, "OK", body);
            return .{ .status_code = 200 };
        }

        const qmark = std.mem.indexOfScalar(u8, target, '?') orelse target.len;
        const route_path = target[0..qmark];
        const query = if (qmark < target.len) target[qmark + 1 ..] else "";

        if (!std.mem.eql(u8, route_path, "/upload")) {
            try writeSimpleResponse(transport, 404, "Not Found", "{\"error\":\"not_found\"}");
            self.rejected_requests += 1;
            return LanServerError.NotFound;
        }
        if (!std.mem.eql(u8, method_str, "POST")) {
            try writeSimpleResponse(transport, 405, "Method Not Allowed", "{\"error\":\"method_not_allowed\"}");
            self.rejected_requests += 1;
            return LanServerError.MethodNotAllowed;
        }

        // PIN authentication with constant-time compare + lockout.
        if (self.locked_out) {
            try writeSimpleResponse(transport, 429, "Too Many Requests", "{\"error\":\"pin_locked_out\"}");
            self.rejected_requests += 1;
            return LanServerError.PinLockedOut;
        }
        if (!constantTimePinEql(&self.cfg.pin, pin_hdr)) {
            self.failed_attempts +|= 1;
            self.rejected_requests += 1;
            if (self.failed_attempts >= self.cfg.max_failed_attempts) {
                self.locked_out = true;
            }
            try writeSimpleResponse(transport, 401, "Unauthorized", "{\"error\":\"invalid_pin\"}");
            return LanServerError.Unauthorized;
        }
        self.failed_attempts = 0;

        // Extract and strictly validate filename (`X-Filename` header or `?name=` query param).
        const raw_name = if (filename_hdr.len > 0) filename_hdr else queryParam(query, "name");
        validateUploadFilename(raw_name) catch |err| {
            try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"invalid_filename\"}");
            self.rejected_requests += 1;
            return err;
        };

        const cl = content_length orelse {
            try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"missing_content_length\"}");
            self.rejected_requests += 1;
            return LanServerError.MalformedRequest;
        };
        if (cl == 0 or cl > self.cfg.max_upload_bytes) {
            try writeSimpleResponse(transport, 413, "Payload Too Large", "{\"error\":\"payload_too_large\"}");
            self.rejected_requests += 1;
            return LanServerError.PayloadTooLarge;
        }

        // Preserve filename out of `self.rx_buf` before reusing `self.rx_buf` for body streaming.
        var result = HandledRequest{
            .status_code = 201,
            .filename_len = @intCast(raw_name.len),
        };
        @memcpy(result.filename_buf[0..raw_name.len], raw_name);
        const filename_slice = result.filename_buf[0..result.filename_len];

        // Stream upload into `sink` while hashing incrementally with SHA-256.
        sink.begin(sink.ptr, filename_slice, cl) catch {
            try writeSimpleResponse(transport, 500, "Internal Server Error", "{\"error\":\"sink_begin_failed\"}");
            return LanServerError.SinkFailed;
        };
        var hasher = std.crypto.hash.sha2.Sha256.init(.{});
        var written: u64 = 0;

        const pref_take: usize = @intCast(@min(@as(u64, body_prefix.len), cl));
        if (pref_take > 0) {
            sink.writeChunk(sink.ptr, body_prefix[0..pref_take]) catch {
                sink.abort(sink.ptr);
                return LanServerError.SinkFailed;
            };
            hasher.update(body_prefix[0..pref_take]);
            written += pref_take;
        }

        const chunk_buf = self.rx_buf[0..512];
        while (written < cl) {
            const want: usize = @intCast(@min(cl - written, chunk_buf.len));
            const n = transport.readSome(transport.ptr, chunk_buf[0..want]) catch {
                sink.abort(sink.ptr);
                return LanServerError.TransportFailed;
            };
            if (n == 0) {
                sink.abort(sink.ptr);
                try writeSimpleResponse(transport, 400, "Bad Request", "{\"error\":\"truncated_upload\"}");
                return LanServerError.TruncatedUpload;
            }
            if (n > want) {
                sink.abort(sink.ptr);
                return LanServerError.TransportFailed;
            }
            sink.writeChunk(sink.ptr, chunk_buf[0..n]) catch {
                sink.abort(sink.ptr);
                return LanServerError.SinkFailed;
            };
            hasher.update(chunk_buf[0..n]);
            written += n;
        }

        var digest: [32]u8 = undefined;
        hasher.final(&digest);
        sink.finish(sink.ptr, &digest, written) catch {
            sink.abort(sink.ptr);
            return LanServerError.SinkFailed;
        };

        self.accepted_uploads +|= 1;
        var hex_sha: [64]u8 = undefined;
        formatHexLower(&digest, &hex_sha);
        const json = std.fmt.bufPrint(
            self.rx_buf[0..256],
            "{{\"status\":\"ok\",\"bytes\":{d},\"sha256\":\"{s}\"}}",
            .{ written, hex_sha[0..64] },
        ) catch "{\"status\":\"ok\"}";
        try writeSimpleResponse(transport, 201, "Created", json);

        result.uploaded_bytes = written;
        result.sha256 = digest;
        return result;
    }
};

pub fn isValidSixDigitPin(pin: []const u8) bool {
    if (pin.len != PIN_LEN) return false;
    for (pin) |ch| {
        if (ch < '0' or ch > '9') return false;
    }
    return true;
}

/// Constant-time comparison of 6-digit PINs (no early exit on mismatch).
pub fn constantTimePinEql(expected: *const [PIN_LEN]u8, candidate: []const u8) bool {
    if (candidate.len != PIN_LEN) return false;
    var diff: u8 = 0;
    var i: usize = 0;
    while (i < PIN_LEN) : (i += 1) {
        diff |= expected[i] ^ candidate[i];
    }
    return diff == 0;
}

/// Validate upload filename: flat basename only (zero `/`, `\`, `..`, NUL, hidden)
/// and allow-listed ereader/DAP/fwapp file extensions.
pub fn validateUploadFilename(name: []const u8) LanServerError!void {
    if (name.len == 0 or name.len > MAX_FILENAME_LEN) return LanServerError.InvalidFilename;
    if (name[0] == '.') return LanServerError.InvalidFilename;
    if (std.mem.indexOf(u8, name, "..") != null) return LanServerError.InvalidFilename;

    for (name) |ch| {
        if (ch == '/' or ch == '\\' or ch == 0 or ch < 0x20 or ch == 0x7F or ch == ':') {
            return LanServerError.InvalidFilename;
        }
    }

    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return LanServerError.UnsupportedExtension;
    const ext = name[dot..];
    const allowed = [_][]const u8{
        ".epub", ".cbz", ".cbr", ".pdf", ".flac", ".wav", ".mp3", ".opus", ".fwapp",
    };
    for (allowed) |ok_ext| {
        if (std.ascii.eqlIgnoreCase(ext, ok_ext)) return;
    }
    return LanServerError.UnsupportedExtension;
}

fn queryParam(query: []const u8, key: []const u8) []const u8 {
    var pairs = std.mem.splitScalar(u8, query, '&');
    while (pairs.next()) |kv| {
        const eq = std.mem.indexOfScalar(u8, kv, '=') orelse continue;
        if (std.mem.eql(u8, kv[0..eq], key)) return kv[eq + 1 ..];
    }
    return "";
}

fn writeSimpleResponse(transport: Transport, status: u16, reason: []const u8, body: []const u8) LanServerError!void {
    var hdr_buf: [256]u8 = undefined;
    const hdr = std.fmt.bufPrint(
        &hdr_buf,
        "HTTP/1.1 {d} {s}\r\nContent-Type: application/json\r\nContent-Length: {d}\r\nConnection: close\r\n\r\n",
        .{ status, reason, body.len },
    ) catch return LanServerError.MalformedRequest;
    transport.writeAll(transport.ptr, hdr) catch return LanServerError.TransportFailed;
    if (body.len > 0) {
        transport.writeAll(transport.ptr, body) catch return LanServerError.TransportFailed;
    }
}

fn parseStrictDecU64(dec: []const u8) ?u64 {
    if (dec.len == 0 or dec.len > 20) return null;
    var val: u64 = 0;
    for (dec) |ch| {
        if (ch < '0' or ch > '9') return null;
        val = std.math.mul(u64, val, 10) catch return null;
        val = std.math.add(u64, val, ch - '0') catch return null;
    }
    return val;
}

fn formatHexLower(bytes: []const u8, out: []u8) void {
    const hex = "0123456789abcdef";
    for (bytes, 0..) |b, i| {
        out[i * 2] = hex[b >> 4];
        out[i * 2 + 1] = hex[b & 0x0F];
    }
}

test "LanDropServer streams authenticated upload with exact incremental SHA-256" {
    var srv = try comms.LanDropServer.init(.{ .pin = "847291".*, .max_upload_bytes = 2048 });
    var conn = MockConn{ .max_chunk = 19 }; // fragmented reads across header/body boundary
    var sink = MemSink{};

    const payload = "PK\x03\x04SYNTHETIC_EPUB_CONTENT_FOR_SHA256_VERIFY";
    var req_buf: [512]u8 = undefined;
    const req = try std.fmt.bufPrint(
        &req_buf,
        "POST /upload?name=frankenstein.epub HTTP/1.1\r\n" ++
            "Host: 192.0.2.10\r\n" ++
            "X-Pin: 847291\r\n" ++
            "Content-Length: {d}\r\n\r\n{s}",
        .{ payload.len, payload },
    );
    conn.setRx(req);

    const res = try srv.handleConnection(conn.transport(), sink.sink());
    try testing.expectEqual(@as(u16, 201), res.status_code);
    try testing.expectEqual(@as(u64, payload.len), res.uploaded_bytes);
    try testing.expectEqualStrings("frankenstein.epub", res.filename());
    try testing.expect(sink.finished and !sink.aborted);
    try testing.expectEqualStrings(payload, sink.buf[0..sink.len]);

    var expected_sha: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(payload, &expected_sha, .{});
    try testing.expectEqualSlices(u8, &expected_sha, &res.sha256);
    try testing.expect(std.mem.indexOf(u8, conn.txSlice(), "HTTP/1.1 201 Created") != null);

    // Status route returns JSON summary.
    conn.setRx("GET /status HTTP/1.1\r\nHost: 192.0.2.10\r\n\r\n");
    const st = try srv.handleConnection(conn.transport(), sink.sink());
    try testing.expectEqual(@as(u16, 200), st.status_code);
    try testing.expect(std.mem.indexOf(u8, conn.txSlice(), "\"uploads\":1") != null);
}

test "LanDropServer enforces 6-digit PIN lockout and clears on rotatePin" {
    var srv = try comms.LanDropServer.init(.{ .pin = "004200".*, .max_failed_attempts = 3 });
    var conn = MockConn{};
    var sink = MemSink{};

    const bad_req = "POST /upload?name=a.epub HTTP/1.1\r\nX-Pin: 999999\r\nContent-Length: 4\r\n\r\nDATA";
    var i: usize = 0;
    while (i < 3) : (i += 1) {
        conn.setRx(bad_req);
        try testing.expectError(comms.LanServerError.Unauthorized, srv.handleConnection(conn.transport(), sink.sink()));
    }
    try testing.expect(srv.isLockedOut());

    // Even valid PIN is blocked once locked out (429 Too Many Requests).
    conn.setRx("POST /upload?name=a.epub HTTP/1.1\r\nX-Pin: 004200\r\nContent-Length: 4\r\n\r\nDATA");
    try testing.expectError(comms.LanServerError.PinLockedOut, srv.handleConnection(conn.transport(), sink.sink()));
    try testing.expect(std.mem.indexOf(u8, conn.txSlice(), "429 Too Many Requests") != null);

    try srv.rotatePin("654321".*);
    try testing.expect(!srv.isLockedOut());
}

test "LanDropServer blocks path traversal, bad extensions, oversized uploads, and smuggling" {
    var srv = try comms.LanDropServer.init(.{ .pin = "111222".*, .max_upload_bytes = 64 });
    var conn = MockConn{};
    var sink = MemSink{};

    const traversal = "POST /upload?name=../../etc/passwd.epub HTTP/1.1\r\nX-Pin: 111222\r\nContent-Length: 4\r\n\r\nDATA";
    conn.setRx(traversal);
    try testing.expectError(comms.LanServerError.InvalidFilename, srv.handleConnection(conn.transport(), sink.sink()));

    const bad_ext = "POST /upload?name=evil.sh HTTP/1.1\r\nX-Pin: 111222\r\nContent-Length: 4\r\n\r\nDATA";
    conn.setRx(bad_ext);
    try testing.expectError(comms.LanServerError.UnsupportedExtension, srv.handleConnection(conn.transport(), sink.sink()));

    const too_big = "POST /upload?name=huge.epub HTTP/1.1\r\nX-Pin: 111222\r\nContent-Length: 9999\r\n\r\nDATA";
    conn.setRx(too_big);
    try testing.expectError(comms.LanServerError.PayloadTooLarge, srv.handleConnection(conn.transport(), sink.sink()));
    try testing.expect(std.mem.indexOf(u8, conn.txSlice(), "413 Payload Too Large") != null);

    const smuggled = "POST /upload?name=a.epub HTTP/1.1\r\nX-Pin: 111222\r\nTransfer-Encoding: chunked\r\nContent-Length: 4\r\n\r\nDATA";
    conn.setRx(smuggled);
    try testing.expectError(comms.LanServerError.SmugglingDetected, srv.handleConnection(conn.transport(), sink.sink()));
}

test "LanDropServer calls sink.abort cleanly when upload stream truncates early" {
    var srv = try comms.LanDropServer.init(.{ .pin = "246810".*, .max_upload_bytes = 1024 });
    var conn = MockConn{};
    var sink = MemSink{};

    conn.setRx("POST /upload?name=partial.epub HTTP/1.1\r\nX-Pin: 246810\r\nContent-Length: 100\r\n\r\nONLY_10_BY");
    try testing.expectError(comms.LanServerError.TruncatedUpload, srv.handleConnection(conn.transport(), sink.sink()));
    try testing.expect(sink.aborted and !sink.finished);
}

test "LanDropServer rejects non-strict Content-Length digits and trailing request-line tokens" {
    var srv = try comms.LanDropServer.init(.{ .pin = "246810".*, .max_upload_bytes = 1024 });
    var conn = MockConn{};
    var sink = MemSink{};

    conn.setRx("GET /status HTTP/1.1 EXTRA\r\nHost: local\r\n\r\n");
    try testing.expectError(comms.LanServerError.MalformedRequest, srv.handleConnection(conn.transport(), sink.sink()));

    conn = MockConn{};
    conn.setRx("POST /upload?name=a.epub HTTP/1.1\r\nX-Pin: 246810\r\nContent-Length: +4\r\n\r\nabcd");
    try testing.expectError(comms.LanServerError.MalformedRequest, srv.handleConnection(conn.transport(), sink.sink()));

    conn = MockConn{};
    conn.setRx("POST /upload?name=a.epub HTTP/1.1\r\nX-Pin: 246810\r\nContent-Length: 1_0\r\n\r\n0123456789");
    try testing.expectError(comms.LanServerError.MalformedRequest, srv.handleConnection(conn.transport(), sink.sink()));
}

test "LanDropServer.initInPlace validates PIN and initializes without by-value return" {
    var srv: comms.LanDropServer = undefined;
    try testing.expectError(comms.LanServerError.InvalidPinFormat, srv.initInPlace(.{ .pin = "12ab56".* }));
    try srv.initInPlace(.{ .pin = "739104".*, .max_upload_bytes = 512 });
    try testing.expect(!srv.isLockedOut());

    var conn = MockConn{};
    var sink = MemSink{};
    conn.setRx("GET /status HTTP/1.1\r\nHost: local\r\n\r\n");
    const st = try srv.handleConnection(conn.transport(), sink.sink());
    try testing.expectEqual(@as(u16, 200), st.status_code);
}

const comms = @import("root.zig");
const testing = std.testing;

const MockConn = struct {
    rx: [2048]u8 = @splat(0),
    rx_pos: usize = 0,
    rx_len: usize = 0,
    tx: [1024]u8 = @splat(0),
    tx_len: usize = 0,
    max_chunk: usize = 2048,

    fn transport(self: *MockConn) comms.Transport {
        return .{ .ptr = @ptrCast(self), .writeAll = writeAllFn, .readSome = readSomeFn };
    }

    fn setRx(self: *MockConn, s: []const u8) void {
        self.rx_pos = 0;
        self.rx_len = s.len;
        @memcpy(self.rx[0..s.len], s);
        self.tx_len = 0;
    }

    fn txSlice(self: *const MockConn) []const u8 {
        return self.tx[0..self.tx_len];
    }

    fn writeAllFn(raw: *anyopaque, bytes: []const u8) comms.HttpError!void {
        const self: *MockConn = @ptrCast(@alignCast(raw));
        @memcpy(self.tx[self.tx_len .. self.tx_len + bytes.len], bytes);
        self.tx_len += bytes.len;
    }

    fn readSomeFn(raw: *anyopaque, out: []u8) comms.HttpError!usize {
        const self: *MockConn = @ptrCast(@alignCast(raw));
        if (self.rx_pos >= self.rx_len) return 0;
        const n = @min(@min(self.rx_len - self.rx_pos, out.len), self.max_chunk);
        @memcpy(out[0..n], self.rx[self.rx_pos .. self.rx_pos + n]);
        self.rx_pos += n;
        return n;
    }
};

const MemSink = struct {
    buf: [1024]u8 = @splat(0),
    len: usize = 0,
    finished: bool = false,
    aborted: bool = false,
    sha: [32]u8 = @splat(0),

    fn sink(self: *MemSink) comms.UploadSink {
        return .{
            .ptr = @ptrCast(self),
            .begin = beginFn,
            .writeChunk = writeFn,
            .finish = finishFn,
            .abort = abortFn,
        };
    }

    fn beginFn(raw: *anyopaque, _: []const u8, _: u64) comms.LanServerError!void {
        const self: *MemSink = @ptrCast(@alignCast(raw));
        self.len = 0;
        self.finished = false;
        self.aborted = false;
    }

    fn writeFn(raw: *anyopaque, bytes: []const u8) comms.LanServerError!void {
        const self: *MemSink = @ptrCast(@alignCast(raw));
        if (self.len + bytes.len > self.buf.len) return comms.LanServerError.SinkFailed;
        @memcpy(self.buf[self.len .. self.len + bytes.len], bytes);
        self.len += bytes.len;
    }

    fn finishFn(raw: *anyopaque, sha: *const [32]u8, _: u64) comms.LanServerError!void {
        const self: *MemSink = @ptrCast(@alignCast(raw));
        self.sha = sha.*;
        self.finished = true;
    }

    fn abortFn(raw: *anyopaque) void {
        const self: *MemSink = @ptrCast(@alignCast(raw));
        self.aborted = true;
    }
};
