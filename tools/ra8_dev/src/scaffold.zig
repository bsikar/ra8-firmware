//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/dev/scaffold.py: generate policy-compliant repository
//! project skeletons for `app`, `host`, `lib`, `example`, and `shared_lib`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

const generated_file_count: usize = 18;
pub const scaffold_types = [_][]const u8{ "app", "host", "lib", "example", "shared_lib" };

pub fn isValidProjectName(value: []const u8) bool {
    if (value.len == 0) return false;
    if (value[0] < 'a' or value[0] > 'z') return false;
    for (value[1..]) |c| {
        const ok = (c >= 'a' and c <= 'z') or (c >= '0' and c <= '9') or c == '_';
        if (!ok) return false;
    }
    return true;
}

fn formatHeader(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file inc/{s}.h
        \\ * @brief {s}
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ */
        \\
        \\#pragma once
        \\
        \\/**
        \\ * @brief Initialize {s} state.
        \\ * @pre Call once before using this library.
        \\ * @post The library is ready for use.
        \\ * @since 0.1.0
        \\ */
        \\void {s}_init(void);
        \\
    , .{ name, desc, name, name });
}

fn formatLibSrc(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file src/{s}.c
        \\ * @brief {s}
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ */
        \\
        \\#include "{s}.h"
        \\
        \\void {s}_init(void) {{
        \\  /* The initial scaffold owns no process-wide state. */
        \\}}
        \\
    , .{ name, desc, name, name });
}

fn formatSharedCmake(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\# SPDX-License-Identifier: MIT
        \\# Copyright (c) 2026 Brighton Sikarskie
        \\cmake_minimum_required(VERSION 3.20)
        \\project({s} C)
        \\
        \\set(CMAKE_C_STANDARD 23)
        \\set(CMAKE_C_STANDARD_REQUIRED ON)
        \\
        \\add_library({s} STATIC src/{s}.c)
        \\target_include_directories({s} PUBLIC inc PRIVATE src)
        \\target_compile_options({s} PRIVATE -Wall -Wextra -Werror)
        \\
    , .{ name, name, name, name, name });
}

fn formatHostCmake(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\# SPDX-License-Identifier: MIT
        \\# Copyright (c) 2026 Brighton Sikarskie
        \\cmake_minimum_required(VERSION 3.20)
        \\project({s} C)
        \\
        \\set(CMAKE_C_STANDARD 23)
        \\set(CMAKE_C_STANDARD_REQUIRED ON)
        \\
        \\add_executable(
        \\  {s}
        \\  src/main.c
        \\  src/{s}.c
        \\)
        \\
        \\target_include_directories(
        \\  {s} PRIVATE inc
        \\)
        \\target_compile_options({s} PRIVATE -Wall -Wextra -Werror)
        \\
        \\# Unit Tests
        \\enable_testing()
        \\add_executable(test_{s} tests/src/test_{s}.c src/{s}.c)
        \\target_include_directories(test_{s} PRIVATE inc)
        \\target_compile_definitions(test_{s} PRIVATE RA8_OFF_TARGET TEST_MODE)
        \\target_compile_options(test_{s} PRIVATE -Wall -Wextra -Werror)
        \\add_test(NAME test_{s} COMMAND test_{s})
        \\
    , .{ name, name, name, name, name, name, name, name, name, name, name, name, name });
}

fn formatHostMain(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file src/main.c
        \\ * @brief {s}
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ */
        \\
        \\#include <stdio.h>
        \\
        \\#include "{s}.h"
        \\
        \\int main(int argc, char** argv) {{
        \\  (void)argc;
        \\  (void)argv;
        \\  {s}_init();
        \\  printf("Hello from {s}!\n");
        \\  return 0;
        \\}}
        \\
    , .{ desc, name, name, name });
}

fn formatHostTest(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file tests/src/test_{s}.c
        \\ * @brief Unit tests for {s}
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ */
        \\
        \\#include <stdio.h>
        \\
        \\#include "{s}.h"
        \\
        \\int main(void) {{
        \\  {s}_init();
        \\  printf("Running tests for {s}...\n");
        \\  printf("All tests passed!\n");
        \\  return 0;
        \\}}
        \\
    , .{ name, name, name, name, name });
}

