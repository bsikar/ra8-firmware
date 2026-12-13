//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `rabook_import`, exporting the Zig-implemented on-import
//! EPUB -> .rabook compile-and-cache manager and production compiler adapter as
//! a static library together with its native Zig and host C unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const ObjectSpec = struct {
    name: []const u8,
    src: []const u8,
};

const zig_objects = [_]ObjectSpec{
    .{ .name = "rabook_import_core", .src = "src/rabook_import.zig" },
    .{ .name = "rabook_import_compiler", .src = "src/rabook_import_compiler.zig" },
};

const base_c_flags = [_][]const u8{
    "-std=gnu23",
    "-Wall",
    "-Wextra",
    "-Werror",
};

const host_c_flags = [_][]const u8{
    "-std=gnu23",
    "-Wall",
    "-Wextra",
    "-Werror",
    "-DRA8_OFF_TARGET",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const core_artifact = if (is_freestanding) "ra8_core" else "ra8_core_zig";
    const core_lib = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact(core_artifact);
    const fs_lib = b.dependency("ra8_fs", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_fs");
    const hal_lib = b.dependency("ra8_hal", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_hal");
    const imgdec_lib = b.dependency("ra8_imgdec", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_imgdec");
    const mem_lib = b.dependency("ra8_mem", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_mem");
    const book_lib = b.dependency("book", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_book");
    const epub_dep = b.dependency("epub", .{
        .target = target,
        .optimize = optimize,
    });
    const epub_lib = epub_dep.artifact("ra8_epub");
    const epub_miniz_lib = epub_dep.artifact("ra8_epub_miniz");
    const rabook_compile_dep = b.dependency("rabook_compile", .{
        .target = target,
        .optimize = optimize,
    });
    const reflow_dep = b.dependency("reflow", .{
        .target = target,
        .optimize = optimize,
    });
    const reflow_lib = reflow_dep.artifact("ra8_reflow_parse");
    const xml_lib = b.dependency("xml", .{
        .target = target,
        .optimize = optimize,
    }).artifact("xml_reader");

    const rabook_compile_inc = if (is_freestanding)
        rabook_compile_dep.path("inc")
    else
        rabook_compile_dep.artifact("rabook_compile").getEmittedIncludeTree();

    const types_mod = b.createModule(.{
        .root_source_file = b.path("src/rabook_import_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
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

    const library = b.addLibrary(.{
        .name = "rabook_import",
        .linkage = .static,
        .root_module = library_module,
    });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const smoke_files = b.addWriteFiles();
    const smoke_c = smoke_files.add("rabook_import_header_smoke.c",
        \\#include "rabook_import.h"
        \\#include "rabook_import_compiler.h"
        \\
        \\int ra8_rabook_import_header_smoke_symbol(void) {
        \\    return (int)(sizeof(rabook_import_cfg_t) + sizeof(rabook_import_compiler_ctx_t));
        \\}
        \\
    );
    const smoke_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    if (!is_freestanding) smoke_mod.link_libc = true;
    smoke_mod.addIncludePath(library.getEmittedIncludeTree());
    smoke_mod.addIncludePath(core_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(fs_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(hal_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(imgdec_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(mem_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(book_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(epub_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(epub_miniz_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(rabook_compile_inc);
    smoke_mod.addIncludePath(reflow_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(xml_lib.getEmittedIncludeTree());
    smoke_mod.addCSourceFile(.{
        .file = smoke_c,
        .flags = &base_c_flags,
    });
    const smoke_obj = b.addObject(.{
        .name = "rabook_import_header_smoke",
        .root_module = smoke_mod,
    });

    const test_step = b.step("test", "Build rabook_import library, verify headers, and run Zig + host tests");
    test_step.dependOn(&library.step);
    test_step.dependOn(&smoke_obj.step);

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

        const arch_lib = b.dependency("ra8_arch", .{
            .target = target,
            .optimize = optimize,
        }).artifact("ra8_arch");
        const jpeg_lib = b.dependency("ra8_jpeg", .{
            .target = target,
            .optimize = optimize,
        }).artifact("ra8_jpeg");
        const compress_dep = b.dependency("compress", .{
            .target = target,
            .optimize = optimize,
        });
        const webp_dep = b.dependency("webp", .{
            .target = target,
            .optimize = optimize,
        });
        const miniz_host_lib = compress_dep.artifact("miniz_host");
        const compress_lib = compress_dep.artifact("compress");
        const rabook_compile_lib = rabook_compile_dep.artifact("rabook_compile");
        const rabook_fixture_lib = rabook_compile_dep.artifact("rabook_compile_fixture");
        const rabook_parity_fixtures_lib = rabook_compile_dep.artifact("rabook_parity_fixtures");
        const stb_image_lib = reflow_dep.artifact("stb_image");
        const stb_truetype_lib = reflow_dep.artifact("stb_truetype");
        const webp_lib = webp_dep.artifact("webp");
        const webp_vendor_lib = webp_dep.artifact("webp_vendor");

        const TestCase = struct {
            name: []const u8,
            src: []const u8,
            needs_compiler_stack: bool,
            needs_miniz: bool,
        };
        const cases = [_]TestCase{
            .{
                .name = "test_rabook_import_crc",
                .src = "tests/src/test_rabook_import_crc.c",
                .needs_compiler_stack = false,
                .needs_miniz = false,
            },
            .{
                .name = "test_rabook_import",
                .src = "tests/src/test_rabook_import.c",
                .needs_compiler_stack = false,
                .needs_miniz = true,
            },
            .{
                .name = "test_rabook_import_streamed",
                .src = "tests/src/test_rabook_import_streamed.c",
                .needs_compiler_stack = true,
                .needs_miniz = true,
            },
            .{
                .name = "test_rabook_import_m33",
                .src = "tests/src/test_rabook_import_m33.c",
                .needs_compiler_stack = true,
                .needs_miniz = true,
            },
        };

        for (cases) |tc| {
            const mod = b.createModule(.{
                .target = target,
                .optimize = optimize,
                .link_libc = true,
                .sanitize_c = .off,
            });
            mod.addIncludePath(library.getEmittedIncludeTree());
            mod.addIncludePath(core_lib.getEmittedIncludeTree());
            mod.addIncludePath(fs_lib.getEmittedIncludeTree());
            mod.addIncludePath(b.path("../../../tests/support/inc"));
            if (tc.needs_miniz) {
                mod.addIncludePath(miniz_host_lib.getEmittedIncludeTree());
            }
            if (tc.needs_compiler_stack) {
                mod.addIncludePath(hal_lib.getEmittedIncludeTree());
                mod.addIncludePath(imgdec_lib.getEmittedIncludeTree());
                mod.addIncludePath(mem_lib.getEmittedIncludeTree());
                mod.addIncludePath(book_lib.getEmittedIncludeTree());
                mod.addIncludePath(epub_lib.getEmittedIncludeTree());
                mod.addIncludePath(epub_miniz_lib.getEmittedIncludeTree());
                mod.addIncludePath(rabook_compile_lib.getEmittedIncludeTree());
                mod.addIncludePath(rabook_fixture_lib.getEmittedIncludeTree());
                mod.addIncludePath(reflow_lib.getEmittedIncludeTree());
                mod.addIncludePath(xml_lib.getEmittedIncludeTree());
            }
            mod.addCSourceFile(.{
                .file = b.path(tc.src),
                .flags = &host_c_flags,
            });

            const exe = b.addExecutable(.{
                .name = tc.name,
                .root_module = mod,
            });
            mod.linkLibrary(library);
            if (tc.needs_compiler_stack) {
                mod.linkLibrary(rabook_compile_lib);
                mod.linkLibrary(rabook_parity_fixtures_lib);
                mod.linkLibrary(epub_lib);
                mod.linkLibrary(epub_dep.artifact("ra8_epub_open"));
                mod.linkLibrary(epub_dep.artifact("ra8_epub_chapter"));
                mod.linkLibrary(epub_dep.artifact("ra8_epub_entry"));
                mod.linkLibrary(epub_dep.artifact("ra8_epub_xml"));
                mod.linkLibrary(epub_dep.artifact("ra8_epub_toc"));
                mod.linkLibrary(epub_miniz_lib);
                mod.linkLibrary(book_lib);
                mod.linkLibrary(xml_lib);
                mod.linkLibrary(reflow_lib);
                mod.linkLibrary(stb_image_lib);
                mod.linkLibrary(stb_truetype_lib);
                mod.linkLibrary(compress_lib);
                mod.linkLibrary(webp_lib);
                mod.linkLibrary(webp_vendor_lib);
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

            _ = ra8_build.addHostTestRun(b, test_step, exe);
        }
    }
}
