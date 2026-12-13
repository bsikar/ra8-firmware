//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `rabook_import`, exporting the on-import EPUB -> .rabook
//! compile-and-cache manager and production compiler adapter as a static C
//! library together with its host unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const c_sources = [_][]const u8{
    "rabook_import.c",
    "rabook_import_compiler.c",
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

    const freestanding_shim = b.addWriteFiles();
    _ = freestanding_shim.add("string.h",
        \\#pragma once
        \\#include "ra8_freestanding.h"
        \\
    );

    const library_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
        .sanitize_c = .off,
    });
    if (!is_freestanding) {
        library_module.link_libc = true;
    } else {
        library_module.addIncludePath(freestanding_shim.getDirectory());
    }
    library_module.addIncludePath(b.path("inc"));
    library_module.addIncludePath(core_lib.getEmittedIncludeTree());
    library_module.addIncludePath(fs_lib.getEmittedIncludeTree());
    library_module.addIncludePath(hal_lib.getEmittedIncludeTree());
    library_module.addIncludePath(imgdec_lib.getEmittedIncludeTree());
    library_module.addIncludePath(mem_lib.getEmittedIncludeTree());
    library_module.addIncludePath(book_lib.getEmittedIncludeTree());
    library_module.addIncludePath(epub_lib.getEmittedIncludeTree());
    library_module.addIncludePath(epub_miniz_lib.getEmittedIncludeTree());
    library_module.addIncludePath(rabook_compile_inc);
    library_module.addIncludePath(reflow_lib.getEmittedIncludeTree());
    library_module.addIncludePath(xml_lib.getEmittedIncludeTree());
    library_module.addCSourceFiles(.{
        .root = b.path("src"),
        .files = &c_sources,
        .flags = if (is_freestanding) &base_c_flags else &host_c_flags,
    });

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

    const test_step = b.step("test", "Build rabook_import library, verify headers, and run host tests");
    test_step.dependOn(&library.step);
    test_step.dependOn(&smoke_obj.step);

    if (!is_freestanding) {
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
                \\#include "rabook_parity_fixture.h"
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
                \\#include "rabook_parity_fixture.h"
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
