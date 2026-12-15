//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Parity assertions holding Zig's vendored-SOUP model against `cmake/` and
//! `apps/shared_libs/third_party/` (RA8FW-1478).

const std = @import("std");
const graph = @import("build_graph");
const soup = graph.vendored_soup;
const arm = graph.vendored_arm;
const cross_sources = graph.cross_sources;

fn hasStr(list: []const []const u8, needle: []const u8) bool {
    for (list) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

test "vendored stb, miniz, and xz flag sets preserve SOUP isolate defines" {
    try std.testing.expect(soup.soup_wno_common.len > 0);
    try std.testing.expect(soup.soup_wno_c.len > 0);
    try std.testing.expect(hasStr(arm.definesForLibraries(&.{"fw_epub"}), "-DMINIZ_NO_STDIO"));
    try std.testing.expect(!hasStr(arm.definesForLibraries(&.{"fw_epub"}), "-DMINIZ_NO_ARCHIVE_APIS"));
    try std.testing.expect(hasStr(arm.definesForLibraries(&.{"miniz"}), "-DMINIZ_NO_ARCHIVE_APIS"));
    try std.testing.expect(arm.needsMathLib(&.{"fw_reflow"}));
    try std.testing.expect(!arm.needsMathLib(&.{"fw_webp"}));
}

test "universal shared_libs include directories are populated" {
    try std.testing.expect(cross_sources.cross_include_dirs.len > 0);
}

test "per-TU ARM SOUP flags isolate vendored parsers from first-party sources" {
    try std.testing.expectEqual(@as(usize, 0), arm.compileOptionsFor("apps/board/stand_alone/ereader/src/main.zig").len);
    try std.testing.expectEqual(@as(usize, 0), arm.compileOptionsFor("apps/shared_libs/fw_reflow/src/reflow_render.zig").len);
}
