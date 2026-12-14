//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the `ra8_camera` facade and every
//! backend behind it: the fixed-frame memory source, the CEU capture source,
//! the JPEG passthrough codec, and the software-JPEG codec. CMake consumes the
//! installed static library through the unchanged `inc/ra8_camera*.h` C ABI.
//!
//! The archive root is `src/root.zig`: the facade and each backend live in
//! separate files, so each needs an explicit reference to reach the archive.
//!
//! No build options. The link-time seams are `ra8_jpeg_sw_encode`, supplied by
//! `libs/ra8_jpeg` on every target, and the Ring-3 CEU HAL plus cache and delay
//! calls the capture source makes, supplied by `ra8_core_hal`; both were the
//! same seams the C backends relied on.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const jpeg_mod = b.dependency("ra8_jpeg", .{ .target = target, .optimize = optimize }).module("ra8_jpeg");
    const ov5640_mod = b.dependency("ra8_ov5640", .{ .target = target, .optimize = optimize }).module("ra8_ov5640");
    const cam_facade_mod = b.addModule("ra8_camera", .{
        .root_source_file = b.path("src/ra8_camera.zig"),
        .target = target,
        .optimize = optimize,
    });
    const cam_imports = &[_]std.Build.Module.Import{
        .{ .name = "ra8_core", .module = core_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
        .{ .name = "ra8_jpeg", .module = jpeg_mod },
        .{ .name = "ra8_ov5640", .module = ov5640_mod },
        .{ .name = "ra8_camera", .module = cam_facade_mod },
    };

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
        .name = "ra8_camera",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;

    const archive_roots = [_][]const u8{
        "src/ra8_camera_abi.zig",
        "src/source_memory.zig",
        "src/source_ceu.zig",
        "src/ov5640_open.zig",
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
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const facade_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_camera_abi.zig"),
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

    // The CEU backend gets its own test module: its binary exports the C
    // symbols of the modelled peripheral, which must not be linked into the
    // other test binaries.
    const source_ceu_module = b.createModule(.{
        .imports = cam_imports,
            .root_source_file = b.path("src/source_ceu.zig"),
        .target = target,
        .optimize = optimize,
    });
    const source_ceu_test_module = b.createModule(.{
        .root_source_file = b.path("tests/source_ceu_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    source_ceu_test_module.addImport("source_ceu", source_ceu_module);
    const source_ceu_tests = b.addTest(.{ .root_module = source_ceu_test_module });

    const ov5640_open_module = b.createModule(.{
        .imports = cam_imports,
            .root_source_file = b.path("src/ov5640_open.zig"),
        .target = target,
        .optimize = optimize,
    });
    const ov5640_open_test_module = b.createModule(.{
        .root_source_file = b.path("tests/ov5640_open_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ov5640_open_test_module.addImport("ov5640_open", ov5640_open_module);
    const ov5640_open_tests = b.addTest(.{ .root_module = ov5640_open_test_module });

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
    abi_test_module.addImport("facade", facade_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const backends_test_module = b.createModule(.{
        .root_source_file = b.path("tests/backends_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    backends_test_module.addImport("camera", backends_module);
    const backends_tests = b.addTest(.{ .root_module = backends_test_module });

    const run_source_ceu_tests = b.addRunArtifact(source_ceu_tests);
    const run_ov5640_open_tests = b.addRunArtifact(ov5640_open_tests);
    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_backends_tests = b.addRunArtifact(backends_tests);
    const test_step = b.step("test", "Run Zig ra8_camera tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_backends_tests.step);
    test_step.dependOn(&run_source_ceu_tests.step);
    test_step.dependOn(&run_ov5640_open_tests.step);
}
