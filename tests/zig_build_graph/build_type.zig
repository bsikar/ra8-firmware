//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The three build configurations the root CMakeLists declares, and the global
//! flag sets each one produces.
//!
//! Every slice of this graph before the build-type slice hard-coded Debug: `-O0 -g3 -DDEBUG`
//! was spliced into the compile step, the link step, both second images and
//! every compile-database row, and nothing could ask for anything else. Debug
//! is also the configuration almost nothing in the repo asks for. CI's own
//! gate (bsikar/ra8-ci, scripts/ci/gates/build.sh), scripts/builders/all_examples.sh,
//! scripts/builders/build_cross_compile_db.py and the `ra8d2-release` preset
//! all configure RelWithDebInfo.
//!
//! A missed configuration is silent: the graph stays green, the images link,
//! and they are Debug images wearing another configuration's name. `-DNDEBUG`
//! alone turns every `assert()` into nothing.
//!
//! This module is a LEAF on purpose, the way off_target.zig is. It knows the
//! configurations and nothing about the toolchain file, so the sets that do
//! NOT vary by configuration are handed in by the caller as a `Base`. That is
//! also what lets the whole thing be a pure function with fixture tests, and
//! what lets build_type_test.zig hold these three records against the real
//! root CMakeLists.txt rather than against a copy of it.

const std = @import("std");

/// The configurations the root listfile spells. CMake accepts any string for
/// CMAKE_BUILD_TYPE; these are the three that carry flags here.
pub const BuildType = enum { debug, release, relwithdebinfo };

/// One configuration, as the root CMakeLists declares it.
pub const Configuration = struct {
    build_type: BuildType,
    /// The CMAKE_BUILD_TYPE spelling, which is what a `set(CMAKE_C_FLAGS_<X>)`
    /// name is derived from and what a configure is asked for by.
    cmake_name: []const u8,
    /// CMAKE_C_FLAGS_<CONFIG>. Spliced after the toolchain file's own set and
    /// before the dialect, which is where CMake composes it.
    c_flags: []const []const u8,
    /// CMAKE_ASM_FLAGS_<CONFIG>. NOT the same set: the assembler is handed the
    /// debug level alone, no optimisation level and no NDEBUG, so a middleware
    /// port's `.S` units differ from the C units beside them in exactly this.
    asm_flags: []const []const u8,
    /// What cmake/ra8_app/zig_libs.cmake builds a migrated Zig archive at for
    /// this configuration. Since the single-mode change that is RA8_ZIG_OPTIMIZE's default for
    /// all three: a Debug configure gets a ReleaseSmall archive unless the
    /// configure passes -DRA8_ZIG_OPTIMIZE=, because -Doptimize=Debug emits a
    /// compiler_rt the images cannot carry. An archive built at a different
    /// optimisation than the listfile asks for is not the artifact CMake
    /// links, which is what zig_archive_test holds these against.
    zig_optimize: std.lang.OptimizeMode,
};

/// Measured from the root CMakeLists, and held to it by build_type_test.zig.
pub const configurations = [_]Configuration{
    .{
        .build_type = .debug,
        .cmake_name = "Debug",
        .c_flags = &.{ "-O0", "-g3", "-DDEBUG" },
        .asm_flags = &.{"-g3"},
        // NOT .Debug: the C units of a Debug configure are -O0, the migrated
        // archive beside them is not, and the single-mode change made that deliberate.
        .zig_optimize = .ReleaseSmall,
    },
    .{
        .build_type = .release,
        .cmake_name = "Release",
        .c_flags = &.{ "-Os", "-g1", "-DNDEBUG" },
        .asm_flags = &.{"-g1"},
        .zig_optimize = .ReleaseSmall,
    },
    .{
        // The one CI actually gates on, and the only one of the three whose C
        // flags carry NEITHER -DDEBUG nor -DNDEBUG: assert() stays live in an
        // optimised image.
        .build_type = .relwithdebinfo,
        .cmake_name = "RelWithDebInfo",
        .c_flags = &.{ "-Og", "-g3" },
        .asm_flags = &.{"-g3"},
        .zig_optimize = .ReleaseSmall,
    },
};

