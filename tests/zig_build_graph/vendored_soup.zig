//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root-graph SOUP inventory, host suite wiring, and per-TU flag sets for all
//! five third-party trees under `apps/shared_libs/third_party/` (RA8FW-339,
//! RA8FW-1478): `xz_embedded`, `miniz`, `stb`, and `libwebp`.
//! `gumbo`. Nothing in CMake is changed or deleted; CMake stays authoritative.

const std = @import("std");
const host_flags = @import("host_flags.zig");

pub const Slice = struct {
    name: []const u8,
    porting_header: []const u8,
    zig_suite_path: []const u8,
};

pub const slice = Slice{
    .name = "xz_embedded",
    .porting_header = "apps/shared_libs/fw_unarch/inc/xz_config.h",
    .zig_suite_path = "apps/shared_libs/fw_unarch/tests/unarch_xz_test.zig",
};

pub const c_sources = [_][]const u8{};

pub const first_party_sources = [_][]const u8{};

pub const include_paths = [_][]const u8{
    "apps/shared_libs/fw_unarch/inc",
    "apps/shared_libs/fw_unarch/tests/inc",
    "libs/fw_core/inc",
    "libs/fw_imgdec/inc",
    "libs/fw_mem/inc",
    "tests/support/inc",
    "tests/fixtures/inc",
    "tests/mocks/inc",
};

pub const first_party_flags = host_flags.c_flags ++ [_][]const u8{"-Wconversion"};

/// Narrow xz-embedded SOUP flags (`tests/cmake/core_hal.cmake`).
pub const soup_flags = first_party_flags ++ [_][]const u8{
    "-Wno-conversion",
    "-fno-strict-aliasing",
};

/// Narrow ARM SOUP suppressions common to miniz / stb C/C++ compiles
/// (`_ra8_soup_wno_common` in `cmake/ra8_app/sources.cmake`).
pub const soup_wno_common = [_][]const u8{
    "-Wno-cast-qual",
    "-Wno-cast-align",
    "-Wno-double-promotion",
    "-Wno-unused-parameter",
    "-Wno-type-limits",
    "-Wno-duplicated-branches",
    "-Wno-missing-declarations",
    "-Wno-conversion",
    "-Wno-sign-conversion",
    "-Wno-stack-usage",
};

/// C-only ARM SOUP suppressions (`_ra8_soup_wno_c` in `cmake/ra8_app/sources.cmake`).
pub const soup_wno_c = [_][]const u8{
    "-Wno-bad-function-cast",
    "-Wno-missing-prototypes",
};

pub const soup_c_arm_flags = soup_wno_common ++ soup_wno_c ++ [_][]const u8{"-fno-strict-aliasing"};

pub const stbtt_arm_flags = soup_c_arm_flags ++ [_][]const u8{
    "-include",
    "apps/shared_libs/fw_reflow/inc/ra8_stbtt_alloc.h",
    "-DSTBTT_malloc(x,u)=ra8_stbtt_malloc(x)",
    "-DSTBTT_free(x,u)=ra8_stbtt_free(x)",
};

pub const xz_arm_flags = [_][]const u8{
    "-Wno-conversion",
    "-fno-strict-aliasing",
};

pub const miniz_common_defines = [_][]const u8{
    "-DMINIZ_NO_STDIO",
    "-DMINIZ_NO_TIME",
    "-DMINIZ_NO_MALLOC",
};

pub const miniz_bare_defines = miniz_common_defines ++ [_][]const u8{
    "-DMINIZ_NO_ARCHIVE_APIS",
};

pub fn addSuite(
    b: *std.Build,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const unarch_dep = b.dependency("fw_unarch", .{
        .target = target,
        .optimize = optimize,
    });
    const core_dep = b.dependency("fw_core", .{
        .target = target,
        .optimize = optimize,
    });
    const imgdec_dep = b.dependency("fw_imgdec", .{
        .target = target,
        .optimize = optimize,
    });
    const module = b.createModule(.{
        .root_source_file = b.path(slice.zig_suite_path),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("fw_core", core_dep.module("fw_core"));
    module.addImport("fw_unarch", unarch_dep.module("fw_unarch"));
    module.addImport("fw_imgdec", imgdec_dep.module("fw_imgdec"));
    module.addIncludePath(b.path("apps/shared_libs/fw_unarch/tests/inc"));
    module.addIncludePath(b.path("tests/support/inc"));
    module.addIncludePath(b.path("tests/fixtures/inc"));
    module.addIncludePath(b.path("tests/mocks/inc"));

    const xz_fixture_obj = b.addObject(.{
        .name = "unarch_xz_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("apps/shared_libs/fw_unarch/tests/unarch_xz_fixture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    module.addObject(xz_fixture_obj);

    const suite = b.addTest(.{
        .name = "zig_suite_unarch_xz",
        .root_module = module,
    });
    // The bounded XZ wrapper itself is the unarch_xz archive now (RA8FW-1205:
    // unarch_xz.c is deleted and the wrapper port lives in unarch_xz_abi.zig).
    // It drives the owned vendored xz_embedded decoder archive and calls
    // unarch_xz_pool_install/reset (RA8FW-1204) and unarch_io (unarch_io_abi.zig).
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz_pool"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_io"));
    suite.root_module.linkLibrary(imgdec_dep.artifact("fw_imgdec"));
    const core_artifact_name: []const u8 =
        if (target.result.os.tag == .freestanding) "fw_core" else "fw_core_zig";
    suite.root_module.linkLibrary(core_dep.artifact(core_artifact_name));
    suite.root_module.linkLibrary(b.dependency("ra8_arch", .{ .target = target, .optimize = optimize }).artifact("ra8_arch"));
    suite.root_module.linkLibrary(b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).artifact("fw_mem"));

    const run_suite = b.addRunArtifact(suite);
    step.dependOn(&run_suite.step);

    for ([_][]const u8{ "fw_webp", "fw_compress", "fw_reflow" }) |pkg_name| {
        const dep = b.dependency(pkg_name, .{ .target = target, .optimize = optimize });
        step.dependOn(&dep.builder.top_level_steps.get("test").?.step);
    }
}

pub fn addParityTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    build_graph_mod: *std.Build.Module,
) void {
    const mod = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/vendored_soup_test.zig"),
        .target = b.graph.host,
    });
    mod.addImport("build_graph", build_graph_mod);
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
}
