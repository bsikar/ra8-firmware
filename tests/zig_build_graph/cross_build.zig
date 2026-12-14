//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The cross toolchain this graph drives, and the context each sub-target is
//! handed: the middleware archive, the app-local vendored library, and the
//! Non-Secure image.
//!
//! Extracted from build.zig by the build-type slice, which had to give every one of these a
//! configuration and put the root build file over the 1000-line ceiling
//! scripts/checks/check_file_size.py holds every Zig source to. The coherent
//! piece is this one: WHO the tools are and WHAT global sets each sub-target
//! gets, as opposed to the step wiring that stays in build.zig.
//!
//! Every function here takes the selected configuration's global sets as a
//! parameter rather than reaching for a build-wide value, so what a middleware
//! TU is given at RelWithDebInfo is an ordinary argument and an ordinary test.

const builtin = @import("builtin");
const std = @import("std");

const app_local = @import("app_local.zig");
const arm_flags = @import("arm_flags.zig");
const build_type = @import("build_type.zig");
const device = @import("device.zig");
const middleware = @import("middleware.zig");
const ns_image = @import("ns_image.zig");
const zigcc_toolchain = @import("zigcc_toolchain.zig");
const cross_sources = @import("cross_sources.zig");
const CrossApp = cross_sources.CrossApp;

/// The three cross tools this slice drives.
pub const Tools = struct {
    gcc: []const u8,
    gxx: []const u8 = "",
    objcopy: []const u8,
    size: []const u8,
    /// The archiver, needed only since middleware support: a middleware is handed to the
    /// app as a static archive, and a static link pulls only the members
    /// something references.
    ar: []const u8,
    /// Optional compiler launcher (`ccache`) matching cmake/ccache.cmake.
    compiler_launcher: ?[]const u8 = null,
    zigcc: ?zigcc_toolchain.Config = null,
};

/// Mirrors cmake/ccache.cmake: enable `ccache` when present and enabled, and
/// unconditionally disable it when MC/DC instrumentation (`mcdc`) is active.
pub fn resolveCompilerLauncher(
    ccache_program: ?[]const u8,
    use_ccache: bool,
    mcdc: bool,
) ?[]const u8 {
    if (mcdc or !use_ccache) return null;
    return ccache_program;
}

pub fn findToolsWithToolchain(
    b: *std.Build,
    toolchain: zigcc_toolchain.Toolchain,
    opt_override: zigcc_toolchain.OptOverride,
) ?Tools {
    return findToolsWithOptionsAndToolchain(b, false, false, toolchain, opt_override);
}

pub fn findToolsWithOptionsAndToolchain(
    b: *std.Build,
    use_ccache: bool,
    mcdc: bool,
    toolchain: zigcc_toolchain.Toolchain,
    opt_override: zigcc_toolchain.OptOverride,
) ?Tools {
    if (toolchain == .gcc) return findToolsWithOptions(b, use_ccache, mcdc);
    // -Dtoolchain=zigcc compiles via `zig cc`/`c++`, archives via `zig ar`,
    // links via `zig ld.lld`, and converts/reports via `elf_tool`. If
    // `arm-none-eabi-gcc` happens to be present on PATH it is queried only
    // for optional legacy sysroot/libm paths; freestanding builds require no
    // Arm GNU Toolchain.
    const gcc = findProgram(b, "arm-none-eabi-gcc");
    return .{
        .gcc = gcc orelse "",
        .gxx = "",
        .objcopy = "",
        .size = "",
        .ar = "",
        .compiler_launcher = resolveCompilerLauncher(findProgram(b, "ccache"), use_ccache, mcdc),
        .zigcc = zigcc_toolchain.init(b, gcc, opt_override),
    };
}

pub fn findTools(b: *std.Build) ?Tools {
    return findToolsWithOptions(b, false, false);
}

pub fn findToolsWithOptions(b: *std.Build, use_ccache: bool, mcdc: bool) ?Tools {
    const gcc = findProgram(b, "arm-none-eabi-gcc") orelse return null;
    const gxx = findProgram(b, "arm-none-eabi-g++") orelse return null;
    const objcopy = findProgram(b, "arm-none-eabi-objcopy") orelse return null;
    const size = findProgram(b, "arm-none-eabi-size") orelse return null;
    const ar = findProgram(b, "arm-none-eabi-ar") orelse return null;
    const ccache_prog = if (use_ccache and !mcdc) findProgram(b, "ccache") else null;
    return .{
        .gcc = gcc,
        .gxx = gxx,
        .objcopy = objcopy,
        .size = size,
        .ar = ar,
        .compiler_launcher = resolveCompilerLauncher(ccache_prog, use_ccache, mcdc),
    };
}

