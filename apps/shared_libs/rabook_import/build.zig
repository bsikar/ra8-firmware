//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `rabook_import`, exporting the Zig-implemented on-import
//! EPUB -> .rabook compile-and-cache manager and production compiler adapter as
//! a static library together with its native Zig and host C unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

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
    const core_dep = b.dependency("ra8_core", .{ .target = target, .optimize = optimize });
    const core_lib = core_dep.artifact(core_artifact);
    const core_mod = core_dep.module("ra8_core");
    const fs_dep = b.dependency("ra8_fs", .{ .target = target, .optimize = optimize });
    const fs_lib = fs_dep.artifact("ra8_fs");
    const fs_mod = fs_dep.module("ra8_fs");
    const hal_lib = b.dependency("ra8_hal", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_hal");
    const imgdec_lib = b.dependency("ra8_imgdec", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_imgdec");
    const mem_dep = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize });
    const mem_lib = mem_dep.artifact("ra8_mem");
    const mem_mod = mem_dep.module("ra8_mem");
    const book_dep = b.dependency("book", .{ .target = target, .optimize = optimize });
    const book_lib = book_dep.artifact("ra8_book");
    const book_mod = book_dep.module("book");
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
        .imports = &.{
            .{ .name = "ra8_core", .module = core_mod },
            .{ .name = "ra8_fs", .module = fs_mod },
            .{ .name = "ra8_mem", .module = mem_mod },
            .{ .name = "book", .module = book_mod },
            .{ .name = "epub", .module = epub_dep.module("epub") },
            .{ .name = "rabook_compile", .module = rabook_compile_dep.module("rabook_compile") },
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
            header_source: []const u8,
            needs_compiler_stack: bool,
            needs_miniz: bool,
        };
        const cases = [_]TestCase{
            .{
                .name = "test_rabook_import_crc",
                .src = "tests/rabook_import_crc_test.zig",
                .header_source =
                \\#include <stdbool.h>
                \\#include <stddef.h>
                \\#include <stdint.h>
                \\#include "ra8_err.h"
                \\#include "rabook_import_internal.h"
                \\
                ,
                .needs_compiler_stack = false,
                .needs_miniz = false,
            },
            .{
                .name = "test_rabook_import",
                .src = "tests/rabook_import_test.zig",
                .header_source =
                \\#include <stdbool.h>
                \\#include <stddef.h>
                \\#include <stdint.h>
                \\#include "ra8_err.h"
                \\#include "ra8_fs.h"
                \\#include "ra8_log.h"
                \\#include "rabook_import.h"
                \\
                ,
                .needs_compiler_stack = false,
                .needs_miniz = true,
            },
            .{
                .name = "test_rabook_import_streamed",
                .src = "tests/rabook_import_streamed_test.zig",
                .header_source =
                \\#include <stdbool.h>
                \\#include <stddef.h>
                \\#include <stdint.h>
                \\#include "book.h"
                \\#include "epub.h"
                \\#include "ra8_err.h"
                \\#include "ra8_fs.h"
                \\#include "ra8_img_arena.h"
                \\#include "ra8_log.h"
                \\#include "ra8_rabook_pipeline.h"
                \\#include "ra8_vmem.h"
                \\#include "rabook_import_compiler.h"
                \\extern const uint8_t  s_parity_epub[];
                \\extern const uint32_t k_parity_epub_len;
                \\extern const uint8_t  s_parity_golden[];
                \\extern const uint32_t k_parity_golden_len;
                \\extern const uint8_t  s_parity_golden_noimg[];
                \\extern const uint32_t k_parity_golden_noimg_len;
                \\
                ,
                .needs_compiler_stack = true,
                .needs_miniz = true,
            },
            .{
                .name = "test_rabook_import_m33",
                .src = "tests/rabook_import_m33_test.zig",
                .header_source =
                \\#include <stdbool.h>
                \\#include <stddef.h>
                \\#include <stdint.h>
                \\#include "book.h"
                \\#include "epub.h"
                \\#include "ra8_err.h"
                \\#include "ra8_fs.h"
                \\#include "ra8_img_arena.h"
                \\#include "ra8_log.h"
                \\#include "ra8_rabook_pipeline.h"
                \\#include "ra8_vmem.h"
                \\#include "rabook_import_compiler.h"
                \\extern const uint8_t  s_parity_epub[];
                \\extern const uint32_t k_parity_epub_len;
                \\extern const uint8_t  s_parity_golden[];
                \\extern const uint32_t k_parity_golden_len;
                \\extern const uint8_t  s_parity_golden_noimg[];
                \\extern const uint32_t k_parity_golden_noimg_len;
                \\
                ,
                .needs_compiler_stack = true,
                .needs_miniz = true,
            },
        };

        const wf_ri = b.addWriteFiles();
        for (cases) |tc| {
            const hdr = wf_ri.add(b.fmt("{s}_c.h", .{tc.name}), tc.header_source);
            const t: Translator = .init(b.dependency("translate_c", .{}), .{
                .c_source_file = hdr,
                .target = target,
                .optimize = optimize,
                .link_libc = true,
                .default_init = true,
            });
            t.defineCMacro("RA8_OFF_TARGET", "1");
            t.defineCMacro("UNIT_TEST", "1");
            t.defineCMacro("static_assert", "_Static_assert");
            t.defineCMacro("alignas", "_Alignas");
            t.defineCMacro("alignof", "_Alignof");
            t.defineCMacro("nullptr", "((void*)0)");
            t.addIncludePath(b.path("src"));
            t.addIncludePath(library.getEmittedIncludeTree());
            t.addIncludePath(core_lib.getEmittedIncludeTree());
            t.addIncludePath(fs_lib.getEmittedIncludeTree());
            t.addIncludePath(b.path("../../../tests/support/inc"));
            if (tc.needs_miniz) t.addIncludePath(miniz_host_lib.getEmittedIncludeTree());
            if (tc.needs_compiler_stack) {
                t.addIncludePath(hal_lib.getEmittedIncludeTree());
                t.addIncludePath(imgdec_lib.getEmittedIncludeTree());
                t.addIncludePath(mem_lib.getEmittedIncludeTree());
                t.addIncludePath(book_lib.getEmittedIncludeTree());
                t.addIncludePath(epub_lib.getEmittedIncludeTree());
                t.addIncludePath(epub_miniz_lib.getEmittedIncludeTree());
                t.addIncludePath(rabook_compile_lib.getEmittedIncludeTree());
                t.addIncludePath(rabook_fixture_lib.getEmittedIncludeTree());
                t.addIncludePath(reflow_lib.getEmittedIncludeTree());
                t.addIncludePath(xml_lib.getEmittedIncludeTree());
            }

            const mod = b.createModule(.{
                .root_source_file = b.path(tc.src),
                .target = target,
                .optimize = optimize,
                .link_libc = true,
                .sanitize_c = .off,
            });
            mod.addImport("c", t.mod);
            const exe = b.addTest(.{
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

            const run_test = b.addRunArtifact(exe);
            ra8_build.configureHostTestRun(b, test_step, exe, run_test);
            test_step.dependOn(&run_test.step);
        }
    }
}
