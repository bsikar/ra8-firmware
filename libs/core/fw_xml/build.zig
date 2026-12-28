//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_xml`: pure-Zig strict XML pull reader module (no static archive).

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

    const test_step = b.step("test", "Run Zig fw_xml reader tests");

    const reader_test_mod = b.createModule(.{
        .root_source_file = b.path("src/xml_reader.zig"),
        .target = target,
        .optimize = optimize,
    });
    reader_test_mod.addImport("fw_core", core_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = reader_test_mod })).step);

    const decode_test_mod = b.createModule(.{
        .root_source_file = b.path("src/xml_decode.zig"),
        .target = target,
        .optimize = optimize,
    });
    decode_test_mod.addImport("fw_core", core_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = decode_test_mod })).step);

    const xml_inline_test_mod = b.createModule(.{
        .root_source_file = b.path("src/xml.zig"),
        .target = target,
        .optimize = optimize,
    });
    xml_inline_test_mod.addImport("fw_core", core_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = xml_inline_test_mod })).step);

    const xml_compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/xml_c.zig"),
        .target = target,
        .optimize = optimize,
    });
    xml_compat_test_mod.addImport("fw_xml", xml_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = xml_compat_test_mod })).step);
}
