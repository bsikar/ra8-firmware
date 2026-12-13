//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const console = @import("console");
const wav = @import("wav");
const http = @import("http");

test "console formats u32, ipv4, and bounded strings" {
    var dec: [console.decimal_digits_max]u8 = undefined;
    try std.testing.expectEqualStrings("0", console.formatU32(0, &dec));
    try std.testing.expectEqualStrings("4294967295", console.formatU32(0xFFFFFFFF, &dec));

    var ip_buf: [16]u8 = undefined;
    try std.testing.expectEqualStrings("192.168.1.42", console.formatIp(0xC0A8012A, &ip_buf));

    const long: [600:0]u8 = @splat('x');
    try std.testing.expectEqual(console.console_text_max, console.boundedLen(&long));
}

test "wav header, s16 saturation, and circular ring snapshot match contract" {
    try std.testing.expectEqual(@as(i16, 32767), wav.pcmS16(50000));
    try std.testing.expectEqual(@as(i16, -32768), wav.pcmS16(-50000));
    try std.testing.expectEqual(@as(i16, -1234), wav.pcmS16(-1234));

    var ring: [wav.ring_samples]i32 = @splat(0);
    var meta: wav.AudioBank = .{};
    const frame = [_]i32{ 100, -200, 300, -400 };
    wav.appendFrame(&ring, &meta, &frame, 1000);
    try std.testing.expectEqual(@as(u32, 4), meta.sample_count);
    try std.testing.expectEqual(@as(u32, 4), meta.write_index);

    var out_wav: [wav.header_bytes + 8]u8 = undefined;
    const total = wav.encodeSnapshot(&ring, meta.sample_count, meta.write_index, &out_wav);
    try std.testing.expectEqual(@as(u32, 52), total);
    try std.testing.expectEqualStrings("RIFF", out_wav[0..4]);
    try std.testing.expectEqualStrings("WAVEfmt ", out_wav[8..16]);
    try std.testing.expectEqualStrings("data", out_wav[36..40]);
    try std.testing.expectEqual(@as(u8, 8), out_wav[40]);
    try std.testing.expectEqual(@as(u16, 100), @as(u16, out_wav[44]) | (@as(u16, out_wav[45]) << 8));
}

test "http request matching and response headers" {
    try std.testing.expect(http.requestIs("GET /stream.mjpg HTTP/1.1\r\n", "/stream.mjpg"));
    try std.testing.expect(http.requestIs("GET /stream.mjpg?t=123 HTTP/1.1\r\n", "/stream.mjpg"));
    try std.testing.expect(!http.requestIs("POST /stream.mjpg HTTP/1.1\r\n", "/stream.mjpg"));
    try std.testing.expect(!http.requestIs("GET /stream.mjpgx HTTP/1.1\r\n", "/stream.mjpg"));

    var hdr: [320]u8 = undefined;
    const len = http.formatResponseHeader(&hdr, "image/jpeg", 1234, .{
        .timestamp_ms = 500,
        .capture_ms = 12,
        .convert_ms = 3,
        .encode_ms = 8,
    }, 500);
    const text = hdr[0..len];
    try std.testing.expect(std.mem.indexOf(u8, text, "Server-Timing: capture;dur=12, convert;dur=3, encode;dur=8") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "X-RA8-Timestamp-Ms: 500") != null);
    try std.testing.expect(std.mem.indexOf(u8, text, "Content-Length: 1234") != null);
}