pub fn findProgram(b: *std.Build, name: []const u8) ?[]const u8 {
    if (builtin.os.tag != .windows) {
        return b.findProgram(.{ .names = &.{name} });
    }
    return findProgramWindows(b, name);
}

/// Validate and unquote one Windows `PATH` directory entry before passing it
/// to `std.Io.Dir`. Zig 0.17's `std.Build.findProgram` joins raw `PATH`
/// segments and calls `Io.Dir.cwd().access`, whose Windows implementation
/// panics on `0xc0000033 (OBJECT_NAME_INVALID)` when `PATH` contains
/// malformed entries such as concatenated paths with multiple drive colons or
/// quoted segments.
pub fn sanitizeWindowsPathEntry(raw: []const u8) ?[]const u8 {
    const unquoted = if (raw.len >= 2 and raw[0] == '"' and raw[raw.len - 1] == '"')
        raw[1 .. raw.len - 1]
    else
        raw;
    if (unquoted.len == 0 or unquoted.len >= 32767) return null;

    for (unquoted, 0..) |c, i| {
        if (c < 0x20) return null;
        switch (c) {
            '"', '<', '>', '|', '*' => return null,
            '?' => {
                // Allow `?` only at index 2 of a `\\?\` or `//?/` Win32 prefix.
                if (i != 2 or unquoted.len < 4 or
                    !isSlash(unquoted[0]) or !isSlash(unquoted[1]) or !isSlash(unquoted[3]))
                {
                    return null;
                }
            },
            else => {},
        }
    }

    // Reject bare `\\`, `\\?`, and `\\.` prefixes that have no path body.
    if (unquoted.len == 2 and isSlash(unquoted[0]) and isSlash(unquoted[1])) return null;
    if (unquoted.len == 3 and isSlash(unquoted[0]) and isSlash(unquoted[1]) and
        (unquoted[2] == '?' or unquoted[2] == '.'))
    {
        return null;
    }

    const prefix_len: usize = if (unquoted.len >= 4 and isSlash(unquoted[0]) and isSlash(unquoted[1]) and
        (unquoted[2] == '?' or unquoted[2] == '.') and isSlash(unquoted[3]))
        4
    else
        0;
    const rest = unquoted[prefix_len..];

    // Colons are valid only immediately after a single leading drive letter.
    const drive_end: usize = if (prefix_len == 4 and rest.len >= 4 and
        std.ascii.eqlIgnoreCase(rest[0..3], "UNC") and isSlash(rest[3]))
        0
    else if (rest.len >= 2 and std.ascii.isAlphabetic(rest[0]) and rest[1] == ':')
        2
    else
        0;
    if (std.mem.indexOfScalar(u8, rest[drive_end..], ':') != null) return null;

    return unquoted;
}

fn isSlash(c: u8) bool {
    return c == '/' or c == '\\';
}

fn isSupportedWindowsExt(ext: []const u8) bool {
    inline for (@typeInfo(std.process.WindowsExtension).@"enum".field_names) |field_name| {
        if (std.ascii.eqlIgnoreCase(ext, "." ++ field_name)) return true;
    }
    return false;
}

/// Probe one directory for `name` or `name` plus a supported Windows extension.
pub fn findExecutableInDir(
    allocator: std.mem.Allocator,
    io: std.Io,
    dir_path: []const u8,
    name: []const u8,
    pathext: ?[]const u8,
) ?[]const u8 {
    var dir = std.Io.Dir.cwd().openDir(io, dir_path, .{}) catch return null;
    defer dir.close(io);

    if (dir.statFile(io, name, .{})) |stat| {
        if (stat.kind != .directory) {
            return std.fs.path.join(allocator, &.{ dir_path, name }) catch @panic("OOM");
        }
    } else |_| {}

    const raw_pathext = pathext orelse ".COM;.EXE;.BAT;.CMD";
    var ext_it = std.mem.tokenizeScalar(u8, raw_pathext, ';');
    var buf: [std.fs.max_name_bytes]u8 = undefined;
    while (ext_it.next()) |ext| {
        if (!isSupportedWindowsExt(ext)) continue;
        const extended = std.fmt.bufPrint(&buf, "{s}{s}", .{ name, ext }) catch continue;
        if (dir.statFile(io, extended, .{})) |stat| {
            if (stat.kind != .directory) {
                return std.fs.path.join(allocator, &.{ dir_path, extended }) catch @panic("OOM");
            }
        } else |_| {}
    }
    return null;
}

