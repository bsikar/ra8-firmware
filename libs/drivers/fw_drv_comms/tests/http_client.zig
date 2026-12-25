//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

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
