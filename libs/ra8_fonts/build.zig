//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the curated font assets and `@embedFile` fallback module of
//! `ra8_fonts` (RA8FW-1560).
//!
//! Exposes:
//! - Zig module `"ra8_fonts"`: target-independent font catalog and SFNT helpers.
//! - Zig module `"literata_latin1"`: `@embedFile("literata_latin1.ttf")` slice
//!   and exported C ABI symbols.
//! - Static artifact `"ra8_fonts"`: `@embedFile`-backed fallback archive
//!   exporting `g_ra8_font_literata_latin1` and `g_ra8_font_literata_latin1_len`.
//! - Named WriteFiles `"assets"`: packaged `.ttf` assets under their documented
//!   relative paths (`literata_latin1.ttf`, `Literata-Regular.ttf`,
//!   `RA8UISans/RA8UISans-*.ttf`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    _ = b.addModule("ra8_fonts", .{
        .root_source_file = b.path("src/fonts.zig"),
    });
    _ = b.addModule("literata_latin1", .{
        .root_source_file = b.path("literata_latin1.zig"),
    });

    const asset_files = b.addNamedWriteFiles("assets");
    _ = asset_files.addCopyFile(b.path("Literata-Regular.ttf"), "Literata-Regular.ttf");
    _ = asset_files.addCopyFile(b.path("literata_latin1.ttf"), "literata_latin1.ttf");
    _ = asset_files.addCopyFile(b.path("RA8UISans/RA8UISans-Regular.ttf"), "RA8UISans/RA8UISans-Regular.ttf");
    _ = asset_files.addCopyFile(b.path("RA8UISans/RA8UISans-Bold.ttf"), "RA8UISans/RA8UISans-Bold.ttf");

    const library_module = b.createModule(.{
        .root_source_file = b.path("literata_latin1.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "ra8_fonts",
        .linkage = .static,
        .root_module = library_module,
    });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);

    const catalog_module = b.createModule(.{
        .root_source_file = b.path("src/fonts.zig"),
        .target = target,
        .optimize = optimize,
    });
    const embedded_module = b.createModule(.{
        .root_source_file = b.path("literata_latin1.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/fonts_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("ra8_fonts", catalog_module);
    test_module.addImport("literata_latin1", embedded_module);
    const unit_tests = b.addTest(.{ .root_module = test_module });

    // Verify that a C consumer links cleanly against the `@embedFile`-backed
    // `ra8_fonts` archive without needing any generated C header in `libs/ra8_fonts`.
    const smoke_files = b.addWriteFiles();
    const smoke_c = smoke_files.add("abi_smoke.c",
        \\extern const unsigned char g_ra8_font_literata_latin1[];
        \\extern const unsigned int g_ra8_font_literata_latin1_len;
        \\
        \\unsigned int ra8_fonts_abi_probe(void) {
        \\    return g_ra8_font_literata_latin1_len > 0U ? g_ra8_font_literata_latin1[0] : 0U;
        \\}
        \\
    );
    const smoke_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    smoke_mod.addCSourceFile(.{
        .file = smoke_c,
        .flags = &.{ "-std=gnu23", "-Wall", "-Wextra", "-Werror" },
    });
    const smoke_obj = b.addObject(.{
        .name = "ra8_fonts_abi_smoke",
        .root_module = smoke_mod,
    });
    unit_tests.root_module.linkLibrary(library);

    const test_step = b.step("test", "Run Zig ra8_fonts tests");
    const run_unit_tests = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_unit_tests);
    test_step.dependOn(&run_unit_tests.step);
    test_step.dependOn(&smoke_obj.step);
}
