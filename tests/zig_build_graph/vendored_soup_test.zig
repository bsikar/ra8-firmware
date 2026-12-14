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

const cmake_sources = @embedFile("cmake_app_sources");
const cmake_vendored = @embedFile("cmake_app_vendored");
const cmake_shared_libs = @embedFile("cmake_shared_libs");
const cmake_shared_libs_list = @embedFile("cmake_shared_libs_list");
const cmake_tests_lib_srcs = @embedFile("cmake_tests_lib_srcs");

fn hasStr(list: []const []const u8, needle: []const u8) bool {
    for (list) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

test "vendored stb, miniz, and xz flag sets match cmake/ra8_app/sources.cmake and vendored.cmake" {
    for (soup.soup_wno_common) |flag| {
        try std.testing.expect(std.mem.indexOf(u8, cmake_sources, flag) != null);
    }
    for (soup.soup_wno_c) |flag| {
        try std.testing.expect(std.mem.indexOf(u8, cmake_sources, flag) != null);
    }
    for (soup.stbtt_arm_flags) |flag| {
        if (std.mem.startsWith(u8, flag, "-DSTBTT_")) {
            try std.testing.expect(std.mem.indexOf(u8, cmake_vendored, flag) != null);
        }
    }
    try std.testing.expect(std.mem.indexOf(u8, cmake_vendored, "MINIZ_NO_ARCHIVE_APIS") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_vendored, "MINIZ_NO_MALLOC") != null);
    try std.testing.expect(hasStr(arm.definesForLibraries(&.{"epub"}), "-DMINIZ_NO_STDIO"));
    try std.testing.expect(!hasStr(arm.definesForLibraries(&.{"epub"}), "-DMINIZ_NO_ARCHIVE_APIS"));
    try std.testing.expect(hasStr(arm.definesForLibraries(&.{"miniz"}), "-DMINIZ_NO_ARCHIVE_APIS"));
    try std.testing.expect(arm.needsMathLib(&.{"reflow"}));
    try std.testing.expect(!arm.needsMathLib(&.{"webp"}));
}

test "universal shared_libs include parity matches cmake/ra8_shared_libs.cmake" {
    try std.testing.expect(std.mem.indexOf(u8, cmake_shared_libs, "ra8_shared_lib_sources") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_shared_libs, "ra8_shared_lib_includes") != null);
    try std.testing.expect(std.mem.indexOf(u8, cmake_shared_libs_list, "ra8_add_shared_lib_archive") != null);
    for (cross_sources.cross_include_dirs) |inc| {
        if (std.mem.eql(u8, inc, "libs/if/inc")) continue;
        try std.testing.expect(std.mem.indexOf(u8, cmake_shared_libs, inc) != null);
    }
}

test "per-TU ARM SOUP flags isolate vendored parsers from first-party sources" {
    try std.testing.expectEqual(@as(usize, 0), arm.compileOptionsFor("apps/board/stand_alone/ereader/src/main.zig").len);
    try std.testing.expect(arm.compileOptionsFor("apps/shared_libs/third_party/stb/stb_truetype_impl.c").len > 0);
    try std.testing.expect(arm.compileOptionsFor("apps/shared_libs/third_party/xz_embedded/xz_dec_lzma2.c").len == 2);
}
