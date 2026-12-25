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
