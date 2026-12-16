//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the zoom facade (`apps/shared_libs/fw_zoom`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const mem_mod = b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).module("fw_mem");
    const gfx_mod = b.dependency("fw_gfx", .{ .target = target, .optimize = optimize }).module("fw_gfx");
    const book_mod = b.dependency("fw_book", .{ .target = target, .optimize = optimize }).module("fw_book");

    const zoom_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    const book_src_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_book.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "fw_book", .module = book_mod }, .{ .name = "fw_core", .module = core_mod } },
    });
    const render_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_render.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "fw_gfx", .module = gfx_mod }, .{ .name = "fw_core", .module = core_mod } },
    });
    const tiles_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_tiles.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "fw_mem", .module = mem_mod }, .{ .name = "fw_core", .module = core_mod } },
    });
    const mem_src_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_mem.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    const popup_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_popup.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{ .{ .name = "fw_gfx", .module = gfx_mod }, .{ .name = "fw_core", .module = core_mod } },
    });

    const common_imports: []const std.Build.Module.Import = &.{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_mem", .module = mem_mod },
        .{ .name = "fw_gfx", .module = gfx_mod },
        .{ .name = "fw_book", .module = book_mod },
    };

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/zoom_abi.zig"),
        .target = target,
        .optimize = optimize,
        .imports = common_imports,
    });
    const library = b.addLibrary(.{
        .name = "fw_zoom",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const zoom_api_mod = b.addModule("fw_zoom", .{
        .root_source_file = b.path("src/zoom_api.zig"),
        .target = target,
        .optimize = optimize,
        .imports = common_imports,
    });

    const abi_core_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_abi_core.zig"),
        .target = target,
        .optimize = optimize,
        .imports = common_imports,
    });

    const zoom_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/zoom_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    zoom_test_mod.addImport("fw_zoom", zoom_mod);

    const abi_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/zoom_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_mod.addImport("abi", abi_core_mod);

    const book_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/zoom_book_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    book_test_mod.addImport("fw_book", book_src_mod);

    const render_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/zoom_render_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    render_test_mod.addImport("render", render_mod);

    const tiles_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/zoom_tiles_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    tiles_test_mod.addImport("tiles", tiles_mod);

    const mem_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/zoom_mem_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    mem_test_mod.addImport("mem", mem_src_mod);

    const popup_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/zoom_popup_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    popup_test_mod.addImport("popup", popup_mod);

    const test_step = b.step("test", "Run Zig zoom tests");
    test_step.dependOn(&library.step);
    for ([_]*std.Build.Module{
        zoom_test_mod,
        abi_test_mod,
        book_test_mod,
        render_test_mod,
        tiles_test_mod,
        mem_test_mod,
        popup_test_mod,
    }) |tm| {
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tm })).step);
    }

    if (target.result.os.tag != .freestanding) {
        const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
        const mem_dep = b.dependency("fw_mem", .{ .target = target, .optimize = optimize });
        const gfx_dep = b.dependency("fw_gfx", .{ .target = target, .optimize = optimize });
        const book_dep = b.dependency("fw_book", .{ .target = target, .optimize = optimize });

        const zoom_c_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/zoom_c_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "fw_zoom", .module = zoom_api_mod },
                .{ .name = "fw_gfx", .module = gfx_mod },
            },
        });
        const zoom_c_test_exe = b.addTest(.{ .root_module = zoom_c_test_mod });
        zoom_c_test_mod.linkLibrary(gfx_dep.artifact("fw_gfx"));
        zoom_c_test_mod.linkLibrary(core_dep.artifact("fw_core_zig"));

        const zoom_sources_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/zoom_sources_c_test.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "fw_zoom", .module = zoom_api_mod },
                .{ .name = "fw_book", .module = book_mod },
                .{ .name = "fw_mem", .module = mem_mod },
            },
        });
        const zoom_sources_test_exe = b.addTest(.{ .root_module = zoom_sources_test_mod });
        zoom_sources_test_mod.linkLibrary(book_dep.artifact("fw_book"));
        zoom_sources_test_mod.linkLibrary(mem_dep.artifact("fw_mem"));
        zoom_sources_test_mod.linkLibrary(core_dep.artifact("fw_core_zig"));

        test_step.dependOn(&b.addRunArtifact(zoom_c_test_exe).step);
        test_step.dependOn(&b.addRunArtifact(zoom_sources_test_exe).step);
    }
}