/// The configuration for a build type. Total by construction: a new enum tag
/// with no record here fails the exhaustiveness test below rather than
/// silently defaulting to Debug.
pub fn forType(build_type: BuildType) Configuration {
    for (configurations) |configuration| {
        if (configuration.build_type == build_type) return configuration;
    }
    std.debug.panic("ra8: no configuration declared for build type {s}", .{@tagName(build_type)});
}

/// A CMAKE_BUILD_TYPE spelling, as `-Dbuild-type=` hands it over. Matched
/// case-insensitively because CMake itself compares the string exactly but
/// every caller in the repo spells it in mixed case; an unrecognised name is
/// null so the caller can refuse it by name rather than build the wrong thing.
pub fn parse(name: []const u8) ?BuildType {
    for (configurations) |configuration| {
        if (std.ascii.eqlIgnoreCase(name, configuration.cmake_name)) return configuration.build_type;
    }
    return null;
}

/// Every CMAKE_BUILD_TYPE this graph accepts, comma-joined, for the option
/// description and for the error a bad name gets.
pub fn names(allocator: std.mem.Allocator) []const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (configurations, 0..) |configuration, index| {
        if (index != 0) out.appendSlice(allocator, ", ") catch @panic("OOM");
        out.appendSlice(allocator, configuration.cmake_name) catch @panic("OOM");
    }
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

/// The sets that do NOT vary by configuration, handed in rather than imported
/// so this module stays a leaf. Each field is the CMake variable named in its
/// comment, with the configuration's own set composed into the middle of it.
pub const Base = struct {
    /// CMAKE_C_FLAGS from the toolchain file (the CPU selection and the
    /// section splitting).
    c_flags: []const []const u8,
    /// What CMake appends AFTER the configuration's set on a C command line:
    /// the standard selection the root listfile sets.
    c_dialect: []const []const u8,
    /// CMAKE_ASM_FLAGS, which carries the CPU selection alone.
    asm_flags: []const []const u8,
    /// CMAKE_EXE_LINKER_FLAGS, which trails the C flags on a link line.
    link_flags: []const []const u8,
};

/// Shipping build-type policy: keep Debug as the default for fast local
/// iteration, pin shipping and HIL MRAM-constrained images to at least
/// RelWithDebInfo (-Og -g3, ReleaseSmall Zig archives), and build host release
/// tools with runtime safety enabled.
pub const default_build_type: BuildType = .debug;
pub const shipping_build_type: BuildType = .relwithdebinfo;
pub const release_tool_optimize: std.lang.OptimizeMode = .ReleaseSafe;

/// Ordering from unoptimized local iteration to size-optimized shipping.
pub fn rank(build_type: BuildType) u8 {
    return switch (build_type) {
        .debug => 0,
        .relwithdebinfo => 1,
        .release => 2,
    };
}

/// True when `build_type` optimizes code and drops `-DDEBUG` (`RelWithDebInfo`
/// or `Release`), making it eligible for shipping/production/HIL packaging.
pub fn isShippingCapable(build_type: BuildType) bool {
    return build_type != .debug;
}

/// Effective build type for one target: promotes a `Debug` configure up to
/// `min_build_type` when pinned, while still honoring stricter selections such
/// as `Release`.
pub fn resolveForTarget(selected: BuildType, min_build_type: ?BuildType) BuildType {
    const required = min_build_type orelse return selected;
    return if (rank(selected) >= rank(required)) selected else required;
}

/// Refuse `-Dproduction-build` when `-Dbuild-type=Debug`, returning an
/// actionable error message so production packaging never ships `-O0 -DDEBUG`.
pub fn validateProductionBuild(production_build: bool, selected: BuildType) ?[]const u8 {
    if (production_build and !isShippingCapable(selected)) {
        return "ra8: -Dproduction-build requires -Dbuild-type=RelWithDebInfo or Release (refusing Debug)";
    }
    return null;
}

/// Parse an MRAM bank size string from `MRAM_LENGTH` (e.g. `"128K"`, `"512K"`,
/// `"1M"`) into bytes, returning null on malformed or overflowing specs.
pub fn parseMramBytes(spec: []const u8) ?u32 {
    const trimmed = std.mem.trim(u8, spec, " \t\r\n");
    if (trimmed.len == 0) return null;
    const last = trimmed[trimmed.len - 1];
    const scale: u32 = switch (last) {
        'K', 'k' => 1024,
        'M', 'm' => 1024 * 1024,
        '0'...'9' => 1,
        else => return null,
    };
    const digits = if (scale == 1) trimmed else trimmed[0 .. trimmed.len - 1];
    if (digits.len == 0) return null;
    const count = std.fmt.parseInt(u32, digits, 10) catch return null;
    return std.math.mul(u32, count, scale) catch null;
}

