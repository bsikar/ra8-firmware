//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 TrueType/OpenType outline parser and
//! scanline glyph rasterizer (`ra8_zig_ttf`, RA8FW-1609).
//!
//! Exposes:
//! - Zig module `"ra8_zig_ttf"` (`src/root.zig`): zero-heap SFNT parser,
//!   `cmap`/`hmtx`/`kern`/`GPOS`/`loca`/`glyf` decoder, quadratic Bezier
//!   flattener, and 8-bit antialiased + 1-bit monochrome scanline rasterizers.
//! - Static library `"ra8_zig_ttf"` for host and freestanding ARM targets.
//! - `zig build test`: unit, golden-font, and fuzz tests.
//! - `zig build check-freestanding`: compiles the library for Cortex-M85
//!   (`thumb-freestanding-eabihf`) to prove zero OS/heap dependencies.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const stb_hdr_wf = b.addNamedWriteFiles("stb_truetype_headers");
    _ = stb_hdr_wf.addCopyFile(b.path("inc/stb_truetype.h.in"), "stb_truetype.h");

    const ttf_mod = b.addModule("ra8_zig_ttf", .{
        .root_source_file = b.path("src/root.zig"),
    });

    const lib_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "ra8_zig_ttf",
        .linkage = .static,
        .root_module = lib_module,
    });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);

    const compat_specs = [_]struct { name: []const u8, mod_name: []const u8, arena: bool }{
        .{ .name = "ra8_zig_ttf_stb", .mod_name = "stb_truetype_compat", .arena = false },
        .{ .name = "ra8_zig_ttf_stb_arena", .mod_name = "stb_truetype_arena_compat", .arena = true },
    };
    for (compat_specs) |cspec| {
        const opts = b.addOptions();
        opts.addOption(bool, "use_arena", cspec.arena);
        const cmod = b.addModule(cspec.mod_name, .{
            .root_source_file = b.path("src/stb_truetype_compat.zig"),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        cmod.addImport("ra8_zig_ttf", ttf_mod);
        cmod.addOptions("stb_compat_options", opts);
        if (!cspec.arena and target.result.os.tag != .freestanding) cmod.link_libc = true;
        const clib = b.addLibrary(.{
            .name = cspec.name,
            .linkage = .static,
            .root_module = cmod,
        });
        clib.bundle_compiler_rt = clib.root_module.resolved_target.?.result.os.tag != .freestanding;
        clib.link_function_sections = true;
        clib.link_data_sections = true;
        clib.installHeadersDirectory(stb_hdr_wf.getDirectory(), "", .{});
        if (cspec.arena or target.result.os.tag != .freestanding) {
            b.installArtifact(clib);
        }
    }

    // Freestanding Cortex-M85 compile check (zero heap / zero OS).
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const freestanding_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const freestanding_lib = b.addLibrary(.{
        .name = "ra8_zig_ttf_freestanding",
        .linkage = .static,
        .root_module = freestanding_mod,
    });
    freestanding_lib.link_function_sections = true;
    freestanding_lib.link_data_sections = true;
    const freestanding_step = b.step(
        "check-freestanding",
        "Compile ra8_zig_ttf for thumb-freestanding-eabihf (cortex_m85)",
    );
    freestanding_step.dependOn(&freestanding_lib.step);
    const arm_arena_opts = b.addOptions();
    arm_arena_opts.addOption(bool, "use_arena", true);
    const arm_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/stb_truetype_compat.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    arm_compat_mod.addImport("ra8_zig_ttf", ttf_mod);
    arm_compat_mod.addOptions("stb_compat_options", arm_arena_opts);
    const arm_compat_lib = b.addLibrary(.{
        .name = "ra8_zig_ttf_stb_arena_m85",
        .linkage = .static,
        .root_module = arm_compat_mod,
    });
    freestanding_step.dependOn(&arm_compat_lib.step);

    const test_step = b.step("test", "Run ra8_zig_ttf unit, golden, and fuzz tests");

    const ttf_under_test = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const Suite = struct {
        root: []const u8,
        needs_fonts: bool,
    };
    const test_suites = [_]Suite{
        .{ .root = "tests/unit_test.zig", .needs_fonts = false },
        .{ .root = "tests/golden_test.zig", .needs_fonts = true },
        .{ .root = "tests/fuzz_test.zig", .needs_fonts = true },
    };

    for (test_suites) |suite| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("ra8_zig_ttf", ttf_under_test);
        if (suite.needs_fonts) {
            test_mod.addAnonymousImport("ahem_ttf", .{
                .root_source_file = b.path("../../tests/fixtures/ahem.ttf"),
            });
            test_mod.addAnonymousImport("literata_latin1_ttf", .{
                .root_source_file = b.path("../ra8_fonts/literata_latin1.ttf"),
            });
            test_mod.addAnonymousImport("literata_regular_ttf", .{
                .root_source_file = b.path("../ra8_fonts/Literata-Regular.ttf"),
            });
            test_mod.addAnonymousImport("ui_sans_ttf", .{
                .root_source_file = b.path("../ra8_fonts/RA8UISans/RA8UISans-Regular.ttf"),
            });
        }
        const tests = b.addTest(.{ .root_module = test_mod });
        const run_tests = b.addRunArtifact(tests);
        ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
        test_step.dependOn(&run_tests.step);
    }
}