/// Search `path_env` entries separated by `delimiter`, skipping malformed entries.
pub fn findExecutableInPath(
    allocator: std.mem.Allocator,
    io: std.Io,
    path_env: []const u8,
    delimiter: u8,
    name: []const u8,
    pathext: ?[]const u8,
) ?[]const u8 {
    var it = std.mem.tokenizeScalar(u8, path_env, delimiter);
    while (it.next()) |raw_dir| {
        const clean_dir = sanitizeWindowsPathEntry(raw_dir) orelse continue;
        if (findExecutableInDir(allocator, io, clean_dir, name, pathext)) |found| return found;
    }
    return null;
}

fn findProgramWindows(b: *std.Build, name: []const u8) ?[]const u8 {
    b.graph.poisonCache();
    const io = b.graph.io;
    const pathext = b.graph.environ_map.get("PATHEXT");

    for (b.graph.search_prefixes.items) |search_prefix| {
        const bin_dir = b.pathJoin(&.{ search_prefix, "bin" });
        if (sanitizeWindowsPathEntry(bin_dir)) |clean_dir| {
            if (findExecutableInDir(b.allocator, io, clean_dir, name, pathext)) |found| return found;
        }
    }

    if (b.graph.environ_map.get("PATH")) |path_env| {
        return findExecutableInPath(b.allocator, io, path_env, ';', name, pathext);
    }

    return null;
}

/// The two global flag sets a middleware archive is built with, and the tools
/// that build it. Named once so `zig build arm` and `zig build compile-db`
/// cannot drift apart about what a middleware TU is really given.
/// The same two global sets, handed to an app-local vendored library. It gets
/// the toolchain's flags and the directory-scope defines, and none of the
/// project warning profile: that profile is applied by ra8_add_app() to the
/// app target, and a separately-declared library never passed through it.
pub fn appLocalToolchain(tools: Tools, arm: build_type.Globals, global_defines: []const []const u8) app_local.Toolchain {
    return .{
        .gcc = tools.gcc,
        .ar = tools.ar,
        .compiler_launcher = tools.compiler_launcher,
        .global_flags = arm.c_flags,
        .global_defines = global_defines,
        .zigcc = tools.zigcc,
    };
}

pub fn middlewareToolchain(tools: Tools, arm: build_type.Globals, global_defines: []const []const u8) middleware.Toolchain {
    return .{
        .gcc = tools.gcc,
        .gxx = tools.gxx,
        .ar = tools.ar,
        .compiler_launcher = tools.compiler_launcher,
        .global_defines = global_defines,
        .c_flags = arm.c_flags,
        .asm_flags = arm.asm_flags,
        .zigcc = tools.zigcc,
    };
}

/// Middleware toolchain specialized with a board's device flags and C++17
/// flags so C++ middlewares (such as TFLite Micro on RA8P1) receive the exact
/// device macro and C++ warning profile that CMake's toolchain file supplies.
pub fn middlewareToolchainForBoard(
    allocator: std.mem.Allocator,
    tools: Tools,
    arm: build_type.Globals,
    global_defines: []const []const u8,
    board: []const u8,
) middleware.Toolchain {
    const dev_flags = device.compileFlags(board);
    const defines = if (dev_flags.len == 0) global_defines else blk: {
        var combined: std.ArrayList([]const u8) = .empty;
        combined.appendSlice(allocator, global_defines) catch @panic("OOM");
        combined.appendSlice(allocator, dev_flags) catch @panic("OOM");
        break :blk combined.toOwnedSlice(allocator) catch @panic("OOM");
    };
    var cxx: std.ArrayList([]const u8) = .empty;
    cxx.appendSlice(allocator, device.cpuFlags(board)) catch @panic("OOM");
    cxx.appendSlice(allocator, arm.config_flags) catch @panic("OOM");
    cxx.appendSlice(allocator, &arm_flags.cxx_dialect_flags) catch @panic("OOM");
    cxx.appendSlice(allocator, &arm_flags.cxx_warning_flags) catch @panic("OOM");
    return .{
        .gcc = tools.gcc,
        .gxx = tools.gxx,
        .ar = tools.ar,
        .compiler_launcher = tools.compiler_launcher,
        .global_defines = defines,
        .c_flags = arm.c_flags,
        .cxx_flags = cxx.toOwnedSlice(allocator) catch @panic("OOM"),
        .asm_flags = arm.asm_flags,
        .zigcc = tools.zigcc,
    };
}