/// The four global sets a cross build hands out, at one configuration.
/// Assembled once per invocation so the `arm` step, the second images and the
/// compile-database rows cannot drift apart about which configuration they are.
pub const Globals = struct {
    configuration: Configuration,
    /// CMAKE_C_FLAGS + CMAKE_C_FLAGS_<CONFIG> + the dialect: what every C
    /// translation unit in the configure inherits, app target or not.
    c_flags: []const []const u8,
    /// CMAKE_ASM_FLAGS + CMAKE_ASM_FLAGS_<CONFIG>.
    asm_flags: []const []const u8,
    /// The configuration's own set alone, for the call sites that splice it
    /// between the CPU flags and the dialect themselves.
    config_flags: []const []const u8,
    /// What a link line carries: the CPU flags, the configuration, then the
    /// linker flags. CMake puts CMAKE_C_FLAGS_<CONFIG> on the link too.
    link_flags: []const []const u8,
    /// Whether `-Dproduction-build` is armed (`-DRA8_PRODUCTION_BUILD`).
    production_build: bool = false,
    full_nsc_surface: bool = false,
};

pub fn globals(allocator: std.mem.Allocator, build_type: BuildType, base: Base) Globals {
    return globalsWithProduction(allocator, build_type, base, false);
}

/// Assemble configuration globals with explicit production-build guard state.
pub fn globalsWithProduction(
    allocator: std.mem.Allocator,
    build_type: BuildType,
    base: Base,
    production_build: bool,
) Globals {
    const configuration = forType(build_type);
    return .{
        .configuration = configuration,
        .c_flags = join(allocator, &.{ base.c_flags, configuration.c_flags, base.c_dialect }),
        .asm_flags = join(allocator, &.{ base.asm_flags, configuration.asm_flags }),
        .config_flags = configuration.c_flags,
        .link_flags = join(allocator, &.{ base.c_flags, configuration.c_flags, base.link_flags }),
        .production_build = production_build,
    };
}

/// Resolve per-target globals against `min_build_type`, reusing `current` when
/// no promotion is needed.
pub fn globalsForTarget(
    allocator: std.mem.Allocator,
    current: Globals,
    min_build_type: ?BuildType,
    base: Base,
) Globals {
    const effective = resolveForTarget(current.configuration.build_type, min_build_type);
    if (effective == current.configuration.build_type) return current;
    var promoted = globalsWithProduction(allocator, effective, base, current.production_build);
    promoted.full_nsc_surface = current.full_nsc_surface;
    return promoted;
}

fn join(allocator: std.mem.Allocator, sets: []const []const []const u8) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (sets) |set| out.appendSlice(allocator, set) catch @panic("OOM");
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

/// The flag list of one `set(CMAKE_<LANG>_FLAGS_<CONFIG> "...")` call in a
/// CMake listfile, whitespace-split, or null when the listfile has no such
/// call. Reading the real text is the point: a table of flags copied out of a
/// listfile agrees with it exactly once, on the day it was copied.
pub fn cmakeFlags(allocator: std.mem.Allocator, source: []const u8, variable: []const u8) ?[]const []const u8 {
    const needle = std.fmt.allocPrint(allocator, "set({s}", .{variable}) catch @panic("OOM");
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |line| {
        const text = std.mem.trim(u8, line, " \t\r");
        if (!std.mem.startsWith(u8, text, needle)) continue;
        const open = std.mem.indexOfScalar(u8, text, '"') orelse continue;
        const close = std.mem.lastIndexOfScalar(u8, text, '"') orelse continue;
        if (close <= open) continue;
        var out: std.ArrayList([]const u8) = .empty;
        var flags = std.mem.tokenizeAny(u8, text[open + 1 .. close], " \t");
        while (flags.next()) |flag| out.append(allocator, flag) catch @panic("OOM");
        return out.toOwnedSlice(allocator) catch @panic("OOM");
    }
    return null;
}

