//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig host-side tests for the thin `tools/rabook_imagepack` CLI wrapper and
//! the build-graph/ABI contract tying it to `libs/fw_fmt`.

const std = @import("std");

fn readPackageOrRepoFile(
    allocator: std.mem.Allocator,
    pkg_rel: []const u8,
    repo_rel: []const u8,
) ![]u8 {
    const dir = std.Io.Dir.cwd();
    return dir.readFileAlloc(std.testing.io, pkg_rel, allocator, .limited(1024 * 1024)) catch
        try dir.readFileAlloc(std.testing.io, repo_rel, allocator, .limited(1024 * 1024));
}

test "ABI modules declare portable IO and streaming engine signatures" {
    const allocator = std.testing.allocator;
    const fmt_abi_zig = try readPackageOrRepoFile(allocator, "src/fmt_abi.zig", "tools/rabook_imagepack/src/fmt_abi.zig");
    defer allocator.free(fmt_abi_zig);
    const fw_fmt_abi_zig = try readPackageOrRepoFile(allocator, "../../libs/fw_fmt/src/fw_fmt_abi.zig", "libs/fw_fmt/src/fw_fmt_abi.zig");
    defer allocator.free(fw_fmt_abi_zig);

    try std.testing.expect(std.mem.indexOf(u8, fmt_abi_zig, "fw_fmt_source_t") != null);
    try std.testing.expect(std.mem.indexOf(u8, fmt_abi_zig, "fw_fmt_sink_t") != null);
    try std.testing.expect(std.mem.indexOf(u8, fmt_abi_zig, "fw_fmt_spool_t") != null);
    try std.testing.expect(std.mem.indexOf(u8, fmt_abi_zig, "fw_fmt_transaction_t") != null);
    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "fw_fmt_jof_inspect_stream") != null);
    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "fw_fmt_rabook_inspect_stream") != null);
    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "fw_fmt_jof_convert_requirements") != null);
    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "fw_fmt_jof_convert_stream") != null);
    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "fw_fmt_jof_verify_requirements") != null);
    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "fw_fmt_jof_verify_stream") != null);
}

test "tool sources remain a thin POSIX CLI adapter without engine duplication" {
    const allocator = std.testing.allocator;
    const cli_main_zig = try readPackageOrRepoFile(allocator, "src/main.zig", "tools/rabook_imagepack/src/main.zig");
    defer allocator.free(cli_main_zig);
    const portable_main_zig = try readPackageOrRepoFile(allocator, "src/ra8_fmt_portable_main.zig", "tools/rabook_imagepack/src/ra8_fmt_portable_main.zig");
    defer allocator.free(portable_main_zig);

    try std.testing.expect(std.mem.indexOf(u8, cli_main_zig, "ra8_fmt_portable_main") != null);
    try std.testing.expect(std.mem.indexOf(u8, portable_main_zig, "fmt_abi") != null);
    try std.testing.expect(std.mem.indexOf(u8, cli_main_zig, "jof_produce") == null);
    try std.testing.expect(std.mem.indexOf(u8, portable_main_zig, "jof_produce") == null);
}

test "production surface gate enforces non-vacuity and forbids heap/stdio APIs" {
    const allocator = std.testing.allocator;
    const production_surface_sh = try readPackageOrRepoFile(allocator, "tests/check_production_surface.sh", "tools/rabook_imagepack/tests/check_production_surface.sh");
    defer allocator.free(production_surface_sh);

    try std.testing.expect(std.mem.indexOf(u8, production_surface_sh, "scanned=$(find") != null);
    try std.testing.expect(std.mem.indexOf(u8, production_surface_sh, "malloc|calloc|realloc|free") != null);
    try std.testing.expect(std.mem.indexOf(u8, production_surface_sh, "fopen|fdopen|freopen|fclose") != null);
    try std.testing.expect(std.mem.indexOf(u8, production_surface_sh, "nm -u") != null);
}

test "CLI command subcommands cover inspect, convert, and verify paths" {
    const allocator = std.testing.allocator;
    const portable_main_zig = try readPackageOrRepoFile(allocator, "src/ra8_fmt_portable_main.zig", "tools/rabook_imagepack/src/ra8_fmt_portable_main.zig");
    defer allocator.free(portable_main_zig);
    const portable_convert_zig = try readPackageOrRepoFile(allocator, "src/ra8_fmt_portable_convert.zig", "tools/rabook_imagepack/src/ra8_fmt_portable_convert.zig");
    defer allocator.free(portable_convert_zig);
    const portable_verify_zig = try readPackageOrRepoFile(allocator, "src/ra8_fmt_portable_verify.zig", "tools/rabook_imagepack/src/ra8_fmt_portable_verify.zig");
    defer allocator.free(portable_verify_zig);

    try std.testing.expect(std.mem.indexOf(u8, portable_main_zig, "\"inspect\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, portable_convert_zig, "\"convert\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, portable_verify_zig, "\"verify\"") != null);
}

test "CLI adapter avoids forbidden allocator and FILE tokens" {
    const allocator = std.testing.allocator;
    const cli_main_zig = try readPackageOrRepoFile(allocator, "src/main.zig", "tools/rabook_imagepack/src/main.zig");
    defer allocator.free(cli_main_zig);
    const portable_main_zig = try readPackageOrRepoFile(allocator, "src/ra8_fmt_portable_main.zig", "tools/rabook_imagepack/src/ra8_fmt_portable_main.zig");
    defer allocator.free(portable_main_zig);
    const portable_convert_zig = try readPackageOrRepoFile(allocator, "src/ra8_fmt_portable_convert.zig", "tools/rabook_imagepack/src/ra8_fmt_portable_convert.zig");
    defer allocator.free(portable_convert_zig);
    const portable_verify_zig = try readPackageOrRepoFile(allocator, "src/ra8_fmt_portable_verify.zig", "tools/rabook_imagepack/src/ra8_fmt_portable_verify.zig");
    defer allocator.free(portable_verify_zig);

    const sources = [_][]const u8{ cli_main_zig, portable_main_zig, portable_convert_zig, portable_verify_zig };
    const forbidden = [_][]const u8{ "malloc(", "calloc(", "realloc(", "fopen(", "fprintf(" };
    for (sources) |src| {
        for (forbidden) |token| {
            try std.testing.expect(std.mem.indexOf(u8, src, token) == null);
        }
    }
}

test "fw_fmt ABI exports use callconv(.c)" {
    const allocator = std.testing.allocator;
    const fw_fmt_abi_zig = try readPackageOrRepoFile(allocator, "../../libs/fw_fmt/src/fw_fmt_abi.zig", "libs/fw_fmt/src/fw_fmt_abi.zig");
    defer allocator.free(fw_fmt_abi_zig);

    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "pub export fn fw_fmt_jof_inspect_stream") != null);
    try std.testing.expect(std.mem.indexOf(u8, fw_fmt_abi_zig, "callconv(.c)") != null);
}
