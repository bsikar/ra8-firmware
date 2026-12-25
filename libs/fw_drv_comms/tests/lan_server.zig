//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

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
