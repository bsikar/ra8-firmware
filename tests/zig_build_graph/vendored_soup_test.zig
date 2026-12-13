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

const cmake_webp = @embedFile("cmake_webp_vendor");
const zig_webp_build = @embedFile("zig_webp_build");
const cmake_sources = @embedFile("cmake_app_sources");
const cmake_vendored = @embedFile("cmake_app_vendored");
const cmake_shared_libs = @embedFile("cmake_shared_libs");
const cmake_shared_libs_list = @embedFile("cmake_shared_libs_list");
const cmake_litehtml = @embedFile("cmake_litehtml");
const cmake_gumbo = @embedFile("cmake_gumbo");
const cmake_tests_lib_srcs = @embedFile("cmake_tests_lib_srcs");

fn hasStr(list: []const []const u8, needle: []const u8) bool {
    for (list) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

test "vendored libwebp TU list and SOUP flags match cmake/ra8_webp_vendor.cmake and webp/build.zig" {
    try std.testing.expectEqual(@as(usize, 63), soup.webp_vendor_sources.len);
    try std.testing.expect(std.mem.indexOf(u8, cmake_webp, "${_root}/src/*.c") != null);
    for (soup.webp_vendor_sources) |rel| {
        try std.testing.expect(std.mem.indexOf(u8, zig_webp_build, rel) != null);
    }
    for (soup.webp_arm_gnu_flags) |flag| {
        try std.testing.expect(std.mem.indexOf(u8, cmake_webp, flag) != null);
    }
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

test "litehtml and gumbo TU lists and flags match CMakeLists and tests/cmake/library_sources.cmake" {
    try std.testing.expectEqual(@as(usize, 60), soup.litehtml_cpp_sources.len);
    for (soup.litehtml_cpp_sources) |rel| {
        try std.testing.expect(std.mem.indexOf(u8, cmake_litehtml, rel) != null);
    }
    for (soup.litehtml_cxx_flags) |flag| {
        if (std.mem.eql(u8, flag, "-Wno-deprecated-declarations")) {
            try std.testing.expect(std.mem.indexOf(u8, cmake_tests_lib_srcs, flag) != null);
        } else if (!std.mem.eql(u8, flag, "-std=c++17")) {
            try std.testing.expect(std.mem.indexOf(u8, cmake_litehtml, flag) != null);
        }
    }
    try std.testing.expectEqual(@as(usize, 11), soup.gumbo_c_sources.len);
    for (soup.gumbo_c_sources) |rel| {
        try std.testing.expect(std.mem.indexOf(u8, cmake_gumbo, rel) != null);
    }
    try std.testing.expectEqual(@as(usize, 1), soup.gumbo_c_flags.len);
    try std.testing.expect(std.mem.indexOf(u8, cmake_gumbo, "C_STANDARD 99") != null);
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
    try std.testing.expectEqual(@as(usize, 0), arm.compileOptionsFor("apps/board/stand_alone/ereader/src/main.c").len);
    try std.testing.expect(arm.compileOptionsFor("apps/shared_libs/third_party/stb/stb_truetype_impl.c").len > 0);
    try std.testing.expect(arm.compileOptionsFor("apps/shared_libs/third_party/libwebp/src/utils/utils.c").len > 0);
    try std.testing.expect(arm.compileOptionsFor("apps/shared_libs/third_party/xz_embedded/xz_dec_lzma2.c").len == 2);
}