fn formatFwCmake(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\# SPDX-License-Identifier: MIT
        \\# Copyright (c) 2026 Brighton Sikarskie
        \\cmake_minimum_required(VERSION 3.20)
        \\
        \\get_directory_property(_ra8_has_parent PARENT_DIRECTORY)
        \\if(NOT _ra8_has_parent)
        \\  project({s} LANGUAGES C ASM)
        \\endif()
        \\
        \\set(_d "${{CMAKE_CURRENT_SOURCE_DIR}}")
        \\while(NOT EXISTS "${{_d}}/cmake/ra8_add_app.cmake" AND NOT "${{_d}}" STREQUAL "/")
        \\  get_filename_component(_d "${{_d}}" DIRECTORY)
        \\endwhile()
        \\include("${{_d}}/cmake/ra8_add_app.cmake")
        \\
        \\ra8_add_app(
        \\  NAME {s}
        \\  STACK_BYTES 2200
        \\  DESCRIPTION "{s}"
        \\  # LIBS my_lib
        \\)
        \\
    , .{ name, name, desc });
}

fn formatFwMain(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\/**
        \\ * @file src/main.c
        \\ * @brief {s}
        \\ *
        \\ * @copyright Copyright (c) 2026 Brighton Sikarskie
        \\ * SPDX-License-Identifier: MIT
        \\ */
        \\
        \\#include <stdint.h>
        \\
        \\#include "{s}.h"
        \\#include "ra8_boot_entry.h"
        \\#include "ra8_log.h"
        \\
        \\void main(void) {{
        \\  {s}_init();
        \\  ra8_log_info("APP", "Hello from {s}!");
        \\
        \\  while (1) {{
        \\    /* Application work belongs here. */
        \\  }}
        \\}}
        \\
    , .{ desc, name, name, name });
}

fn maybeClangFormat(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, path: []const u8, content: []const u8) ![]const u8 {
    if (!std.mem.endsWith(u8, path, ".c") and !std.mem.endsWith(u8, path, ".h")) {
        return content;
    }
    const style_arg = try std.fmt.allocPrint(alloc, "--style=file:{s}/.clang-format", .{repo_root});
    const assume_arg = try std.fmt.allocPrint(alloc, "--assume-filename={s}", .{path});
    if (!fs_util.fileExists(io, try std.fs.path.join(alloc, &.{ repo_root, ".clang-format" }))) {
        return content;
    }
    var child = std.process.spawn(io, .{
        .argv = &.{ "clang-format", style_arg, assume_arg },
        .stdin = .pipe,
        .stdout = .pipe,
        .stderr = .ignore,
    }) catch return content;
    if (child.stdin) |*sin| {
        sin.writeStreamingAll(io, content) catch {};
        sin.close(io);
        child.stdin = null;
    }
    var out_buf: [64 * 1024]u8 = undefined;
    var r = child.stdout.?.reader(io, &out_buf);
    const formatted = r.interface.allocRemaining(alloc, .limited(1024 * 1024)) catch return content;
    const term = child.wait(io) catch return content;
    if (term == .exited and term.exited == 0 and formatted.len > 0) return formatted;
    return content;
}

fn createFile(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    path: []const u8,
    content: []const u8,
    stdout: *std.Io.Writer,
) !void {
    if (fs_util.fileExists(io, path)) {
        try stdout.print("Skipped: {s} (already exists)\n", .{path});
        return;
    }
    const trimmed = std.mem.trimStart(u8, content, " \t\r\n");
    const final_bytes = try maybeClangFormat(alloc, io, repo_root, path, trimmed);
    try fs_util.writeFile(io, path, final_bytes);
    try stdout.print("Created: {s}\n", .{path});
}

