//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the zoom facade (`apps/shared_libs/zoom`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");
    const mem_mod = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).module("ra8_mem");
    const gfx_mod = b.dependency("ra8_gfx", .{ .target = target, .optimize = optimize }).module("ra8_gfx");
    const book_mod = b.dependency("book", .{ .target = target, .optimize = optimize }).module("book");

    const zoom_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
    });
    const book_src_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_book.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "book", .module = book_mod }, .{ .name = "ra8_core", .module = core_mod }},
    });
    const render_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_render.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_gfx", .module = gfx_mod }, .{ .name = "ra8_core", .module = core_mod }},
    });
    const tiles_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_tiles.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_mem", .module = mem_mod }, .{ .name = "ra8_core", .module = core_mod }},
    });
    const mem_src_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_mem.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
    });
    const popup_mod = b.createModule(.{
        .root_source_file = b.path("src/zoom_popup.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "ra8_gfx", .module = gfx_mod }, .{ .name = "ra8_core", .module = core_mod }},
    });

    const common_imports: []const std.Build.Module.Import = &.{
        .{ .name = "ra8_core", .module = core_mod },
        .{ .name = "ra8_mem", .module = mem_mod },
        .{ .name = "ra8_gfx", .module = gfx_mod },
        .{ .name = "book", .module = book_mod },
    };

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/zoom_abi.zig"),
        .target = target,
        .optimize = optimize,
        .imports = common_imports,
    });
    const library = b.addLibrary(.{
        .name = "zoom",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    _ = b.addModule("zoom", .{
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
    zoom_test_mod.addImport("zoom", zoom_mod);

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
    book_test_mod.addImport("book", book_src_mod);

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
}
