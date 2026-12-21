//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_update`: the shared stage/verify/commit/rollback
//! pipeline seam and signed N-image bundle (`"RA8U"`) container core.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;

    const err_mod = pb.addModule("err", .{
        .root_source_file = pb.path("src/internal/err.zig"),
        .target = target,
        .optimize = optimize,
    });

    const pipeline_mod = pb.addModule("pipeline", .{
        .root_source_file = pb.path("src/internal/pipeline.zig"),
        .target = target,
        .optimize = optimize,
    });
    pipeline_mod.addImport("err", err_mod);

    const session_mod = pb.addModule("session", .{
        .root_source_file = pb.path("src/internal/session.zig"),
        .target = target,
        .optimize = optimize,
    });
    session_mod.addImport("err", err_mod);
    session_mod.addImport("pipeline", pipeline_mod);

    const bundle_mod = pb.addModule("bundle", .{
        .root_source_file = pb.path("src/internal/bundle.zig"),
        .target = target,
        .optimize = optimize,
    });
    bundle_mod.addImport("err", err_mod);
    bundle_mod.addImport("pipeline", pipeline_mod);
    bundle_mod.addImport("session", session_mod);

    const reconcile_mod = pb.addModule("reconcile", .{
        .root_source_file = pb.path("src/internal/reconcile.zig"),
        .target = target,
        .optimize = optimize,
    });
    reconcile_mod.addImport("err", err_mod);
    reconcile_mod.addImport("bundle", bundle_mod);

    const abi_mod = b.createModule(.{
        .root_source_file = pb.path("src/update.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_mod.addImport("err", err_mod);
    abi_mod.addImport("pipeline", pipeline_mod);
    abi_mod.addImport("session", session_mod);

    const bundle_abi_mod = b.createModule(.{
        .root_source_file = pb.path("src/bundle.zig"),
        .target = target,
        .optimize = optimize,
    });
    bundle_abi_mod.addImport("err", err_mod);
    bundle_abi_mod.addImport("pipeline", pipeline_mod);
    bundle_abi_mod.addImport("session", session_mod);
    bundle_abi_mod.addImport("bundle", bundle_mod);
    bundle_abi_mod.addImport("update_api", abi_mod);

    const reconcile_abi_mod = b.createModule(.{
        .root_source_file = pb.path("src/reconcile.zig"),
        .target = target,
        .optimize = optimize,
    });
    reconcile_abi_mod.addImport("err", err_mod);
    reconcile_abi_mod.addImport("bundle", bundle_mod);
    reconcile_abi_mod.addImport("reconcile", reconcile_mod);

    const root_mod = pb.addModule("fw_update", .{
        .root_source_file = pb.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    root_mod.addImport("update_api", abi_mod);
    root_mod.addImport("bundle_api", bundle_abi_mod);
    root_mod.addImport("reconcile_api", reconcile_abi_mod);

    const library = pb.addLibrary(.{
        .name = "fw_update",
        .linkage = .static,
        .root_module = root_mod,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const pipeline_test_mod = b.createModule(.{
        .root_source_file = pb.path("tests/pipeline_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    pipeline_test_mod.addImport("err", err_mod);
    pipeline_test_mod.addImport("pipeline", pipeline_mod);
    const pipeline_tests = b.addTest(.{ .root_module = pipeline_test_mod });

    const bundle_tests = b.addTest(.{ .root_module = bundle_mod });

    const reconcile_test_mod = b.createModule(.{
        .root_source_file = pb.path("tests/reconcile_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    reconcile_test_mod.addImport("err", err_mod);
    reconcile_test_mod.addImport("bundle", bundle_mod);
    reconcile_test_mod.addImport("reconcile", reconcile_mod);
    const reconcile_tests = b.addTest(.{ .root_module = reconcile_test_mod });

    const test_step = pb.addStep("test", "Run Zig and C fw_update tests");
    test_step.dependOn(&b.addRunArtifact(pipeline_tests).step);
    test_step.dependOn(&b.addRunArtifact(bundle_tests).step);
    test_step.dependOn(&b.addRunArtifact(reconcile_tests).step);

    if (target.result.os.tag != .freestanding) {
        const upd_abi_mod = b.createModule(.{
            .root_source_file = pb.path("tests/update_abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        upd_abi_mod.addImport("err", err_mod);
        upd_abi_mod.addImport("pipeline", pipeline_mod);
        upd_abi_mod.addImport("session", session_mod);
        upd_abi_mod.addImport("bundle", bundle_mod);
        upd_abi_mod.addImport("reconcile", reconcile_mod);
        upd_abi_mod.addImport("fw_update", root_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = upd_abi_mod })).step);
    }
}
