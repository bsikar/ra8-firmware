//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for project-owned freestanding C runtime primitives.
//! Ported from `tests/core/src/test_ra8_freestanding.c`.
//! Exercises zero-length requests, boundary conditions, unaligned operations,
//! overlap directions, unsigned character comparisons, and string edge cases.

const std = @import("std");
const c = @import("c");

const k_fs_canary_head: usize = 8;
const k_fs_canary_tail: usize = 8;
const k_fs_buffer_size: usize = 256;
const k_fs_canary_val: u8 = 0xCC;

const GuardedBuf = struct {
    pre: [k_fs_canary_head]u8,
    data: [k_fs_buffer_size]u8,
    post: [k_fs_canary_tail]u8,
};

var s_gb1: GuardedBuf = undefined;
var s_gb2: GuardedBuf = undefined;

fn bufInit(gb: *GuardedBuf) void {
    gb.pre = @splat(k_fs_canary_val);
    gb.data = @splat(0);
    gb.post = @splat(k_fs_canary_val);
}

fn assertCanaries(gb: *const GuardedBuf) !void {
    for (gb.pre) |b| {
        try std.testing.expectEqual(k_fs_canary_val, b);
    }
    for (gb.post) |b| {
        try std.testing.expectEqual(k_fs_canary_val, b);
    }
}

// MC/DC: (no compound decisions under test -- loop bounds and byte writes)
test "memset basic and unaligned" {
    bufInit(&s_gb1);

    // Zero length
    var ret = c.ra8_memset(&s_gb1.data[4], 0x55, 0);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_gb1.data[4])), ret);
    try std.testing.expectEqual(@as(u8, 0), s_gb1.data[4]);
    try assertCanaries(&s_gb1);

    // Odd size unaligned fill
    ret = c.ra8_memset(&s_gb1.data[3], 0xAA, 17);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_gb1.data[3])), ret);
    try std.testing.expectEqual(@as(u8, 0), s_gb1.data[2]);
    for (0..17) |i| {
        try std.testing.expectEqual(@as(u8, 0xAA), s_gb1.data[3 + i]);
    }
    try std.testing.expectEqual(@as(u8, 0), s_gb1.data[20]);
    try assertCanaries(&s_gb1);
}

// MC/DC: (no compound decisions under test -- value range coverage)
test "memset patterns" {
    bufInit(&s_gb1);
    const patterns = [_]u8{ 0x00, 0x01, 0x7F, 0x80, 0x55, 0xAA, 0xFE, 0xFF };

    for (patterns) |pat| {
        _ = c.ra8_memset(&s_gb1.data, @as(c_int, pat), 64);
        for (0..64) |i| {
            try std.testing.expectEqual(pat, s_gb1.data[i]);
        }
    }
    try assertCanaries(&s_gb1);
}

// MC/DC: (no compound decisions under test -- linear copy loop)
test "memcpy" {
    bufInit(&s_gb1);
    bufInit(&s_gb2);

    for (0..k_fs_buffer_size) |i| {
        s_gb2.data[i] = @truncate(i & 0xFF);
    }

    // Zero length
    var ret = c.ra8_memcpy(&s_gb1.data[1], &s_gb2.data[1], 0);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_gb1.data[1])), ret);

    // Unaligned copy (src offset 3, dst offset 5, length 29)
    ret = c.ra8_memcpy(&s_gb1.data[5], &s_gb2.data[3], 29);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_gb1.data[5])), ret);
    for (0..29) |i| {
        try std.testing.expectEqual(s_gb2.data[3 + i], s_gb1.data[5 + i]);
    }
    try assertCanaries(&s_gb1);
    try assertCanaries(&s_gb2);
}

