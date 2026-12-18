//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig book archive (RA8FW-1242, RA8FW-1244,
//! RA8FW-1248, RA8FW-1249, RA8FW-1250):
//! src/book_root.zig aggregates the ported TUs (book_stream_wire.zig, then
//! book_chunked.zig) so their C ABI exports land in the installed static
//! library. CMake consumes it through those symbol names; the remaining
//! book C TUs call them unchanged.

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
    const mem_mod = b.dependency("fw_mem", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_mem");
    const deflate_mod = b.dependency("fw_deflate", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_deflate");

    _ = b.addModule("fw_book_root", .{
        .root_source_file = b.path("src/book_root.zig"),
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_mem", .module = mem_mod },
        },
    });

    const book_api_mod = b.addModule("fw_book", .{
        .root_source_file = b.path("src/book_api.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_mem", .module = mem_mod },
        },
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/book_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_mem", .module = mem_mod },
        },
    });
    const library = b.addLibrary(.{
        .name = "fw_book",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    // Split functions and data so --gc-sections discards unused book_paged externs on ARM.
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig book archive tests");
    const suites = [_]struct { alias: []const u8, source: []const u8, root: []const u8, needs_deps: bool }{
        .{ .alias = "wire", .source = "src/book_stream_wire.zig", .root = "tests/book_stream_wire_test.zig", .needs_deps = false },
        .{ .alias = "chunked", .source = "src/book_chunked.zig", .root = "tests/book_chunked_test.zig", .needs_deps = false },
        .{ .alias = "validate", .source = "src/book_chunked_validate.zig", .root = "tests/book_chunked_validate_test.zig", .needs_deps = false },
        .{ .alias = "stream", .source = "src/book_stream.zig", .root = "tests/book_stream_test.zig", .needs_deps = false },
        .{ .alias = "paged", .source = "src/book_paged.zig", .root = "tests/book_paged_test.zig", .needs_deps = true },
        .{ .alias = "xhtml", .source = "src/book_xhtml.zig", .root = "tests/book_xhtml_test.zig", .needs_deps = false },
        .{ .alias = "fw_book", .source = "src/book.zig", .root = "tests/book_test.zig", .needs_deps = false },
    };
    for (suites) |suite| {
        const sut = b.createModule(.{
            .root_source_file = b.path(suite.source),
            .target = target,
            .optimize = optimize,
        });
        if (suite.needs_deps) {
            sut.addImport("fw_core", core_mod);
            sut.addImport("fw_mem", mem_mod);
        }
        const mod = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        mod.addImport(suite.alias, sut);
        const test_exe = b.addTest(.{ .root_module = mod });
        test_step.dependOn(&b.addRunArtifact(test_exe).step);
    }

    const pure_book_tests = [_]struct { root: []const u8, needs_mem: bool, needs_deflate: bool, needs_core_lib: bool }{
        .{ .root = "tests/book_c_test.zig", .needs_mem = false, .needs_deflate = false, .needs_core_lib = false },
        .{ .root = "tests/book_cov_test.zig", .needs_mem = false, .needs_deflate = false, .needs_core_lib = false },
        .{ .root = "tests/book_xhtml_c_test.zig", .needs_mem = false, .needs_deflate = false, .needs_core_lib = false },
        .{ .root = "tests/book_stream_mcdc_test.zig", .needs_mem = false, .needs_deflate = true, .needs_core_lib = false },
        .{ .root = "tests/book_stream_c_test.zig", .needs_mem = true, .needs_deflate = true, .needs_core_lib = false },
        .{ .root = "tests/book_chunked_c_test.zig", .needs_mem = true, .needs_deflate = true, .needs_core_lib = false },
        .{ .root = "tests/book_paged_c_test.zig", .needs_mem = true, .needs_deflate = false, .needs_core_lib = false },
        .{ .root = "tests/book_image_rect_test.zig", .needs_mem = true, .needs_deflate = false, .needs_core_lib = false },
        .{ .root = "tests/book_paged_edge_test.zig", .needs_mem = true, .needs_deflate = true, .needs_core_lib = false },
    };
    const core_lib = if (target.result.os.tag != .freestanding) core_dep.artifact("fw_core_zig") else null;
    for (pure_book_tests) |pt| {
        const tmod = b.createModule(.{
            .root_source_file = b.path(pt.root),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        tmod.addImport("fw_core", core_mod);
        tmod.addImport("fw_book", book_api_mod);
        if (pt.needs_mem) tmod.addImport("fw_mem", mem_mod);
        if (pt.needs_deflate) tmod.addImport("fw_deflate", deflate_mod);
        if (pt.needs_core_lib) {
            if (core_lib) |cl| tmod.linkLibrary(cl);
        }
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tmod })).step);
    }
}
