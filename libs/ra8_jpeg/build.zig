//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_jpeg`.
//!
//! Two of the library's seams are Zig: the `ra8_imgdec` backend and
//! the baseline encoder and the decoder. No C implementation
//! is left in this library, so the archive's root is `src/root.zig`, which
//! exists only to pull the three ABI membranes in.
//!
//! The decision units are declared as modules here and imported by name
//! rather than by relative path, so the same declarations wire both the
//! archive and the tests and no file belongs to two modules.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

/// The encoder's decision units, each with the units it depends on. Declared
/// bottom-up so a dependency is always already built when it is wired.
const internal_modules = [_]struct { name: []const u8, deps: []const []const u8 }{
    .{ .name = "spec", .deps = &.{} },
    .{ .name = "dct", .deps = &.{"spec"} },
    .{ .name = "quant", .deps = &.{"spec"} },
    .{ .name = "color", .deps = &.{"spec"} },
    .{ .name = "sampling", .deps = &.{"spec"} },
    .{ .name = "huffman", .deps = &.{"spec"} },
    .{ .name = "sink", .deps = &.{"spec"} },
    .{ .name = "headers", .deps = &.{ "spec", "huffman", "sink" } },
    .{ .name = "entropy", .deps = &.{ "spec", "dct", "quant", "huffman", "sink" } },
    .{ .name = "bitreader", .deps = &.{"spec"} },
    .{ .name = "huffdec", .deps = &.{"spec"} },
    .{ .name = "idct", .deps = &.{ "spec", "dct" } },
    .{ .name = "ycc", .deps = &.{"spec"} },
    .{ .name = "dims", .deps = &.{"spec"} },
    .{ .name = "dec_ctx", .deps = &.{ "spec", "huffdec" } },
    .{ .name = "segments", .deps = &.{ "spec", "dec_ctx" } },
    .{ .name = "dispatch", .deps = &.{ "spec", "dec_ctx", "segments" } },
    .{ .name = "block", .deps = &.{ "spec", "bitreader", "dec_ctx", "huffdec", "idct", "ycc" } },
    .{ .name = "mcu", .deps = &.{ "spec", "bitreader", "block", "dec_ctx" } },
    .{ .name = "whole", .deps = &.{ "spec", "bitreader", "dec_ctx", "dispatch", "mcu", "ycc" } },
    .{ .name = "stream", .deps = &.{ "spec", "bitreader", "dec_ctx", "dispatch", "mcu", "ycc" } },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");

    var built = std.StringHashMap(*std.Build.Module).init(b.allocator);
    for (internal_modules) |entry| {
        const module = b.createModule(.{
            .root_source_file = b.path(b.fmt("src/internal/{s}.zig", .{entry.name})),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        for (entry.deps) |dep| module.addImport(dep, built.get(dep).?);
        built.put(entry.name, module) catch @panic("OOM");
    }

    const imgdec_mod = b.dependency("ra8_imgdec", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_imgdec");
    const jpeg_mod = b.addModule("ra8_jpeg", .{
        .root_source_file = b.path("src/ra8_jpeg.zig"),
        .target = target,
        .optimize = optimize,
    });
    jpeg_mod.addImport("ra8_imgdec", imgdec_mod);

    const root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    for (internal_modules) |entry| root_module.addImport(entry.name, built.get(entry.name).?);
    root_module.addImport("ra8_core", core_mod);

    const library = b.addLibrary(.{
        .name = "ra8_jpeg",
        .linkage = .static,
        .root_module = root_module,
    });
    // The host C test executables are linked by the system toolchain, not by
    // `zig cc`, so nothing else on that link line provides Zig's runtime
    // helpers. Without this the archive leaves `__zig_probe_stack` undefined.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_jpeg tests");

    const policy_module = b.createModule(.{
        .root_source_file = b.path("src/internal/imgdec.zig"),
        .target = target,
        .optimize = optimize,
    });
    const imgdec_test_module = b.createModule(.{
        .root_source_file = b.path("tests/imgdec_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    imgdec_test_module.addImport("policy", policy_module);
    const imgdec_tests = b.addTest(.{ .root_module = imgdec_test_module });
    test_step.dependOn(&b.addRunArtifact(imgdec_tests).step);

    const encoder_test_module = b.createModule(.{
        .root_source_file = b.path("tests/encode_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    for ([_][]const u8{ "spec", "dct", "quant", "huffman", "sink", "entropy" }) |name| {
        encoder_test_module.addImport(name, built.get(name).?);
    }
    const encoder_tests = b.addTest(.{ .root_module = encoder_test_module });
    test_step.dependOn(&b.addRunArtifact(encoder_tests).step);

    const decoder_test_module = b.createModule(.{
        .root_source_file = b.path("tests/decode_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    for ([_][]const u8{
        "spec", "bitreader", "huffdec",  "idct",     "ycc",
        "dims", "dec_ctx",   "segments", "dispatch", "block",
        "mcu",  "whole",     "stream",
    }) |name| {
        decoder_test_module.addImport(name, built.get(name).?);
    }
    const decoder_tests = b.addTest(.{ .root_module = decoder_test_module });
    test_step.dependOn(&b.addRunArtifact(decoder_tests).step);
}
