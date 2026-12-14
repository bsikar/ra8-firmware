//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `ra8_app`. CMake consumes the
//! installed static library through the unchanged `inc/ra8_app.h`,
//! `inc/ra8_appimg.h` and `inc/ra8_appimg_verify.h` C ABIs; the `test` step
//! covers the registry core, the `.ra8app` format, the admission gate and the
//! ABI membrane.
//!
//! There is no build option here, deliberately: the C translation unit this
//! replaces took no `-D` of its own, so adding one would widen the library's
//! contract rather than port it.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");

    _ = b.addModule("module_pack", .{ .root_source_file = b.path("src/internal/module_pack.zig") });
    _ = b.addModule("test_key", .{ .root_source_file = b.path("tools/test_key.zig") });
    _ = b.addModule("appimg_verify", .{ .root_source_file = b.path("src/internal/appimg_verify.zig") });
    _ = b.addModule("ed25519_backend", .{ .root_source_file = b.path("src/internal/ed25519_backend.zig") });
    _ = b.addModule("app_resident", .{ .root_source_file = b.path("src/internal/app_resident.zig") });
    _ = b.addModule("app_api", .{ .root_source_file = b.path("src/internal/api/module.zig") });

    const library_module = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_core", .module = core_mod } },
        .root_source_file = b.path("src/ra8_app_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "ra8_app",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_core", .module = core_mod } },
        .root_source_file = b.path("src/ra8_app_abi.zig"),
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

    // `ra8_app_api_t`, the calls a module makes into the resident image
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
    const test_step = b.step("test", "Run Zig ra8_app tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_appimg_tests.step);
    test_step.dependOn(&run_appimg_verify_tests.step);
    test_step.dependOn(&run_appimg_pack_tests.step);
    test_step.dependOn(&b.addRunArtifact(ed25519_backend_tests).step);
    for (module_pack_tests) |compile| test_step.dependOn(&b.addRunArtifact(compile).step);
    for (app_api_tests) |compile| test_step.dependOn(&b.addRunArtifact(compile).step);
    // The tool must at least build on every test run.
    test_step.dependOn(&pack_tool.step);
}
