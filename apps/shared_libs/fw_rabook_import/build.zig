//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `rabook_import`, exporting the pure-Zig `fw_rabook_import`
//! module, the static C-ABI library, and pure-Zig + host tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const ObjectSpec = struct {
    name: []const u8,
    src: []const u8,
};

const zig_objects = [_]ObjectSpec{
    .{ .name = "rabook_import_core", .src = "src/rabook_import_exports.zig" },
    .{ .name = "rabook_import_compiler", .src = "src/rabook_import_compiler_exports.zig" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const core_artifact = if (is_freestanding) "fw_core" else "fw_core_zig";
    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const core_lib = core_dep.artifact(core_artifact);
    const core_mod = core_dep.module("fw_core");
    const fs_dep = b.dependency("fw_fs", .{ .target = target, .optimize = optimize });
    const fs_lib = fs_dep.artifact("fw_fs");
    const fs_mod = fs_dep.module("fw_fs");
    const imgdec_dep = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize });
    const imgdec_lib = imgdec_dep.artifact("fw_imgdec");
    const imgdec_mod = imgdec_dep.module("fw_imgdec");
    const mem_dep = b.dependency("fw_mem", .{ .target = target, .optimize = optimize });
    const mem_lib = mem_dep.artifact("fw_mem");
    const mem_mod = mem_dep.module("fw_mem");
    const book_dep = b.dependency("fw_book", .{ .target = target, .optimize = optimize });
    const book_lib = book_dep.artifact("fw_book");
    const book_mod = book_dep.module("fw_book");
    const epub_dep = b.dependency("fw_epub", .{ .target = target, .optimize = optimize });
    const epub_lib = epub_dep.artifact("fw_epub");
    const epub_miniz_lib = epub_dep.artifact("fw_epub_miniz");
    const rabook_compile_dep = b.dependency("fw_rabook_compile", .{ .target = target, .optimize = optimize });
    const rabook_compile_mod = rabook_compile_dep.module("fw_rabook_compile");
    const parity_fx_mod = rabook_compile_dep.module("rabook_parity_fixtures");
    const reflow_dep = b.dependency("fw_reflow", .{ .target = target, .optimize = optimize });
    const reflow_lib = reflow_dep.artifact("fw_reflow_parse");
    const xml_lib = b.dependency("fw_xml", .{ .target = target, .optimize = optimize }).artifact("fw_xml");

    const types_mod = b.createModule(.{
        .root_source_file = b.path("src/rabook_import_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_fs", .module = fs_mod },
            .{ .name = "fw_mem", .module = mem_mod },
            .{ .name = "fw_book", .module = book_mod },
            .{ .name = "fw_epub", .module = epub_dep.module("fw_epub") },
            .{ .name = "fw_rabook_compile", .module = rabook_compile_mod },
        },
    });

    const library_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    for (zig_objects) |spec| {
        const obj_mod = b.createModule(.{
            .root_source_file = b.path(spec.src),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        obj_mod.addImport("rabook_import_types", types_mod);
        const obj = b.addObject(.{
            .name = spec.name,
            .root_module = obj_mod,
        });
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        library_module.addObject(obj);
    }

    const api_mod = b.addModule("fw_rabook_import", .{
        .root_source_file = b.path("src/rabook_import_api.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "rabook_import_types", .module = types_mod }},
    });

    const library = b.addLibrary(.{
        .name = "fw_rabook_import",
        .linkage = .static,
        .root_module = library_module,
    });
    library.link_function_sections = true;
    library.link_data_sections = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Build rabook_import library and run pure-Zig tests");
    test_step.dependOn(&library.step);

    if (!is_freestanding) {
        const zig_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/rabook_import_zig_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        zig_test_mod.addImport("rabook_import_types", types_mod);
        zig_test_mod.linkLibrary(library);
        const zig_tests = b.addTest(.{
            .name = "rabook_import_zig_tests",
            .root_module = zig_test_mod,
        });
        test_step.dependOn(&b.addRunArtifact(zig_tests).step);
        const inline_core_mod = b.createModule(.{
            .root_source_file = b.path("src/rabook_import.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        inline_core_mod.addImport("rabook_import_types", types_mod);
        inline_core_mod.linkLibrary(core_lib);
        const arch_lib = b.dependency("fw_arch_armv8m", .{ .target = target, .optimize = optimize }).artifact("fw_arch_armv8m");
        inline_core_mod.linkLibrary(fs_lib);
        inline_core_mod.linkLibrary(arch_lib);
        const inline_core_tests = b.addTest(.{
            .name = "rabook_import_inline_tests",
            .root_module = inline_core_mod,
        });
        test_step.dependOn(&b.addRunArtifact(inline_core_tests).step);

        const jpeg_lib = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).artifact("fw_jpeg");
        const compress_dep = b.dependency("fw_compress", .{ .target = target, .optimize = optimize });
        const webp_dep = b.dependency("fw_webp", .{ .target = target, .optimize = optimize });
        const miniz_host_lib = compress_dep.artifact("miniz_host");
        const compress_lib = compress_dep.artifact("fw_compress");
        const rabook_compile_lib = rabook_compile_dep.artifact("fw_rabook_compile");
        const fw_ttf_font_api_lib = reflow_dep.artifact("fw_ttf_font_api");
        const webp_lib = webp_dep.artifact("fw_webp");

        const TestCase = struct {
            name: []const u8,
            src: []const u8,
            needs_compiler_stack: bool,
            needs_miniz: bool,
        };
        const cases = [_]TestCase{
            .{ .name = "test_rabook_import_crc", .src = "tests/rabook_import_crc_test.zig", .needs_compiler_stack = false, .needs_miniz = false },
            .{ .name = "test_rabook_import", .src = "tests/rabook_import_test.zig", .needs_compiler_stack = false, .needs_miniz = true },
            .{ .name = "test_rabook_import_streamed", .src = "tests/rabook_import_streamed_test.zig", .needs_compiler_stack = true, .needs_miniz = true },
            .{ .name = "test_rabook_import_m33", .src = "tests/rabook_import_m33_test.zig", .needs_compiler_stack = true, .needs_miniz = true },
        };

        for (cases) |tc| {
            const mod = b.createModule(.{
                .root_source_file = b.path(tc.src),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
            });
            mod.addImport("fw_core", core_mod);
            mod.addImport("fw_fs", fs_mod);
            mod.addImport("fw_rabook_import", api_mod);
            mod.addImport("fw_rabook_compile", rabook_compile_mod);
            if (tc.needs_compiler_stack) {
                mod.addImport("fw_book", book_mod);
                mod.addImport("fw_mem", mem_mod);
                mod.addImport("fw_imgdec", imgdec_mod);
                mod.addImport("rabook_parity_fixtures", parity_fx_mod);
            }
            const exe = b.addTest(.{
                .name = tc.name,
                .root_module = mod,
            });
            if (tc.needs_compiler_stack) {
                mod.linkLibrary(rabook_compile_lib);
                mod.linkLibrary(epub_lib);
                mod.linkLibrary(epub_dep.artifact("fw_epub_open"));
                mod.linkLibrary(epub_dep.artifact("fw_epub_chapter"));
                mod.linkLibrary(epub_dep.artifact("fw_epub_entry"));
                mod.linkLibrary(epub_dep.artifact("fw_epub_xml"));
                mod.linkLibrary(epub_dep.artifact("fw_epub_toc"));
                mod.linkLibrary(epub_miniz_lib);
                mod.linkLibrary(book_lib);
                mod.linkLibrary(xml_lib);
                mod.linkLibrary(reflow_lib);
                mod.linkLibrary(fw_ttf_font_api_lib);
                mod.linkLibrary(compress_lib);
                mod.linkLibrary(webp_lib);
                mod.linkLibrary(jpeg_lib);
                mod.linkLibrary(imgdec_lib);
                mod.linkLibrary(mem_lib);
            }
            if (tc.needs_miniz) {
                mod.linkLibrary(miniz_host_lib);
            }
            mod.linkLibrary(fs_lib);
            mod.linkLibrary(core_lib);
            mod.linkLibrary(arch_lib);

            const run_test = b.addRunArtifact(exe);
            ra8_build.configureHostTestRun(b, test_step, exe, run_test);
            test_step.dependOn(&run_test.step);
        }
    }
}