// MC/DC:
// Decision 1: ((dst == src) || (n == 0U))
// Decision 2: ((uintptr_t)d < (uintptr_t)s)
test "memmove overlap" {
    bufInit(&s_gb1);

    for (0..64) |i| {
        s_gb1.data[i] = @truncate(i + 1);
    }

    // Forward overlap: dst < src (dst = data, src = data + 4, len = 16)
    _ = c.ra8_memmove(&s_gb1.data[0], &s_gb1.data[4], 16);
    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, @truncate(i + 5)), s_gb1.data[i]);
    }

    // Reset pattern
    for (0..64) |i| {
        s_gb1.data[i] = @truncate(i + 1);
    }

    // Backward overlap: dst > src (dst = data + 4, src = data, len = 16)
    _ = c.ra8_memmove(&s_gb1.data[4], &s_gb1.data[0], 16);
    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, @truncate(i + 1)), s_gb1.data[4 + i]);
    }

    // Identical pointers
    const ret = c.ra8_memmove(&s_gb1.data[10], &s_gb1.data[10], 20);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_gb1.data[10])), ret);
    try assertCanaries(&s_gb1);
}

// MC/DC: Decision: if (p1[i] != p2[i])
test "memcmp semantics" {
    bufInit(&s_gb1);
    bufInit(&s_gb2);

    try std.testing.expectEqual(@as(c_int, 0), c.ra8_memcmp(&s_gb1.data, &s_gb2.data, 0));
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_memcmp(&s_gb1.data, &s_gb2.data, 32));

    // Difference at first byte
    s_gb1.data[0] = 0x05;
    s_gb2.data[0] = 0x02;
    try std.testing.expect(c.ra8_memcmp(&s_gb1.data, &s_gb2.data, 10) > 0);
    try std.testing.expect(c.ra8_memcmp(&s_gb2.data, &s_gb1.data, 10) < 0);

    // CRITICAL: Unsigned char comparison semantics. 0x80 (128) vs 0x01 (1)
    s_gb1.data[0] = 0x80;
    s_gb2.data[0] = 0x01;
    try std.testing.expect(c.ra8_memcmp(&s_gb1.data, &s_gb2.data, 1) > 0);
    try std.testing.expect(c.ra8_memcmp(&s_gb2.data, &s_gb1.data, 1) < 0);

    // Equal prefix, difference past n
    s_gb1.data[0] = 0x10;
    s_gb2.data[0] = 0x10;
    s_gb1.data[5] = 0x20;
    s_gb2.data[5] = 0x99;
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_memcmp(&s_gb1.data, &s_gb2.data, 5));
}

// MC/DC: Decision: if (p[i] == target)
test "memchr" {
    bufInit(&s_gb1);
    s_gb1.data[10] = 0x42;
    s_gb1.data[20] = 0x80;

    try std.testing.expectEqual(@as(?*anyopaque, null), c.ra8_memchr(&s_gb1.data, 0x42, 0));
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_gb1.data[10])), c.ra8_memchr(&s_gb1.data, 0x42, 15));
    try std.testing.expectEqual(@as(?*anyopaque, null), c.ra8_memchr(&s_gb1.data, 0x42, 10));
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&s_gb1.data[20])), c.ra8_memchr(&s_gb1.data, 0x80, 25));
    try std.testing.expectEqual(@as(?*anyopaque, null), c.ra8_memchr(&s_gb1.data, 0x99, 30));
}

// MC/DC: Decision: while ((len < maxlen) && (s[len] != '\0'))
test "strlen and strnlen" {
    try std.testing.expectEqual(@as(usize, 0), c.ra8_strlen(""));
    try std.testing.expectEqual(@as(usize, 5), c.ra8_strlen("hello"));
    try std.testing.expectEqual(@as(usize, 1), c.ra8_strlen("A"));

    try std.testing.expectEqual(@as(usize, 0), c.ra8_strnlen("", 10));
    try std.testing.expectEqual(@as(usize, 0), c.ra8_strnlen("hello", 0));
    try std.testing.expectEqual(@as(usize, 3), c.ra8_strnlen("hello", 3));
    try std.testing.expectEqual(@as(usize, 5), c.ra8_strnlen("hello", 5));
    try std.testing.expectEqual(@as(usize, 5), c.ra8_strnlen("hello", 10));
}

