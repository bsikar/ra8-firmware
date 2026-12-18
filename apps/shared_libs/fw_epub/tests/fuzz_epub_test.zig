//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fuzz test for `epub_open()` (`fuzz_epub.c`).

const std = @import("std");
const c = @import("epub_test_compat");

const k_fuzz_input_cap_mib: usize = 1;
const k_cap: usize = k_fuzz_input_cap_mib * 1024 * 1024;

var s_input: [k_cap]u8 = undefined;
var s_book: c.epub_book_t = undefined;

fn fuzzOne(_: void, smith: *std.testing.Smith) !void {
    const size: usize = smith.slice(&s_input);
    if (size == 0 or size > k_cap) return;
    var media: c.epub_mem_media_t = .{
        .data = &s_input,
        .size = size,
    };
    s_book = std.mem.zeroes(c.epub_book_t);
    const e = c.epub_open(&media, "fuzz.epub", &s_book);
    if (e == c.k_ra8_ok) {
        _ = c.epub_close(&s_book);
    }
}

test "fuzz epub_open" {
    try std.testing.fuzz({}, fuzzOne, .{});
}
