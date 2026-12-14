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

const base_c_flags = [_][]const u8{
    "-std=gnu23",
    "-Wall",
    "-Wextra",
    "-Werror",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const core_artifact = if (is_freestanding) "ra8_core" else "ra8_core_zig";
    const core_lib = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact(core_artifact);
    const display_pal_lib = b.dependency("ra8_display_pal", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_display_pal");
    const gfx_lib = b.dependency("ra8_gfx", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_gfx");
    const hal_lib = b.dependency("ra8_hal", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_hal");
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
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const smoke_files = b.addWriteFiles();
    const smoke_c = smoke_files.add("ereader_header_smoke.c",
        \\#include "er_lowpower.h"
        \\#include "er_ns_nsc_guard.h"
        \\#include "er_panel.h"
        \\#include "er_render_accel.h"
        \\
        \\int ra8_ereader_header_smoke_symbol(void) {
        \\    uint32_t g = er_ns_nsc_enter();
        \\    er_ns_nsc_exit(g);
        \\    return (int)(sizeof(er_panel_state_t) + sizeof(er_lp_ctx_t) +
        \\                 sizeof(er_render_accel_t) + g);
        \\}
        \\
    );
    const smoke_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    if (!is_freestanding) smoke_mod.link_libc = true;
    smoke_mod.addIncludePath(library.getEmittedIncludeTree());
    smoke_mod.addIncludePath(core_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(display_pal_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(gfx_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(hal_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(b.path("../../../../libs/ra8_core/inc"));
    smoke_mod.addIncludePath(b.path("../../../../libs/ra8_display_pal/inc"));
    smoke_mod.addIncludePath(b.path("../../../../libs/ra8_gfx/inc"));
    smoke_mod.addIncludePath(b.path("../../../../libs/ra8_hal/inc"));
    smoke_mod.addIncludePath(b.path("../../../../soc/ra8/inc"));
    smoke_mod.addCSourceFile(.{
        .file = smoke_c,
        .flags = &base_c_flags,
    });
    const smoke_obj = b.addObject(.{
        .name = "ereader_header_smoke",
        .root_module = smoke_mod,
    });

    const test_step = b.step("test", "Build ereader Zig library, verify headers, and run Zig unit tests");
    test_step.dependOn(&library.step);
    test_step.dependOn(&smoke_obj.step);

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