// MC/DC: Decision: while ((*p1 != 0U) && (*p1 == *p2))
test "strcmp and strncmp" {
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_strcmp("", ""));
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_strcmp("abc", "abc"));
    try std.testing.expect(c.ra8_strcmp("abc", "abd") < 0);
    try std.testing.expect(c.ra8_strcmp("abd", "abc") > 0);
    try std.testing.expect(c.ra8_strcmp("a", "") > 0);
    try std.testing.expect(c.ra8_strcmp("", "a") < 0);

    // strncmp bounds
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_strncmp("abcX", "abcY", 3));
    try std.testing.expect(c.ra8_strncmp("abcX", "abcY", 4) < 0);
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_strncmp("anything", "different", 0));
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_strncmp("short", "short", 10));
}

// MC/DC: (no compound decisions under test -- linear character search)
test "strchr and strrchr" {
    const str: [:0]const u8 = "ab.cd.ef";
    const ptr: [*c]const u8 = str.ptr;

    try std.testing.expectEqual(@as([*c]u8, @constCast(&ptr[2])), c.ra8_strchr(ptr, '.'));
    try std.testing.expectEqual(@as([*c]u8, @constCast(&ptr[5])), c.ra8_strrchr(ptr, '.'));

    // Search for null terminator
    try std.testing.expectEqual(@as([*c]u8, @constCast(&ptr[8])), c.ra8_strchr(ptr, 0));
    try std.testing.expectEqual(@as([*c]u8, @constCast(&ptr[8])), c.ra8_strrchr(ptr, 0));

    // Not found
    try std.testing.expectEqual(@as([*c]u8, null), c.ra8_strchr(ptr, 'z'));
    try std.testing.expectEqual(@as([*c]u8, null), c.ra8_strrchr(ptr, 'z'));
}

// MC/DC:
// Decision: while ((haystack[i+j] != '\0') && (needle[j] != '\0') && (haystack[i+j] == needle[j]))
test "strstr" {
    const h: [:0]const u8 = "abracadabra";
    const ptr: [*c]const u8 = h.ptr;

    // Empty needle
    try std.testing.expectEqual(@as([*c]u8, @constCast(ptr)), c.ra8_strstr(ptr, ""));

    // Match at start
    try std.testing.expectEqual(@as([*c]u8, @constCast(ptr)), c.ra8_strstr(ptr, "abra"));

    // Match in middle
    try std.testing.expectEqual(@as([*c]u8, @constCast(&ptr[4])), c.ra8_strstr(ptr, "cada"));

    // Match at end
    try std.testing.expectEqual(@as([*c]u8, @constCast(&ptr[6])), c.ra8_strstr(ptr, "dabra"));

    // Not found
    try std.testing.expectEqual(@as([*c]u8, null), c.ra8_strstr(ptr, "xyz"));
    try std.testing.expectEqual(@as([*c]u8, null), c.ra8_strstr("short", "longer_than_haystack"));
}

// MC/DC: (no compound decisions under test -- sequential character copy)
test "strcpy and strncpy" {
    var dst: [32]u8 = undefined;
    _ = c.ra8_memset(&dst, 0x55, dst.len);

    var ret = c.ra8_strcpy(&dst, "hello");
    try std.testing.expectEqual(@as([*c]u8, &dst), ret);
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_strcmp(&dst, "hello"));

    _ = c.ra8_memset(&dst, 0x55, dst.len);
    ret = c.ra8_strncpy(&dst, "world", 8);
    try std.testing.expectEqual(@as([*c]u8, &dst), ret);
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_strcmp(&dst, "world"));
    try std.testing.expectEqual(@as(u8, 0), dst[5]);
    try std.testing.expectEqual(@as(u8, 0), dst[6]);
    try std.testing.expectEqual(@as(u8, 0), dst[7]);
    try std.testing.expectEqual(@as(u8, 0x55), dst[8]);
}

// MC/DC: (no compound decisions under test -- sign conditional)
test "abs" {
    try std.testing.expectEqual(@as(c_int, 0), c.ra8_abs(0));
    try std.testing.expectEqual(@as(c_int, 42), c.ra8_abs(42));
    try std.testing.expectEqual(@as(c_int, 42), c.ra8_abs(-42));
}
