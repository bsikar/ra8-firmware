//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the `xml` reader: the decode
//! half (RA8FW-1157) and the markup scanner (RA8FW-1158) behind the
//! unchanged C headers in inc/. CMake consumes the installed static library
//! through those headers. Template: apps/shared_libs/compress/build.zig
//! (plain static library + host test step). The whole reader library,
//! DOCTYPE validator included (RA8FW-1206), is Zig: no C source remains.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_dep = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    });
    const core_lib = core_dep.artifact("ra8_core");
    const core_mod = core_dep.module("ra8_core");

    const xml_mod = b.addModule("xml", .{
        .root_source_file = b.path("src/xml.zig"),
        .target = target,
        .optimize = optimize,
    });
    xml_mod.addImport("ra8_core", core_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/xml_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addImport("ra8_core", core_mod);
    const library = b.addLibrary(.{
        .name = "xml_reader",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig xml reader tests");
    const sut_module = b.createModule(.{
        .root_source_file = b.path("src/xml_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    sut_module.addImport("ra8_core", core_mod);
    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/xml_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("xml_abi", sut_module);
    test_module.addIncludePath(b.path("src"));
    test_module.addIncludePath(library.getEmittedIncludeTree());
    test_module.addIncludePath(core_lib.getEmittedIncludeTree());
    test_module.link_libc = true;
    const xml_test = b.addTest(.{ .root_module = test_module });
    test_step.dependOn(&b.addRunArtifact(xml_test).step);
}
