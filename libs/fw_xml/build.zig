//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_xml` (strict XML pull reader archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_dep = b.dependency("fw_core", .{
        .target = target,
        .optimize = optimize,
    });
    const core_mod = core_dep.module("fw_core");

    const xml_mod = b.addModule("fw_xml", .{
        .root_source_file = b.path("src/xml.zig"),
        .target = target,
        .optimize = optimize,
    });
    xml_mod.addImport("fw_core", core_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/xml_reader.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addImport("fw_core", core_mod);
    const library = b.addLibrary(.{
        .name = "fw_xml",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_xml reader tests");

    const reader_test_mod = b.createModule(.{
        .root_source_file = b.path("src/xml_reader.zig"),
        .target = target,
        .optimize = optimize,
    });
    reader_test_mod.addImport("fw_core", core_mod);
    const reader_tests = b.addTest(.{ .root_module = reader_test_mod });
    test_step.dependOn(&b.addRunArtifact(reader_tests).step);

    const decode_test_mod = b.createModule(.{
        .root_source_file = b.path("src/xml_decode.zig"),
        .target = target,
        .optimize = optimize,
    });
    decode_test_mod.addImport("fw_core", core_mod);
    const decode_tests = b.addTest(.{ .root_module = decode_test_mod });
    test_step.dependOn(&b.addRunArtifact(decode_tests).step);

    const xml_inline_test_mod = b.createModule(.{
        .root_source_file = b.path("src/xml.zig"),
        .target = target,
        .optimize = optimize,
    });
    xml_inline_test_mod.addImport("fw_core", core_mod);
    const xml_inline_tests = b.addTest(.{ .root_module = xml_inline_test_mod });
    test_step.dependOn(&b.addRunArtifact(xml_inline_tests).step);

    const xml_compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/xml_c_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    xml_compat_test_mod.addImport("fw_xml", xml_mod);
    const xml_compat_tests = b.addTest(.{ .root_module = xml_compat_test_mod });
    test_step.dependOn(&b.addRunArtifact(xml_compat_tests).step);
}
