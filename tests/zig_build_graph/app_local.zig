// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie
//
//! The part of an app's build that ra8_add_app() does not do.
//!
//! Most apps in this repo are one ra8_add_app() call and nothing else, so the
//! cross-build rules the graph has encoded so far (app-local sources, the CPU1
//! image, middleware, the stack budget) are all rules of that one function.
//! cpu1_pingpong was the first app
//! whose own CMakeLists declares a second target. This module is the
//! general case of that: an app that declares a VENDORED STATIC LIBRARY beside
//! its executable, links it, and takes the library's PUBLIC usage
//! requirements -- defines and SYSTEM include directories -- onto every one of
//! its own translation units.
//!
//! Three of the four things that happens fail silently rather than loudly:
//!
//!   1. The library's own TUs are compiled at the library's bar, which is the
//!      toolchain flags plus whatever the app's CMakeLists names, and NOT the
//!      project warning profile: that profile rides on ra8_add_app()'s target,
//!      not on a separately-declared one. Compiling vendored crypto at
//!      -Werror -Wconversion does not build.
//!   2. Its PUBLIC compile definitions land on the APP's translation units.
//!      Miss them and the app is preprocessed against a different crypto
//!      configuration than the library it links, with no diagnostic.
//!   3. Its SYSTEM include directories land on the app's TUs as -isystem, so
//!      the vendor's headers do not have to meet the app's -Werror bar.
//!   4. The app links an ARCHIVE, so only referenced members come in.
//!
//! Only (4) announces itself, and only when a symbol is missing entirely.
const std = @import("std");
const pkg_path = @import("pkg_path.zig");
const src_tree = @import("src_tree.zig");
const zigcc_toolchain = @import("zigcc_toolchain.zig");

/// A static library declared in an app's own CMakeLists, built from globbed
/// vendored sources, with usage requirements that reach the app.
pub const VendoredLibrary = struct {
    /// The CMake target name, so `lib<name>.a` matches what the link line of a
    /// real configure names.
    name: []const u8,
    /// Directories globbed NON-recursively for `*.c`, in the order the app's
    /// `file(GLOB ...)` names them. Non-recursive matters: the vendored tree
    /// has subdirectories the glob does not reach.
    source_dirs: []const []const u8,
    /// `target_include_directories(<t> SYSTEM PUBLIC ...)`: on the library's
    /// own TUs and on the app's, both as -isystem.
    system_include_dirs: []const []const u8,
    /// `target_compile_definitions(<t> PUBLIC ...)`: on the library's own TUs
    /// and on the app's. Spelled exactly as the compiler receives them,
    /// embedded quotes included.
    defines: []const []const u8,
    /// `target_compile_options(<t> PRIVATE ...)`: on the library's own TUs
    /// only. Not a diagnostic switch -- it changes code generation, which is
    /// why it survived the audit that deleted the two -Wno- flags beside it.
    compile_options: []const []const u8,
};

/// One additional source compiled into the app with narrow per-source
/// warning suppressions (e.g. a vendored addon TU spliced via target_sources).
pub const ZigArchive = struct {
    dep: []const u8,
    artifact: []const u8,
    periph_ns_alias: bool = false,
};

pub const SuppressedSource = struct {
    path: []const u8,
    suppressions: []const []const u8 = &.{},
};

