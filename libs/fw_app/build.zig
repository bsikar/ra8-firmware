//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_app`: the app registry core, `.ra8app` container
//! format, admission gate, and exported exported API.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    _ = b.addModule("fw_app", .{ .root_source_file = b.path("src/internal/root.zig") });
    _ = b.addModule("module_pack", .{ .root_source_file = b.path("src/internal/module_pack.zig") });
    _ = b.addModule("test_key", .{ .root_source_file = b.path("tools/test_key.zig") });
    _ = b.addModule("appimg_verify", .{ .root_source_file = b.path("src/internal/appimg_verify.zig") });
    _ = b.addModule("ed25519_backend", .{ .root_source_file = b.path("src/internal/ed25519_backend.zig") });
    _ = b.addModule("app_resident", .{ .root_source_file = b.path("src/internal/app_resident.zig") });
    _ = b.addModule("app_api", .{ .root_source_file = b.path("src/internal/api/module.zig") });
    _ = b.addModule("package_v3", .{ .root_source_file = b.path("src/internal/package_v3.zig") });
    _ = b.addModule("syscall_compat", .{ .root_source_file = b.path("src/internal/syscall_compat.zig") });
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

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_app.zig"),
        .target = target,
        .optimize = optimize,
    });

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

    const appimg_module = b.createModule(.{
        .root_source_file = b.path("src/internal/appimg.zig"),
        .target = target,
        .optimize = optimize,
    });
    const appimg_verify_module = b.createModule(.{
        .root_source_file = b.path("src/internal/appimg_verify.zig"),
        .target = target,
        .optimize = optimize,
    });

    const appimg_test_module = b.createModule(.{
        .root_source_file = b.path("tests/appimg_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    appimg_test_module.addImport("appimg", appimg_module);
    const appimg_tests = b.addTest(.{ .root_module = appimg_test_module });

    const appimg_verify_test_module = b.createModule(.{
        .root_source_file = b.path("tests/appimg_verify_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    appimg_verify_test_module.addImport("appimg_verify", appimg_verify_module);
    const appimg_verify_tests = b.addTest(.{ .root_module = appimg_verify_test_module });

    const appimg_pack_module = b.createModule(.{
        .root_source_file = b.path("src/internal/appimg_pack.zig"),
        .target = target,
        .optimize = optimize,
    });
    const appimg_pack_test_module = b.createModule(.{
        .root_source_file = b.path("tests/appimg_pack_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    appimg_pack_test_module.addImport("appimg_pack", appimg_pack_module);
    const appimg_pack_tests = b.addTest(.{ .root_module = appimg_pack_test_module });

    // A ThreadX module binary into a signed `.ra8app` (RA8FW-474). The tool
    // runs on the build machine whatever this library is built for.
    const module_pack_module = b.createModule(.{
        .root_source_file = b.path("src/internal/module_pack.zig"),
        .target = target,
        .optimize = optimize,
    });
    const pack_tool = b.addExecutable(.{
        .name = "ra8app_pack",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ra8app_pack.zig"),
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

    var module_pack_tests: [2]*std.Build.Step.Compile = undefined;
    inline for (.{ "tests/txm_preamble_test.zig", "tests/module_pack_test.zig" }, 0..) |path, index| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("module_pack", module_pack_module);
        module_pack_tests[index] = b.addTest(.{ .root_module = test_module });
    }

    // `fw_app_api_t`, the calls a module makes into the resident image
    // (RA8FW-294): the module's shims and the kernel's checked dispatch.
    const app_api_module = b.createModule(.{
        .root_source_file = b.path("src/internal/app_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    var app_api_tests: [2]*std.Build.Step.Compile = undefined;
    inline for (.{ "tests/app_api_test.zig", "tests/app_api_refusal_test.zig" }, 0..) |path, index| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("app_api", app_api_module);
        app_api_tests[index] = b.addTest(.{ .root_module = test_module });
    }

    // The production Ed25519 verify backend (RA8FW-291), tested through the
    // packer: signed in, admitted; tampered, unsigned and wrong-key refused.
    const ed25519_backend_test_module = b.createModule(.{
        .root_source_file = b.path("tests/ed25519_backend_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ed25519_backend_test_module.addImport("appimg_pack", appimg_pack_module);
    ed25519_backend_test_module.addImport("ed25519_backend", b.createModule(.{
        .root_source_file = b.path("src/internal/ed25519_backend.zig"),
        .target = target,
        .optimize = optimize,
    }));
    const ed25519_backend_tests = b.addTest(.{ .root_module = ed25519_backend_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_appimg_tests = b.addRunArtifact(appimg_tests);
    const run_appimg_verify_tests = b.addRunArtifact(appimg_verify_tests);
    const run_appimg_pack_tests = b.addRunArtifact(appimg_pack_tests);
    const test_step = b.step("test", "Run Zig fw_app tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_appimg_tests.step);
    test_step.dependOn(&run_appimg_verify_tests.step);
    test_step.dependOn(&run_appimg_pack_tests.step);
    test_step.dependOn(&b.addRunArtifact(ed25519_backend_tests).step);
    for (module_pack_tests) |compile| test_step.dependOn(&b.addRunArtifact(compile).step);
    for (app_api_tests) |compile| test_step.dependOn(&b.addRunArtifact(compile).step);
    // Extended v3 package, syscall ABI skew, dual-slot installer, watchdog
    // supervisor, and lifecycle integration suites (RA8FW-1803..1809).
    const app_runtime_module = b.createModule(.{
        .root_source_file = b.path("src/internal/app_runtime.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline for (.{
        "src/internal/package_v3.zig",
        "src/internal/syscall_compat.zig",
        "src/internal/slot_installer.zig",
        "src/internal/watchdog_supervisor.zig",
    }) |src_path| {
        const unit = b.addTest(.{
            .root_module = b.createModule(.{
                .root_source_file = b.path(src_path),
                .target = target,
                .optimize = optimize,
            }),
        });
        test_step.dependOn(&b.addRunArtifact(unit).step);
    }
    inline for (.{
        "tests/abi_version_skew_test.zig",
        "tests/app_lifecycle_integration_test.zig",
    }) |test_path| {
        const tm = b.createModule(.{
            .root_source_file = b.path(test_path),
            .target = target,
            .optimize = optimize,
        });
        tm.addImport("app_runtime", app_runtime_module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tm })).step);
    }

    // The tool must at least build on every test run.
    test_step.dependOn(&pack_tool.step);
}
