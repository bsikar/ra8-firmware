//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure HTTP request routing and bounded response/part header formatting
//! for `c6_camera_server`.

const std = @import("std");
const console = @import("console");

pub const http_get_min: usize = 5;

pub const FrameTiming = extern struct {
    timestamp_ms: u32 = 0,
    capture_ms: u32 = 0,
    convert_ms: u32 = 0,
    encode_ms: u32 = 0,
};

pub const page_html =
    "<!doctype html><html><head><meta charset=utf-8>" ++
    "<meta name=viewport content='width=device-width,initial-scale=1'>" ++
    "<title>EK-RA8D2 Camera</title><style>body{margin:0;background:#111;color:#eee;" ++
    "font:16px system-ui;display:grid;place-items:center;min-height:100vh}main{text-align:center}" ++
    "img{width:min(96vw,960px);height:auto;image-rendering:auto;border:1px solid #333}" ++
    "small{display:block;margin-top:.5rem;color:#aaa}audio{margin-top:1rem}</style></head><body><main>" ++
    "<h1>EK-RA8D2 / OV5640</h1><img id=stream src=/stream.mjpg alt='live camera'>" ++
    "<small>bounded multipart MJPEG stream with automatic reconnect</small>" ++
    "<audio controls src=/audio.wav></audio>" ++
    "<small>latest rolling one-second onboard MIC1 recording</small>" ++
    "<script>const s=document.getElementById('stream');s.onerror=()=>{" ++
    "setTimeout(()=>{s.src='/stream.mjpg?t='+Date.now()},1000)}</script>" ++
    "</main></body></html>";

pub const stream_header =
    "HTTP/1.1 200 OK\r\n" ++
    "Content-Type: multipart/x-mixed-replace; boundary=frame\r\n" ++
    "Cache-Control: no-store, no-cache\r\n" ++
    "Connection: close\r\n\r\n";

fn appendText(out: []u8, at_in: usize, text: []const u8) usize {
    var at = at_in;
    for (text) |ch| {
        if (at >= out.len) break;
        out[at] = ch;
        at += 1;
    }
    return at;
}

fn appendU32(out: []u8, at: usize, value: u32) usize {
    var dec: [console.decimal_digits_max]u8 = undefined;
    return appendText(out, at, console.formatU32(value, &dec));
}

pub fn formatResponseHeader(
    out: []u8,
    content_type: []const u8,
    body_bytes: u32,
    timing: ?FrameTiming,
    timestamp_ms: u32,
) usize {
    var len = appendText(out, 0, "HTTP/1.1 200 OK\r\nContent-Type: ");
    len = appendText(out, len, content_type);
    if (timing) |t| {
        len = appendText(out, len, "\r\nServer-Timing: capture;dur=");
        len = appendU32(out, len, t.capture_ms);
        len = appendText(out, len, ", convert;dur=");
        len = appendU32(out, len, t.convert_ms);
        len = appendText(out, len, ", encode;dur=");
        len = appendU32(out, len, t.encode_ms);
    }
    if (timestamp_ms != 0) {
        len = appendText(out, len, "\r\nX-RA8-Timestamp-Ms: ");
        len = appendU32(out, len, timestamp_ms);
    }
    len = appendText(out, len, "\r\nContent-Length: ");
    len = appendU32(out, len, body_bytes);
    return appendText(out, len, "\r\nCache-Control: no-store, no-cache\r\nConnection: close\r\n\r\n");
}

pub fn formatStreamPartHeader(out: []u8, jpeg_bytes: u32) usize {
    var len = appendText(out, 0, "--frame\r\nContent-Type: image/jpeg\r\nContent-Length: ");
    len = appendU32(out, len, jpeg_bytes);
    return appendText(out, len, "\r\n\r\n");
}

pub fn requestIs(request: []const u8, path: []const u8) bool {
    if (request.len < http_get_min) return false;
    if (!std.mem.eql(u8, request[0..4], "GET ")) return false;
    const rest = request[4..];
    if (rest.len <= path.len) return false;
    if (!std.mem.eql(u8, rest[0..path.len], path)) return false;
    const next = rest[path.len];
    return next == ' ' or next == '?';
}

test "c6_camera_server http formats part headers and bounds request matching" {
    const testing = std.testing;
    try testing.expect(requestIs("GET / HTTP/1.1\r\n", "/"));
    try testing.expect(!requestIs("GET ", "/"));
    try testing.expect(!requestIs("HEAD / HTTP/1.1\r\n", "/"));
    var part: [128]u8 = @splat(0);
    const n = formatStreamPartHeader(&part, 4096);
    try testing.expectEqualStrings("--frame\r\nContent-Type: image/jpeg\r\nContent-Length: 4096\r\n\r\n", part[0..n]);
    var tiny: [4]u8 = @splat(0);
    try testing.expectEqual(@as(usize, 4), appendText(&tiny, 0, "overflow"));
}
