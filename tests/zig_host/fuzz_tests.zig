// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig fuzz test suites ported from `tests/fuzz/src/*.c`.
//!
//! Each suite runs as a `b.addTest(...)` artifact linked against `CoreHalBundle`
//! (`ra8_fake_mmap.o`, `libra8_core_hal.a`, and all migrated Zig archives) with
//! C headers imported via `translate-c`. Running `zig build test -Dsuite=fuzz`
//! executes all corpus regression tests; passing `--fuzz` runs Zig's fuzzer.

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special_tests = @import("special_tests.zig");

const FuzzTestSpec = struct {
    name: []const u8,
    root_source: []const u8,
    header_group: []const u8,
    headers: []const u8,
    is_c6link: bool = false,
};

const fuzz_specs = [_]FuzzTestSpec{
    .{
        .name = "fuzz_ra8_jpeg_sw",
        .root_source = "fuzz/tests/fuzz_ra8_jpeg_sw_test.zig",
        .header_group = "jpeg_sw",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_jpeg_sw_block",
        .root_source = "fuzz/tests/fuzz_ra8_jpeg_sw_block_test.zig",
        .header_group = "jpeg_sw_block",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_modem_at",
        .root_source = "fuzz/tests/fuzz_ra8_modem_at_test.zig",
        .header_group = "modem_at",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_modem_at.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_usb_pal",
        .root_source = "fuzz/tests/fuzz_ra8_usb_pal_test.zig",
        .header_group = "usb_pal",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_pal.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_tls",
        .root_source = "fuzz/tests/fuzz_ra8_tls_test.zig",
        .header_group = "tls",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_tls.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_canfd",
        .root_source = "fuzz/tests/fuzz_ra8_canfd_test.zig",
        .header_group = "canfd",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_canfd.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_etha",
        .root_source = "fuzz/tests/fuzz_ra8_etha_test.zig",
        .header_group = "etha",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "eth_frame_fixture.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_fs_fat",
        .root_source = "fuzz/tests/fuzz_ra8_fs_fat_test.zig",
        .header_group = "fs_fat",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_stb_image",
        .root_source = "fuzz/tests/fuzz_ra8_stb_image_test.zig",
        .header_group = "stb_image",
        .headers =
        \\#define STBI_NO_STDIO
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_img_arena.h"
        \\#include "stb_image.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_stbtt",
        .root_source = "fuzz/tests/fuzz_ra8_stbtt_test.zig",
        .header_group = "stbtt",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_stbtt_guard.h"
        \\#include "stb_truetype.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_rar",
        .root_source = "fuzz/tests/fuzz_ra8_rar_test.zig",
        .header_group = "rar",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_rar.h"
        \\#include "ra8_rar5.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_webp",
        .root_source = "fuzz/tests/fuzz_ra8_webp_test.zig",
        .header_group = "webp",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_webp.h"
        \\#include "ra8_webp_arena.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_decomp_limits",
        .root_source = "fuzz/tests/fuzz_ra8_decomp_limits_test.zig",
        .header_group = "decomp_limits",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_decomp_limits.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "fuzz_ra8_c6link_rpc",
        .root_source = "fuzz/tests/fuzz_ra8_c6link_rpc_test.zig",
        .header_group = "c6link_rpc",
        .is_c6link = true,
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6link_internal.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special_tests.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    spec: FuzzTestSpec,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("fuzz_{s}_c_api.h", .{spec.header_group}), spec.headers);
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (paths.test_shared_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    for (paths.common_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    if (spec.is_c6link) {
        translator.addIncludePath(b.path("../libs/ra8_c6link/inc"));
        translator.addIncludePath(b.path("../libs/ra8_c6link/src"));
        translator.addIncludePath(ctx.bundle.protobuf_c.path("."));
        for (paths.esp_hosted_include_subdirs) |sub| {
            translator.addIncludePath(ctx.bundle.esp_hosted.path(sub));
        }
    }
    return translator.mod;
}

pub fn wireFuzzSuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    var wanted_any = false;
    for (fuzz_specs) |spec| {
        if (special_tests.matchesAnySuite(ctx, spec.name, &.{"fuzz"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    const soc_ra8_mod = b.dependency("soc_ra8", .{}).module("soc_ra8");
    var count: usize = 0;

    for (fuzz_specs) |spec| {
        if (!special_tests.matchesAnySuite(ctx, spec.name, &.{"fuzz"})) {
            continue;
        }
        const c_mod = translateHeaders(b, ctx, translate_c_dep, spec);
        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", c_mod);
        test_mod.addImport("soc_ra8", soc_ra8_mod);
        if (std.mem.eql(u8, spec.name, "fuzz_ra8_stbtt")) {
            test_mod.addAnonymousImport("crash_glyf_oob", .{
                .root_source_file = b.path("fuzz/corpus/fuzz_ra8_stbtt/crash-3c1c53513113a34cbe60414887e1632540bade93"),
            });
            test_mod.addAnonymousImport("crash_arena_null", .{
                .root_source_file = b.path("fuzz/corpus/fuzz_ra8_stbtt/crash-88158f714d4c18ef9f1740da25c4e8413512ae3d"),
            });
        }

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, "fuzz", spec.name);
        count += 1;
    }

    return count;
}
