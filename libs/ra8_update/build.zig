//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_update`: the shared stage/verify/commit/rollback
//! pipeline seam and signed N-image bundle (`"RA8U"`) container core.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const err_mod = b.addModule("err", .{
        .root_source_file = b.path("src/internal/err.zig"),
        .target = target,
        .optimize = optimize,
    });

    const pipeline_mod = b.addModule("pipeline", .{
        .root_source_file = b.path("src/internal/pipeline.zig"),
        .target = target,
        .optimize = optimize,
    });
    pipeline_mod.addImport("err", err_mod);

    const session_mod = b.addModule("session", .{
        .root_source_file = b.path("src/internal/session.zig"),
        .target = target,
        .optimize = optimize,
    });
    session_mod.addImport("err", err_mod);
    session_mod.addImport("pipeline", pipeline_mod);

    const bundle_mod = b.addModule("bundle", .{
        .root_source_file = b.path("src/internal/bundle.zig"),
        .target = target,
        .optimize = optimize,
    });
    bundle_mod.addImport("err", err_mod);
    bundle_mod.addImport("pipeline", pipeline_mod);
    bundle_mod.addImport("session", session_mod);

    const reconcile_mod = b.addModule("reconcile", .{
        .root_source_file = b.path("src/internal/reconcile.zig"),
        .target = target,
        .optimize = optimize,
    });
    reconcile_mod.addImport("err", err_mod);
    reconcile_mod.addImport("bundle", bundle_mod);

    const abi_mod = b.createModule(.{
        .root_source_file = b.path("src/update_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_mod.addImport("err", err_mod);
    abi_mod.addImport("pipeline", pipeline_mod);
    abi_mod.addImport("session", session_mod);

    const bundle_abi_mod = b.createModule(.{
        .root_source_file = b.path("src/bundle_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    bundle_abi_mod.addImport("err", err_mod);
    bundle_abi_mod.addImport("pipeline", pipeline_mod);
    bundle_abi_mod.addImport("session", session_mod);
    bundle_abi_mod.addImport("bundle", bundle_mod);
    bundle_abi_mod.addImport("update_abi", abi_mod);

    const reconcile_abi_mod = b.createModule(.{
        .root_source_file = b.path("src/reconcile_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    reconcile_abi_mod.addImport("err", err_mod);
    reconcile_abi_mod.addImport("bundle", bundle_mod);
    reconcile_abi_mod.addImport("reconcile", reconcile_mod);

    const root_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_mod.addImport("update_abi", abi_mod);
    root_mod.addImport("bundle_abi", bundle_abi_mod);
    root_mod.addImport("reconcile_abi", reconcile_abi_mod);

    const library = b.addLibrary(.{
        .name = "ra8_update",
        .linkage = .static,
        .root_module = root_mod,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const pipeline_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/pipeline_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    pipeline_test_mod.addImport("err", err_mod);
    pipeline_test_mod.addImport("pipeline", pipeline_mod);
    const pipeline_tests = b.addTest(.{ .root_module = pipeline_test_mod });

    const bundle_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/bundle_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    bundle_test_mod.addImport("err", err_mod);
    bundle_test_mod.addImport("pipeline", pipeline_mod);
    bundle_test_mod.addImport("bundle", bundle_mod);
    const bundle_tests = b.addTest(.{ .root_module = bundle_test_mod });

    const reconcile_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/reconcile_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    reconcile_test_mod.addImport("err", err_mod);
    reconcile_test_mod.addImport("bundle", bundle_mod);
    reconcile_test_mod.addImport("reconcile", reconcile_mod);
    const reconcile_tests = b.addTest(.{ .root_module = reconcile_test_mod });

    const test_step = b.step("test", "Run Zig and C ra8_update tests");
    test_step.dependOn(&b.addRunArtifact(pipeline_tests).step);
    test_step.dependOn(&b.addRunArtifact(bundle_tests).step);
    test_step.dependOn(&b.addRunArtifact(reconcile_tests).step);

    if (target.result.os.tag != .freestanding) {
        const upd_hdr = b.addWriteFiles().add("update_abi_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "ra8_bundle.h"
            \\#include "ra8_err.h"
            \\#include "ra8_reconcile.h"
            \\#include "ra8_update.h"
            \\
        );
        const upd_translator: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = upd_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .default_init = true,
        });
        upd_translator.defineCMacro("static_assert", "_Static_assert");
        upd_translator.defineCMacro("alignas", "_Alignas");
        upd_translator.defineCMacro("alignof", "_Alignof");
        upd_translator.defineCMacro("nullptr", "((void*)0)");
        upd_translator.addIncludePath(b.path("inc"));
        upd_translator.addIncludePath(b.path("../ra8_core/inc"));

        const upd_abi_mod = b.createModule(.{
            .root_source_file = b.path("tests/update_abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        upd_abi_mod.addImport("c", upd_translator.mod);
        upd_abi_mod.linkLibrary(library);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = upd_abi_mod })).step);
    }
}