test "every build type has exactly one configuration" {
    inline for (@typeInfo(BuildType).@"enum".field_values) |value| {
        const build_type: BuildType = @fromBackingInt(value);
        var seen: usize = 0;
        for (configurations) |configuration| {
            if (configuration.build_type == build_type) seen += 1;
        }
        try std.testing.expectEqual(@as(usize, 1), seen);
    }
}

test "the assembler set is not the C set" {
    for (configurations) |configuration| {
        // The debug level and nothing else: no optimisation level, no NDEBUG.
        try std.testing.expectEqual(@as(usize, 1), configuration.asm_flags.len);
        try std.testing.expect(std.mem.startsWith(u8, configuration.asm_flags[0], "-g"));
        try std.testing.expect(configuration.c_flags.len >= 2);
    }
}

test "the Zig archive does not vary by configuration" {
    // One mode for every configure, behind RA8_ZIG_OPTIMIZE. Held here
    // as a property rather than three literals so that a row changed on its
    // own fails, and zig_archive_test holds the whole set against the
    // listfile's own text.
    for (configurations) |configuration| {
        try std.testing.expectEqual(
            configurations[0].zig_optimize,
            configuration.zig_optimize,
        );
    }
    try std.testing.expectEqual(std.lang.OptimizeMode.ReleaseSmall, configurations[0].zig_optimize);
}

test "RelWithDebInfo carries neither DEBUG nor NDEBUG" {
    for (forType(.relwithdebinfo).c_flags) |flag| {
        try std.testing.expect(!std.mem.eql(u8, flag, "-DDEBUG"));
        try std.testing.expect(!std.mem.eql(u8, flag, "-DNDEBUG"));
    }
}

test "a name is parsed the way a configure spells it, and a wrong one is refused" {
    try std.testing.expectEqual(BuildType.relwithdebinfo, parse("RelWithDebInfo").?);
    try std.testing.expectEqual(BuildType.relwithdebinfo, parse("relwithdebinfo").?);
    try std.testing.expectEqual(BuildType.debug, parse("Debug").?);
    try std.testing.expectEqual(BuildType.release, parse("Release").?);
    try std.testing.expect(parse("MinSizeRel") == null);
    try std.testing.expect(parse("") == null);
}

test "globals compose the configuration where CMake composes it" {
    const base = Base{
        .c_flags = &.{ "-mcpu=cortex-m85", "-ffunction-sections" },
        .c_dialect = &.{"-std=gnu2x"},
        .asm_flags = &.{"-mcpu=cortex-m85"},
        .link_flags = &.{"-nostdlib"},
    };
    const g = globals(std.testing.allocator, .relwithdebinfo, base);
    defer {
        std.testing.allocator.free(g.c_flags);
        std.testing.allocator.free(g.asm_flags);
        std.testing.allocator.free(g.link_flags);
    }
    try std.testing.expectEqualDeep(
        @as([]const []const u8, &.{ "-mcpu=cortex-m85", "-ffunction-sections", "-Og", "-g3", "-std=gnu2x" }),
        g.c_flags,
    );
    try std.testing.expectEqualDeep(@as([]const []const u8, &.{ "-mcpu=cortex-m85", "-g3" }), g.asm_flags);
    try std.testing.expectEqualDeep(
        @as([]const []const u8, &.{ "-mcpu=cortex-m85", "-ffunction-sections", "-Og", "-g3", "-nostdlib" }),
        g.link_flags,
    );
}

test "a listfile's own flag line is read, and an absent one is null" {
    const source =
        \\# a comment
        \\set(CMAKE_C_FLAGS_RELEASE "-Os -g1 -DNDEBUG")
        \\  set(CMAKE_ASM_FLAGS_RELEASE "-g1")
        \\
    ;
    try std.testing.expectEqualDeep(
        @as(?[]const []const u8, &.{ "-Os", "-g1", "-DNDEBUG" }),
        cmakeFlags(std.testing.allocator, source, "CMAKE_C_FLAGS_RELEASE"),
    );
    const asm_flags = cmakeFlags(std.testing.allocator, source, "CMAKE_ASM_FLAGS_RELEASE").?;
    defer std.testing.allocator.free(asm_flags);
    try std.testing.expectEqual(@as(usize, 1), asm_flags.len);
    try std.testing.expect(cmakeFlags(std.testing.allocator, source, "CMAKE_C_FLAGS_MINSIZEREL") == null);
}
