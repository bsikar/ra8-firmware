//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Heap-free console formatting helpers for `c6_camera_server`.

pub const console_text_max: usize = 512;
pub const decimal_digits_max: usize = 10;

pub fn boundedLen(text: [*:0]const u8) usize {
    var len: usize = 0;
    while (len < console_text_max and text[len] != 0) : (len += 1) {}
    return len;
}

pub fn formatU32(value_in: u32, out: *[decimal_digits_max]u8) []const u8 {
    var reverse: [decimal_digits_max]u8 = @splat(0);
    var value = value_in;
    var count: usize = 0;
    while (true) {
        reverse[count] = '0' + @as(u8, @intCast(value % 10));
        value /= 10;
        count += 1;
        if (value == 0 or count >= decimal_digits_max) break;
    }
    for (0..count) |i| {
        out[i] = reverse[count - 1 - i];
    }
    return out[0..count];
}

pub fn formatIp(ip: u32, out: *[16]u8) []const u8 {
    const shifts = [_]u5{ 24, 16, 8, 0 };
    var pos: usize = 0;
    for (shifts, 0..) |shift, idx| {
        if (idx != 0) {
            out[pos] = '.';
            pos += 1;
        }
        var dec: [decimal_digits_max]u8 = undefined;
        const octet: u32 = (ip >> shift) & 0xFF;
        const slice = formatU32(octet, &dec);
        @memcpy(out[pos .. pos + slice.len], slice);
        pos += slice.len;
    }
    return out[0..pos];
}

test "c6_camera_server console formats decimal bounds and RFC5737 IPv4" {
    const testing = @import("std").testing;
    var dec: [decimal_digits_max]u8 = undefined;
    try testing.expectEqualStrings("0", formatU32(0, &dec));
    try testing.expectEqualStrings("12345", formatU32(12345, &dec));
    var ip_buf: [16]u8 = undefined;
    // 198.51.100.42 (RFC 5737 TEST-NET-2)
    try testing.expectEqualStrings("198.51.100.42", formatIp(0xC633642A, &ip_buf));
    try testing.expectEqual(@as(usize, 3), boundedLen("abc"));
}
