//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `apps/board/stand_alone/ereader`, exporting the portable
//! Zig implementations (`er_panel`, `er_lowpower`, `er_render_accel`) behind
//! their unchanged C headers for host unit tests and running native Zig unit
//! tests plus C header smoke compilation.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const ObjectSpec = struct {
    name: []const u8,
    src: []const u8,
};

const zig_objects = [_]ObjectSpec{
    .{ .name = "er_panel", .src = "src/er_panel.zig" },
    .{ .name = "er_lowpower", .src = "src/er_lowpower.zig" },
    .{ .name = "er_render_accel", .src = "src/er_render_accel.zig" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const zig_layout_mod = b.dependency("zig_layout", .{
        .target = target,
        .optimize = optimize,
    }).module("zig_layout");

    const types_mod = b.createModule(.{
        .root_source_file = b.path("src/er_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    for (zig_objects) |spec| {
        const obj_mod = b.createModule(.{
            .root_source_file = b.path(spec.src),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        obj_mod.addImport("er_types", types_mod);
        const obj = b.addObject(.{
            .name = spec.name,
            .root_module = obj_mod,
        });
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        library_module.addObject(obj);
    }

    const library = b.addLibrary(.{
        .name = "ereader",
        .linkage = .static,
        .root_module = library_module,
    });
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Build ereader Zig library, verify headers, and run Zig unit tests");
    test_step.dependOn(&library.step);

    if (!is_freestanding) {
        const zig_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/ereader_zig_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        zig_test_mod.addImport("er_types", types_mod);
        zig_test_mod.addImport("zig_layout", zig_layout_mod);
        zig_test_mod.linkLibrary(library);
        const zig_tests = b.addTest(.{
            .name = "ereader_zig_tests",
            .root_module = zig_test_mod,
        });
        test_step.dependOn(&b.addRunArtifact(zig_tests).step);
    }
}