pub fn scaffoldProject(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    target_root: []const u8,
    project_type: []const u8,
    name: []const u8,
    stdout: *std.Io.Writer,
) !void {
    if (std.mem.eql(u8, project_type, "lib")) {
        const lib_dir = try std.fs.path.join(alloc, &.{ target_root, "libs", name });
        const desc = try std.fmt.allocPrint(alloc, "Library: {s}", .{name});
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ lib_dir, "inc", try std.fmt.allocPrint(alloc, "{s}.h", .{name}) }), try formatHeader(alloc, name, desc), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ lib_dir, "src", try std.fmt.allocPrint(alloc, "{s}.c", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try stdout.print("\nLibrary {s} scaffolded! You can now depend on it using LIBS {s} in an app's CMakeLists.txt.\n", .{ name, name });
    } else if (std.mem.eql(u8, project_type, "shared_lib")) {
        const dir = try std.fs.path.join(alloc, &.{ target_root, "apps/shared_libs", name });
        const desc = try std.fmt.allocPrint(alloc, "Shared Library: {s}", .{name});
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "CMakeLists.txt" }), try formatSharedCmake(alloc, name), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "src", try std.fmt.allocPrint(alloc, "{s}.c", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "inc", try std.fmt.allocPrint(alloc, "{s}.h", .{name}) }), try formatHeader(alloc, name, desc), stdout);
        try stdout.print("\nProject {s} scaffolded at {s}!\n", .{ name, dir });
    } else if (std.mem.eql(u8, project_type, "host")) {
        const dir = try std.fs.path.join(alloc, &.{ target_root, "apps/host", name });
        const desc = try std.fmt.allocPrint(alloc, "macOS Host App: {s}", .{name});
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "CMakeLists.txt" }), try formatHostCmake(alloc, name), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "src/main.c" }), try formatHostMain(alloc, name, desc), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "src", try std.fmt.allocPrint(alloc, "{s}.c", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "tests/src", try std.fmt.allocPrint(alloc, "test_{s}.c", .{name}) }), try formatHostTest(alloc, name), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "inc", try std.fmt.allocPrint(alloc, "{s}.h", .{name}) }), try formatHeader(alloc, name, desc), stdout);
        try stdout.print("\nProject {s} scaffolded at {s}!\n", .{ name, dir });
    } else {
        const is_ex = std.mem.eql(u8, project_type, "example");
        const dir = if (is_ex)
            try std.fs.path.join(alloc, &.{ target_root, "examples/ek_ra8d2/hw_pending", name })
        else
            try std.fs.path.join(alloc, &.{ target_root, "apps/board/stand_alone", name });
        const desc = if (is_ex)
            try std.fmt.allocPrint(alloc, "Example: {s}", .{name})
        else
            try std.fmt.allocPrint(alloc, "Standalone App: {s}", .{name});
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "CMakeLists.txt" }), try formatFwCmake(alloc, name, desc), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "src/main.c" }), try formatFwMain(alloc, name, desc), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "src", try std.fmt.allocPrint(alloc, "{s}.c", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try createFile(alloc, io, repo_root, try std.fs.path.join(alloc, &.{ dir, "inc", try std.fmt.allocPrint(alloc, "{s}.h", .{name}) }), try formatHeader(alloc, name, desc), stdout);
        try stdout.print("\nProject {s} scaffolded at {s}!\n", .{ name, dir });
    }
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--selftest")) {
            return try runSelftest(alloc, io, repo_root, stdout, stderr);
        }
    }
    if (args.len < 2) {
        try stderr.writeAll("usage: ra8_dev scaffold <app|host|lib|example|shared_lib> <name>\n");
        try stderr.flush();
        return 2;
    }
    const kind = args[0];
    const name = args[1];
    var valid_kind = false;
    for (scaffold_types) |t| {
        if (std.mem.eql(u8, t, kind)) {
            valid_kind = true;
            break;
        }
    }
    if (!valid_kind) {
        try stderr.print("error: unknown scaffold type '{s}'\n", .{kind});
        try stderr.flush();
        return 2;
    }
    if (!isValidProjectName(name)) {
        try stderr.print("error: invalid project name '{s}' (must match [a-z][a-z0-9_]*)\n", .{name});
        try stderr.flush();
        return 2;
    }
    try scaffoldProject(alloc, io, repo_root, repo_root, kind, name, stdout);
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const good = [_][]const u8{ "reader", "ra8_demo", "app2" };
    const bad = [_][]const u8{ "", "../escape", "two-words", "Upper", "2fast", "name/path", "space name" };
    for (good) |g| {
        if (!isValidProjectName(g)) {
            try stderr.print("FAIL valid name rejected: {s}\n", .{g});
            try stderr.flush();
            return 1;
        }
    }
    for (bad) |b| {
        if (isValidProjectName(b)) {
            try stderr.print("FAIL unsafe name accepted: {s}\n", .{b});
            try stderr.flush();
            return 1;
        }
    }

    const tmp_base = "/tmp/ra8-dev-scaffold-selftest";
    _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};
    defer _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};

    var sink_buf: [1024]u8 = undefined;
    var sink = std.Io.Writer.Discarding.init(&sink_buf);
    for (scaffold_types) |kind| {
        const pname = try std.fmt.allocPrint(alloc, "probe_{s}", .{kind});
        try scaffoldProject(alloc, io, repo_root, tmp_base, kind, pname, &sink.writer);
    }
    var files: std.ArrayList([]const u8) = .empty;
    try fs_util.collectFilesRecursive(alloc, io, tmp_base, &.{}, &files);
    if (files.items.len != generated_file_count) {
        try stderr.print("FAIL scaffold count: {d} != {d}\n", .{ files.items.len, generated_file_count });
        try stderr.flush();
        return 1;
    }
    try stdout.print("ra8_dev scaffold --selftest: PASS (3 valid names, 7 unsafe names, {d} generated files)\n", .{files.items.len});
    try stdout.flush();
    return 0;
}
