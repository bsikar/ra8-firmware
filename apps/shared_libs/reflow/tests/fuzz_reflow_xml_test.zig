// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fuzz harness for the bounded EPUB XML consumers (`fuzz_reflow_xml.c` port).
//!
//! Exercises `priv_epub_xml_parse_opf`, `priv_epub_xml_parse_ncx`, and
//! `priv_epub_xml_parse_nav` directly on untrusted byte slices so malformed XML
//! is rejected cleanly without crashes or out-of-bounds reads.

const std = @import("std");
const c = @import("c");

const k_reflow_xml_u_20: u5 = 20;

var s_book: c.epub_book_t = std.mem.zeroes(c.epub_book_t);

fn fuzzReflowXml(_: void, smith: *std.testing.Smith) !void {
    var buf: [4096]u8 = @splat(0);
    const n = smith.slice(&buf);
    const data = buf[0..n];

    if (data.len == 0 or data.len > (@as(usize, 1) << k_reflow_xml_u_20)) {
        return;
    }

    // Each parser is independent: reset the book between passes so every entry
    // point sees the same input from a clean state.
    s_book = std.mem.zeroes(c.epub_book_t);
    _ = c.priv_epub_xml_parse_opf(data.ptr, data.len, &s_book);

    s_book = std.mem.zeroes(c.epub_book_t);
    _ = c.priv_epub_xml_parse_ncx(data.ptr, data.len, &s_book);

    s_book = std.mem.zeroes(c.epub_book_t);
    _ = c.priv_epub_xml_parse_nav(data.ptr, data.len, &s_book);
}

test "fuzz reflow xml consumers" {
    try std.testing.fuzz({}, fuzzReflowXml, .{});
}
