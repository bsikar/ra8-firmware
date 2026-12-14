//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `ra8_ota`. CMake consumes the
//! installed static library through the unchanged `inc/ra8_ota.h` and
//! `src/ra8_ota_internal.h`; the `test` step covers the pure scanners, the
//! parsing membrane and the orchestration/verify state machine.
//!
//! No build options: nothing in this cluster is configured at compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");

    const update_dep = b.dependency("ra8_update", .{
        .target = target,
        .optimize = optimize,
    });
    const update_err = update_dep.module("err");
    const update_pipeline = update_dep.module("pipeline");
    const update_session = update_dep.module("session");
    const update_bundle = update_dep.module("bundle");

    // The orchestration membrane imports the parsing one and the shared
    // pipeline adapter (`ota_pipeline.zig` via relative import), so this single
    // root pulls every exported symbol of the library into one archive without
    // duplicate ra8_update_* exports.
    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
        .root_source_file = b.path("src/ra8_ota_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    library_module.addImport("err", update_err);
    library_module.addImport("pipeline", update_pipeline);
    library_module.addImport("session", update_session);
    library_module.addImport("bundle", update_bundle);

    const library = b.addLibrary(.{
        .name = "ra8_ota",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    // The weak `ra8_ota_system_reset_hook` default must be its own archive
    // member, or the call in `ra8_ota_commit_and_reboot` resolves to it inside
    // the same object and a strong override in the image stops being reached.
    const reset_hook_object = b.addObject(.{
        .name = "ra8_ota_reset_hook",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/reset_hook.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    library.root_module.addObject(reset_hook_object);
    const core_dep = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    });
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
        .root_source_file = b.path("src/ra8_ota_parse_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const orchestration_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_core", .module = core_mod }},
        .root_source_file = b.path("src/ra8_ota_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    orchestration_module.addImport("err", update_err);
    orchestration_module.addImport("pipeline", update_pipeline);
    orchestration_module.addImport("session", update_session);
    orchestration_module.addImport("bundle", update_bundle);

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const orchestration_test_module = b.createModule(.{
        .root_source_file = b.path("tests/orchestration_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    orchestration_test_module.addImport("abi", orchestration_module);
    orchestration_test_module.addImport("pipeline", update_pipeline);
    orchestration_test_module.addImport("bundle", update_bundle);
    const orchestration_tests = b.addTest(.{ .root_module = orchestration_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_orchestration_tests = b.addRunArtifact(orchestration_tests);
    const test_step = b.step("test", "Run Zig ra8_ota tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_orchestration_tests.step);

    if (target.result.os.tag != .freestanding) {
        const ota_hdr = b.addWriteFiles().add("ota_bundle_abi_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "ra8_bundle.h"
            \\#include "ra8_err.h"
            \\#include "ra8_ota.h"
            \\
        );
        const ota_translator: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = ota_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .default_init = true,
        });
        ota_translator.defineCMacro("static_assert", "_Static_assert");
        ota_translator.defineCMacro("alignas", "_Alignas");
        ota_translator.defineCMacro("nullptr", "((void*)0)");
        ota_translator.addIncludePath(b.path("inc"));
        ota_translator.addIncludePath(core_dep.artifact("ra8_core").getEmittedIncludeTree());
        ota_translator.addIncludePath(update_dep.artifact("ra8_update").getEmittedIncludeTree());

        const ota_abi_mod = b.createModule(.{
            .root_source_file = b.path("tests/ota_bundle_abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        ota_abi_mod.addImport("c", ota_translator.mod);
        ota_abi_mod.linkLibrary(library);
        const ota_abi_test = b.addTest(.{ .root_module = ota_abi_mod });
        test_step.dependOn(&b.addRunArtifact(ota_abi_test).step);
    }
}
