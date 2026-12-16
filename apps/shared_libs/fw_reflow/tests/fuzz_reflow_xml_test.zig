// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fuzz harness for the bounded EPUB XML consumers (`fuzz_reflow_xml.c` port).
//!
//! Exercises `priv_epub_xml_parse_opf`, `priv_epub_xml_parse_ncx`, and
//! `priv_epub_xml_parse_nav` directly on untrusted byte slices so malformed XML
//! is rejected cleanly without crashes or out-of-bounds reads.

const std = @import("std");
const fw_epub = @import("fw_epub");

extern fn priv_epub_xml_parse_opf(xml_bytes: ?[*]const u8, xml_len: usize, book: ?*fw_epub.EpubBook) callconv(.c) fw_epub.ra8_err_t;
extern fn priv_epub_xml_parse_ncx(xml_bytes: ?[*]const u8, xml_len: usize, book: ?*fw_epub.EpubBook) callconv(.c) fw_epub.ra8_err_t;
extern fn priv_epub_xml_parse_nav(xml_bytes: ?[*]const u8, xml_len: usize, book: ?*fw_epub.EpubBook) callconv(.c) fw_epub.ra8_err_t;

const k_reflow_xml_u_20: u5 = 20;

var s_book: fw_epub.EpubBook = std.mem.zeroes(fw_epub.EpubBook);

fn fuzzReflowXml(_: void, smith: *std.testing.Smith) !void {
    var buf: [4096]u8 = @splat(0);
    const n = smith.slice(&buf);
    const data = buf[0..n];

    if (data.len == 0 or data.len > (@as(usize, 1) << k_reflow_xml_u_20)) {
        return;
    }

    s_book = std.mem.zeroes(fw_epub.EpubBook);
    _ = priv_epub_xml_parse_opf(data.ptr, data.len, &s_book);

    s_book = std.mem.zeroes(fw_epub.EpubBook);
    _ = priv_epub_xml_parse_ncx(data.ptr, data.len, &s_book);

    s_book = std.mem.zeroes(fw_epub.EpubBook);
    _ = priv_epub_xml_parse_nav(data.ptr, data.len, &s_book);
}

test "fuzz reflow xml consumers" {
    try std.testing.fuzz({}, fuzzReflowXml, .{});
}
