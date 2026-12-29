//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_app`: the app registry core, `.fwapp` container
//! format, admission gate, and pure-Zig module API.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    _ = b.addModule("fw_app", .{
        .root_source_file = b.path("src/fw_app.zig"),
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
    });
    _ = b.addModule("module_pack", .{ .root_source_file = b.path("src/internal/module_pack.zig") });
    _ = b.addModule("test_key", .{ .root_source_file = b.path("tools/test_key.zig") });
    _ = b.addModule("appimg_verify", .{ .root_source_file = b.path("src/internal/appimg_verify.zig") });
    _ = b.addModule("ed25519_backend", .{ .root_source_file = b.path("src/internal/ed25519_backend.zig") });
    _ = b.addModule("app_resident", .{ .root_source_file = b.path("src/internal/app_resident.zig") });
    _ = b.addModule("app_api", .{ .root_source_file = b.path("src/internal/api/module.zig") });
    _ = b.addModule("package_v3", .{ .root_source_file = b.path("src/internal/package_v3.zig") });
    _ = b.addModule("syscall_abi", .{ .root_source_file = b.path("src/internal/syscall_abi.zig") });
    _ = b.addModule("slot_installer", .{ .root_source_file = b.path("src/internal/slot_installer.zig") });
    _ = b.addModule("watchdog_supervisor", .{ .root_source_file = b.path("src/internal/watchdog_supervisor.zig") });
    _ = b.addModule("app_runtime", .{ .root_source_file = b.path("src/internal/app_runtime.zig") });

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_app.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "fw_app",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(library);

    // Pack a module binary into a signed `.fwapp` (RA8FW-474). The tool
    // runs on the build machine whatever this library is built for.
    const pack_tool = b.addExecutable(.{
        .name = "fwapp_pack",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/fwapp_pack.zig"),
            .target = b.graph.host,
            .optimize = optimize,
        }),
    });
    pack_tool.root_module.addImport("module_pack", b.createModule(.{
        .root_source_file = b.path("src/internal/module_pack.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    }));
    b.installArtifact(pack_tool);

    const test_step = b.step("test", "Run Zig fw_app tests");

    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_app.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_module })).step);

    const appimg_pack_test_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/appimg_pack.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (.{
        "src/internal/root.zig",
        "src/internal/appimg.zig",
        "src/internal/appimg_verify.zig",
        "src/internal/appimg_pack.zig",
        "src/internal/txm_preamble.zig",
        "src/internal/module_pack.zig",
        "src/internal/app_api.zig",
        "src/internal/ed25519_backend.zig",
        "src/internal/package_v3.zig",
        "src/internal/syscall_abi.zig",
        "src/internal/slot_installer.zig",
        "src/internal/watchdog_supervisor.zig",
        "src/internal/app_runtime.zig",
    }) |src_path| {
        const unit_mod = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        if (std.mem.eql(u8, src_path, "src/internal/ed25519_backend.zig")) {
            unit_mod.addImport("appimg_pack", appimg_pack_test_mod);
        }
        const unit = b.addTest(.{
            .root_module = unit_mod,
        });
        test_step.dependOn(&b.addRunArtifact(unit).step);
    }

    // The tool must at least build on every test run.
    test_step.dependOn(&pack_tool.step);
}