/// Everything an app's own CMakeLists adds on top of its ra8_add_app() call.
pub const AppLocal = struct {
    /// `target_compile_definitions(<app>.elf PRIVATE ...)`.
    defines: []const []const u8 = &.{},
    /// `target_include_directories(<app>.elf PRIVATE ...)`, added AFTER
    /// everything ra8_add_app() puts on the path.
    include_dirs: []const []const u8 = &.{},
    /// Additional repo-relative C sources attached by the app's own listfile
    /// via `target_sources(<app>.elf PRIVATE ...)`, distinct from `EXTRA_SRCS`.
    extra_sources: []const []const u8 = &.{},
    /// Additional sources (repo-relative or `pkg:`-prefixed) with measured
    /// per-TU warning suppressions applied after the app warning profile.
    suppressed_sources: []const SuppressedSource = &.{},
    /// The vendored static library the app declares and links, if any.
    vendored: ?VendoredLibrary = null,
    /// The app calls `ra8_ns_memory_map_defines(<app>.elf)`, which puts the
    /// NS image's load and run bases on every one of its units. See
    /// ns_linker_script.memoryMapDefines.
    ns_memory_map: bool = false,
    /// Run tools/font_to_c on libs/ra8_fonts/literata_latin1.ttf and compile it into the app.
    baked_font: bool = false,
    /// Additional per-target C compile options applied after target dialect flags.
    compile_options: []const []const u8 = &.{},
    /// App-relative `.zig` object units built beside C sources (e.g. `src/sdhi_demo.zig`).
    zig_objects: []const []const u8 = &.{},
    /// Explicit `{ dep, artifact }` Zig archives linked into the M85 app.
    zig_archives: []const ZigArchive = &.{},
    /// Freestanding pure-Zig board app linking `<board>/src/boot/startup.zig`,
    /// `<board>/src/<board>.zig`, and `<app>/src/main.zig` directly.
    standalone_board_zig: bool = false,
};

pub fn appendExtraSources(
    allocator: std.mem.Allocator,
    local: AppLocal,
    out: *std.ArrayList([]const u8),
) void {
    out.appendSlice(allocator, local.extra_sources) catch @panic("OOM");
    for (local.suppressed_sources) |entry| out.append(allocator, entry.path) catch @panic("OOM");
}

pub fn suppressionsFor(local: AppLocal, source: []const u8) []const []const u8 {
    for (local.suppressed_sources) |entry| {
        if (std.mem.eql(u8, entry.path, source)) return entry.suppressions;
    }
    return &.{};
}