/// The Non-Secure image's own context: the tools, the app it belongs to, the
/// two global flag sets, and the warning profile at ITS frame budget rather
/// than the app's. Named once so the `arm` step and the compile database
/// cannot drift apart about what an NS translation unit is really given.
pub fn nsContext(
    b: *std.Build,
    tools: Tools,
    app: CrossApp,
    image: ns_image.NsImage,
    arm: build_type.Globals,
    global_defines: []const []const u8,
) ns_image.Context {
    const empty_mw = middleware.Middleware{
        .name = "",
        .soup_c_dirs = &.{},
        .soup_asm_dirs = &.{},
        .replaced_basenames = &.{},
        .project_sources = &.{},
        .private_include_dirs = &.{},
        .public_include_dirs = &.{},
        .public_system_include_dirs = &.{},
        .public_defines = &.{},
        .link_options = &.{},
    };
    const mw = if (image.uses.len == 0) empty_mw else middleware.find(image.uses) orelse std.debug.panic(
        "ra8: the NS image names middleware {s}, which the root build graph does not know yet",
        .{image.uses},
    );
    return .{
        .gcc = tools.gcc,
        .objcopy = tools.objcopy,
        .size = tools.size,
        .app_name = app.name,
        .app_dir = app.dir,
        .image = image,
        .middleware = mw,
        .global_defines = global_defines,
        .global_compile_flags = arm.c_flags,
        .warning_flags = arm_flags.warningFlagsForStack(b.allocator, image.stack_bytes),
        .global_link_flags = arm.link_flags,
        .zig_target = b.resolveTargetQuery(cross_sources.zig_target_query),
        .zig_optimize = arm.configuration.zig_optimize,
        .zigcc = tools.zigcc,
    };
}

/// Wire the SOUP & toolchain CMake-parity unit suite into `zig_test_step`
/// without pushing root build.zig past the repository's 1000-line ceiling.
pub fn addSoupParityTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    build_graph_mod: *std.Build.Module,
) void {
    const soup_parity_module = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/soup_parity_test.zig"),
        .target = b.graph.host,
    });
    soup_parity_module.addImport("build_graph", build_graph_mod);
    const cmake_parity_files = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "cmake_threadx", .path = "cmake/threadx.cmake" },
        .{ .name = "cmake_threadx_ns", .path = "cmake/threadx_ns.cmake" },
        .{ .name = "cmake_netxduo", .path = "cmake/netxduo.cmake" },
        .{ .name = "cmake_usbx", .path = "cmake/usbx.cmake" },
        .{ .name = "cmake_levelx", .path = "cmake/levelx.cmake" },
        .{ .name = "cmake_levelx_standalone", .path = "cmake/levelx_standalone.cmake" },
        .{ .name = "cmake_nimble", .path = "cmake/nimble.cmake" },
        .{ .name = "cmake_mbedtls", .path = "cmake/mbedtls.cmake" },
        .{ .name = "cmake_tf_psa_crypto", .path = "cmake/tf_psa_crypto.cmake" },
        .{ .name = "cmake_tflite_micro", .path = "cmake/tflite_micro.cmake" },
        .{ .name = "cmake_tflite_micro_sources", .path = "cmake/tflite_micro_sources.cmake" },
        .{ .name = "cmake_esp_hosted", .path = "cmake/esp_hosted.cmake" },
        .{ .name = "cmake_ra8_warnings", .path = "cmake/ra8_warnings.cmake" },
        .{ .name = "cmake_ccache", .path = "cmake/ccache.cmake" },
        .{ .name = "cmake_toolchain_ra8d2", .path = "cmake/toolchain-ra8d2.cmake" },
        .{ .name = "cmake_toolchain_ra8p1", .path = "cmake/toolchain-ra8p1.cmake" },
        .{ .name = "cmake_toolchain_ra8e1", .path = "cmake/toolchain-ra8e1.cmake" },
        .{ .name = "cmake_toolchain_ra4t1", .path = "cmake/toolchain-ra4t1.cmake" },
    };
    for (cmake_parity_files) |item| {
        soup_parity_module.addAnonymousImport(item.name, .{ .root_source_file = b.path(item.path) });
    }
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = soup_parity_module })).step);
}
