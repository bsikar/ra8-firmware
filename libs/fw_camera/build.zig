//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the `fw_camera` facade and its backends: the fixed-frame
//! memory source, the CEU capture source, the JPEG passthrough codec, and
//! the software-JPEG codec.
//!
//! The archive root is `src/root.zig`: the facade and each backend live in
//! separate files, so each needs an explicit reference to reach the archive.
//!
//! No build options. Link-time seams are `fw_jpeg_sw_encode` (`libs/fw_jpeg`)
//! and the Ring-3 CEU HAL plus cache/delay hooks (`ra8_hal`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const jpeg_mod = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).module("fw_jpeg");
    const ov5640_mod = b.dependency("fw_ov5640", .{ .target = target, .optimize = optimize }).module("fw_ov5640");
    const cam_facade_mod = b.addModule("fw_camera", .{
        .root_source_file = b.path("src/fw_camera.zig"),
        .target = target,
        .optimize = optimize,
    });
    const cam_imports = &[_]std.Build.Module.Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "fw_jpeg", .module = jpeg_mod },
        .{ .name = "fw_ov5640", .module = ov5640_mod },
        .{ .name = "fw_camera", .module = cam_facade_mod },
    };

    _ = b.addModule("camera_abi_types", .{
        .root_source_file = b.path("src/abi_types.zig"),
    });

    // Keep the public C entry points and each backend in separate archive
    // members. This lets the system linker pull only the adapter(s) an
    // application actually uses; a monolithic root made capture-only apps
    // retain the software JPEG encoder and its 200+ KiB static scratch.
    const library_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "fw_camera",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const archive_roots = [_][]const u8{
        "src/camera.zig",
        "src/source_memory.zig",
        "src/codec_passthrough.zig",
        "src/codec_jpeg_sw.zig",
    };
    for (archive_roots) |root| {
        const module = b.createModule(.{
            .imports = cam_imports,
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        const object = b.addObject(.{
            .name = std.fs.path.stem(root),
            .root_module = module,
        });
        library.root_module.addObject(object);
    }
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const facade_module = b.createModule(.{
        .root_source_file = b.path("src/camera.zig"),
        .target = target,
        .optimize = optimize,
    });
    // One module root re-exporting the facade and every backend, so the ABI
    // membrane is compiled once per test binary.
    const backends_module = b.createModule(.{
        .imports = cam_imports,
        .root_source_file = b.path("src/backends.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("facade", facade_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const backends_test_module = b.createModule(.{
        .root_source_file = b.path("tests/backends_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    backends_test_module.addImport("camera", backends_module);
    const backends_tests = b.addTest(.{ .root_module = backends_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_backends_tests = b.addRunArtifact(backends_tests);
    const test_step = b.step("test", "Run Zig fw_camera tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_backends_tests.step);

    const abi_types_mod = b.createModule(.{
        .root_source_file = b.path("src/abi_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const source_memory_mod = b.createModule(.{
        .root_source_file = b.path("src/source_memory.zig"),
        .target = target,
        .optimize = optimize,
    });
    const codec_passthrough_mod = b.createModule(.{
        .root_source_file = b.path("src/codec_passthrough.zig"),
        .target = target,
        .optimize = optimize,
    });
    for ([_]*std.Build.Module{ cam_facade_mod, abi_types_mod, facade_module, source_memory_mod, codec_passthrough_mod }) |m| {
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m })).step);
    }
}