pub fn flagsForSource(
    allocator: std.mem.Allocator,
    local: AppLocal,
    source: []const u8,
    base_flags: []const []const u8,
) []const []const u8 {
    const extra = suppressionsFor(local, source);
    if (extra.len == 0) return base_flags;
    var out: std.ArrayList([]const u8) = .empty;
    out.appendSlice(allocator, base_flags) catch @panic("OOM");
    out.appendSlice(allocator, extra) catch @panic("OOM");
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

/// The tools and global flag sets a vendored library is built with. The global
/// sets are the toolchain's, not the app target's: that is the whole point.
/// Build a vendored TF-PSA-Crypto archive matching cmake/tf_psa_crypto.cmake's
/// `ra8_add_tf_psa_crypto(<target> [CONFIG <hdr>] [CONFIG_INCLUDE_DIRS ...] [P256M])`.
pub fn tfPsaCryptoLibrary(
    comptime name: []const u8,
    comptime config_header: []const u8,
    comptime config_include_dirs: []const []const u8,
    comptime p256m: bool,
) VendoredLibrary {
    const base_sources = [_][]const u8{
        "pkg:tf_psa_crypto/core",
        "pkg:tf_psa_crypto/drivers/builtin/src",
    };
    const p256m_sources = [_][]const u8{
        "pkg:tf_psa_crypto/drivers/p256-m",
        "pkg:tf_psa_crypto/drivers/p256-m/p256-m",
    };
    const tail_sources = [_][]const u8{
        "pkg:tf_psa_crypto/platform",
        "pkg:tf_psa_crypto/utilities",
        "pkg:tf_psa_crypto/extras",
    };
    const head_includes = [_][]const u8{
        "pkg:tf_psa_crypto/include",
        "pkg:tf_psa_crypto/drivers/builtin/include",
    };
    const tail_includes = [_][]const u8{
        "pkg:tf_psa_crypto/core",
        "pkg:tf_psa_crypto/dispatch",
        "pkg:tf_psa_crypto/drivers/builtin/src",
        "pkg:tf_psa_crypto/platform",
        "pkg:tf_psa_crypto/utilities",
        "pkg:tf_psa_crypto/extras",
        "pkg:mbedtls/include",
        "port/mbedtls/inc",
    };
    const src_dirs: []const []const u8 = if (p256m)
        &(base_sources ++ p256m_sources ++ tail_sources)
    else
        &(base_sources ++ tail_sources);
    const inc_dirs: []const []const u8 = if (p256m)
        &(config_include_dirs[0..config_include_dirs.len].* ++ head_includes ++ p256m_sources ++ tail_includes)
    else
        &(config_include_dirs[0..config_include_dirs.len].* ++ head_includes ++ tail_includes);
    return .{
        .name = name,
        .source_dirs = src_dirs,
        .system_include_dirs = inc_dirs,
        .defines = &.{
            "-DMBEDTLS_CONFIG_FILE=\"mbedtls_config.h\"",
            "-DTF_PSA_CRYPTO_CONFIG_FILE=\"" ++ config_header ++ "\"",
            "-DMBEDTLS_PLATFORM_MEMORY",
            "-DMBEDTLS_MEMORY_BUFFER_ALLOC_C",
        },
        .compile_options = &.{"-fno-strict-aliasing"},
    };
}

pub const Toolchain = struct {
    gcc: []const u8,
    ar: []const u8,
    compiler_launcher: ?[]const u8 = null,
    /// CMAKE_C_FLAGS + the build-type flags + the language standard, i.e. what
    /// every TU in this project gets regardless of target.
    global_flags: []const []const u8,
    /// Definitions added at DIRECTORY scope by cmake/toolchain-ra8d2.cmake, so
    /// they reach a target that carries no project profile at all.
    global_defines: []const []const u8,
    zigcc: ?zigcc_toolchain.Config = null,
};

/// Directory resolver seam for source collection: returns null only when a
/// lazy `pkg:` dependency is not fetched yet so Zig's fetch pass completes.
pub const DirOpener = *const fn (ctx: *anyopaque, dir_path: []const u8) ?std.Io.Dir;

fn openBuildDir(ctx: *anyopaque, dir_path: []const u8) ?std.Io.Dir {
    const b: *std.Build = @ptrCast(@alignCast(ctx));
    if (pkg_path.split(dir_path) != null) return pkg_path.openDir(b, dir_path);
    return src_tree.openDir(b, dir_path) catch |err| {
        std.debug.panic("ra8: cannot read source directory '{s}': {s}", .{ dir_path, @errorName(err) });
    };
}

/// Collect globbed `.c` translation units using `open_dir`, sorted within each
/// directory so the object list is stable across filesystems.
pub fn collectSources(
    allocator: std.mem.Allocator,
    io: std.Io,
    lib: VendoredLibrary,
    ctx: *anyopaque,
    open_dir: DirOpener,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (lib.source_dirs) |dir_path| {
        var dir = open_dir(ctx, dir_path) orelse continue;
        defer dir.close(io);
        var names: std.ArrayList([]const u8) = .empty;
        defer {
            for (names.items) |name| allocator.free(name);
            names.deinit(allocator);
        }
        var it = dir.iterate();
        while (it.next(io) catch |err| {
            std.debug.panic("ra8: cannot walk '{s}': {s}", .{ dir_path, @errorName(err) });
        }) |entry| {
            if (entry.kind != .file) continue;
            if (!std.mem.endsWith(u8, entry.name, ".c")) continue;
            names.append(allocator, allocator.dupe(u8, entry.name) catch @panic("OOM")) catch @panic("OOM");
        }
        std.mem.sort([]const u8, names.items, {}, lessThan);
        for (names.items) |name| {
            out.append(allocator, std.fmt.allocPrint(allocator, "{s}/{s}", .{ dir_path, name }) catch @panic("OOM")) catch @panic("OOM");
        }
    }
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

/// The library's globbed translation units, sorted within each directory so
/// the object list is stable across filesystems.
pub fn sources(b: *std.Build, lib: VendoredLibrary) []const []const u8 {
    return collectSources(b.allocator, b.graph.io, lib, b, openBuildDir);
}

fn lessThan(_: void, a: []const u8, b_name: []const u8) bool {
    return std.mem.lessThan(u8, a, b_name);
}

/// The flag set one of the library's own TUs is compiled with: the global sets
/// plus its PUBLIC defines plus its PRIVATE options, and deliberately NOT one
/// warning flag. `ra8_target_enable_project_warnings()` is applied by
/// ra8_add_app() to the app target; this library was never handed to it.
pub fn compileFlags(
    allocator: std.mem.Allocator,
    tc: Toolchain,
    lib: VendoredLibrary,
) []const []const u8 {
    var flags: std.ArrayList([]const u8) = .empty;
    flags.appendSlice(allocator, tc.global_flags) catch @panic("OOM");
    flags.appendSlice(allocator, tc.global_defines) catch @panic("OOM");
    flags.appendSlice(allocator, lib.defines) catch @panic("OOM");
    flags.appendSlice(allocator, lib.compile_options) catch @panic("OOM");
    return flags.toOwnedSlice(allocator) catch @panic("OOM");
}

/// The defines an app takes from its own CMakeLists: the vendored library's
/// PUBLIC set first, then the app target's own PRIVATE set, which is the order
/// a real configure's database shows.
pub fn appDefines(allocator: std.mem.Allocator, local: AppLocal) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    if (local.vendored) |lib| out.appendSlice(allocator, lib.defines) catch @panic("OOM");
    out.appendSlice(allocator, local.defines) catch @panic("OOM");
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

/// The -isystem directories an app takes from the vendored library it links.
pub fn appSystemIncludeDirs(local: AppLocal) []const []const u8 {
    if (local.vendored) |lib| return lib.system_include_dirs;
    return &.{};
}

/// Compile the library and hand back the archive the app links.
pub fn add(b: *std.Build, lib: VendoredLibrary, tc: Toolchain) std.Build.LazyPath {
    const flags = compileFlags(b.allocator, tc, lib);
    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    for (sources(b, lib)) |source| {
        const is_cxx = zigcc_toolchain.isCxxSource(source);
        const is_asm = zigcc_toolchain.isAsmSource(source);
        const compile = if (tc.zigcc == null and tc.compiler_launcher != null)
            b.addSystemCommand(&.{ tc.compiler_launcher.?, tc.gcc })
        else
            zigcc_toolchain.startCompile(b, tc.zigcc, tc.gcc, zigcc_toolchain.cpuForFlags(flags), is_cxx, is_asm);
        zigcc_toolchain.addCompileArgs(b, compile, tc.zigcc, is_asm, is_cxx, flags);
        for (lib.system_include_dirs) |include_dir| {
            compile.addArg("-isystem");
            compile.addDirectoryArg(pkg_path.lazy(b, include_dir));
        }
        compile.addArg("-c");
        compile.addFileArg(pkg_path.lazy(b, source));
        compile.addArg("-o");
        const object_name = b.fmt("{s}.o", .{std.fs.path.basename(source)});
        objects.append(b.allocator, compile.addOutputFileArg(object_name)) catch @panic("OOM");
    }
    const archive_step = zigcc_toolchain.startAr(b, tc.zigcc, tc.ar);
    const archive = archive_step.addOutputFileArg(b.fmt("lib{s}.a", .{lib.name}));
    for (objects.items) |object| archive_step.addFileArg(object);
    return archive;
}

/// Append the library's own compile commands to the database. They are their
/// own rows: same driver and same CPU as the app's, an entirely different bar.
pub fn appendCompileDbEntries(
    b: *std.Build,
    comptime Entry: type,
    out: *std.ArrayList(Entry),
    lib: VendoredLibrary,
    tc: Toolchain,
) void {
    const flags = compileFlags(b.allocator, tc, lib);
    for (sources(b, lib)) |source| {
        out.append(b.allocator, .{
            .file = source,
            .driver = tc.gcc,
            .flags = flags,
            .include_dirs = &.{},
            .system_include_dirs = lib.system_include_dirs,
            .object = b.fmt("arm/{s}/{s}.o", .{ lib.name, std.fs.path.basename(source) }),
        }) catch @panic("OOM");
    }
}

/// Compile `libs/ra8_fonts/literata_latin1.zig` (`@embedFile("literata_latin1.ttf")`)
/// into a Cortex-M object exporting `g_ra8_font_literata_latin1` and
/// `g_ra8_font_literata_latin1_len`.
pub fn addLiterataLatin1Obj(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const mod = b.createModule(.{
        .root_source_file = b.path("libs/ra8_fonts/literata_latin1.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    const obj = b.addObject(.{
        .name = "ra8_font_literata_latin1",
        .root_module = mod,
    });
    obj.bundle_compiler_rt = false;
    obj.link_function_sections = true;
    obj.link_data_sections = true;
    return obj.getEmittedBin();
}
