// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared host static library (`libra8_core_hal.a`) and fake-MMIO constructor
//! object (`ra8_fake_mmap.o`).
//!
//! Compiles every first-party C library source, host mock, and vendored SOUP
//! decoder once, matching `tests/cmake/library_sources.cmake` and
//! `tests/cmake/core_hal.cmake`. `ra8_fake_mmap.c` is compiled as a standalone
//! object so its `[[gnu::constructor]]` is unconditionally linked into every
//! host test binary even when the test does not directly reference a symbol
//! from it.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const zig_libs = @import("zig_libs.zig");

const SourceGlob = struct {
    root: []const u8,
    recursive: bool = true,
    exclude: []const []const u8 = &.{},
};

/// First-party library C source globs matching `tests/cmake/library_sources.cmake`.
const first_party_globs = [_]SourceGlob{
    .{ .root = "../apps/shared_libs/xml/src" },
    .{ .root = "../libs/ra8_hal/src" },
    .{ .root = "../libs/ra8_io/src" },
    .{ .root = "../apps/shared_libs/compress/src" },
    .{ .root = "../libs/ra8_mem/src" },
    .{ .root = "../apps/shared_libs/book/src" },
    .{ .root = "../apps/shared_libs/rabook_compile/src" },
    .{ .root = "../apps/shared_libs/rabook_import/src" },
    .{ .root = "../libs/ra8_nsc/src" },
    .{ .root = "../apps/shared_libs/epub/src" },
    .{ .root = "../apps/shared_libs/comic/src" },
    .{
        .root = "../apps/shared_libs/unarch/src",
    },
    .{ .root = "../apps/shared_libs/zoom/src" },
    .{
        .root = "../apps/shared_libs/reflow/src",
        .exclude = &.{
            "reflow_parse.c",
            "reflow_tokenize.c",
            "reflow_css.c",
            "reflow_layout.c",
            "reflow_layout_table.c",
            "reflow_layout_image.c",
            "reflow_layout_driver.c",
            "reflow_render_face.c",
            "reflow_link.c",
            "reflow_svg.c",
            "reflow_svg_shape.c",
            "reflow_svg_xform.c",
            "reflow_svg_path.c",
            "reflow_svg_doc.c",
        },
    },
    .{ .root = "../libs/ra8_board_ek_ra8d2/src", .recursive = false },
    .{ .root = "../libs/ra8_dfu/src" },
};

/// Explicit port and host mock sources compiled into `libra8_core_hal.a`.
/// `mocks/src/ra8_fake_mmap.c` is intentionally omitted here and compiled as
/// `fake_mmap_obj` so its load-time constructor always links into executables.
const explicit_first_party_sources = [_][]const u8{
    "../port/threadx/src/cortex_m85/tx_systick_retune.c",
    "../port/esp-hosted/src/ra8_esp_hosted_fmt.c",
    "../port/esp-hosted/src/ra8_esp_hosted_gpio.c",
    "../port/esp-hosted/src/ra8_esp_hosted_gpio_edge.c",
    "../port/esp-hosted/src/ra8_esp_hosted_log.c",
    "../port/esp-hosted/src/ra8_esp_hosted_osi.c",
    "../port/esp-hosted/src/ra8_esp_hosted_osi_absent.c",
    "../port/esp-hosted/src/ra8_esp_hosted_pins.c",
    "../port/esp-hosted/src/ra8_esp_hosted_port.c",
    "../port/esp-hosted/src/ra8_esp_hosted_rtos.c",
    "../port/esp-hosted/src/ra8_esp_hosted_rtos_pool.c",
    "../port/esp-hosted/src/ra8_esp_hosted_rtos_sync.c",
    "../port/esp-hosted/src/ra8_esp_hosted_spi.c",
    "mocks/src/ra8_fake_irq.c",
    "mocks/src/ra8_fake_dma.c",
    "mocks/src/ra8_fake_time.c",
    "mocks/src/ra8_fake_world.c",
    "mocks/src/ra8_fake_mmio.c",
    "mocks/src/ra8_fake_xspi_flash.c",
    "mocks/src/ra8_host_asm_stub.c",
};

const xz_third_party_sources = [_][]const u8{
    "../apps/shared_libs/third_party/xz_embedded/xz_crc32.c",
    "../apps/shared_libs/third_party/xz_embedded/xz_crc64.c",
    "../apps/shared_libs/third_party/xz_embedded/xz_dec_lzma2.c",
    "../apps/shared_libs/third_party/xz_embedded/xz_dec_stream.c",
};

pub const CoreHalBundle = struct {
    lib: *std.Build.Step.Compile,
    fake_mmap_obj: *std.Build.Step.Compile,
    fixture_objs: [4]*std.Build.Step.Compile,
    zig_archives: zig_libs.ZigArchives,
    esp_hosted: *std.Build.Dependency,
    protobuf_c: *std.Build.Dependency,

    /// Build `libra8_core_hal.a`, `ra8_fake_mmap.o`, and all migrated Zig archives once.
    pub fn init(
        b: *std.Build,
        target: std.Build.ResolvedTarget,
        c_optimize: std.lang.Optimize,
        zig_optimize: std.lang.Optimize,
    ) CoreHalBundle {
        const esp_hosted = b.dependency("esp_hosted", .{});
        const protobuf_c = b.dependency("protobuf_c", .{});
        const archives = zig_libs.ZigArchives.init(b, target, zig_optimize, esp_hosted, protobuf_c);

        const core_mod = b.createModule(.{
            .target = target,
            .optimize = c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        paths.addCommonIncludes(b, core_mod, esp_hosted);

        // First-party C library sources
        for (first_party_globs) |spec| {
            const files = fs_glob.globBySuffix(b, spec.root, ".c", spec.recursive, spec.exclude);
            if (files.len == 0) continue;
            core_mod.addCSourceFiles(.{
                .root = b.path(spec.root),
                .files = files,
                .flags = &paths.core_hal_c_flags,
            });
        }
        core_mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &explicit_first_party_sources,
            .flags = &paths.core_hal_c_flags,
        });

        // Vendored EPUB / STB SOUP sources
        core_mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &.{
                "../apps/shared_libs/third_party/miniz/miniz.c",
                "../apps/shared_libs/third_party/stb/stb_image_impl.c",
            },
            .flags = &paths.epub_soup_c_flags,
        });

        // Route stb_truetype allocations through the zero-heap arena.
        var stbtt_flags: std.ArrayList([]const u8) = .empty;
        stbtt_flags.appendSlice(b.allocator, &paths.epub_soup_c_flags) catch @panic("OOM");
        stbtt_flags.appendSlice(b.allocator, &.{
            "-include",
            "../apps/shared_libs/reflow/inc/ra8_stbtt_alloc.h",
            "-DSTBTT_malloc(x,u)=ra8_stbtt_malloc(x)",
            "-DSTBTT_free(x,u)=ra8_stbtt_free(x)",
        }) catch @panic("OOM");
        core_mod.addCSourceFile(.{
            .file = b.path("../apps/shared_libs/third_party/stb/stb_truetype_impl.c"),
            .flags = stbtt_flags.items,
        });

        // Vendored xz-embedded decoder SOUP
        core_mod.addCSourceFiles(.{
            .root = b.path("."),
            .files = &xz_third_party_sources,
            .flags = &paths.xz_soup_c_flags,
        });

        // Vendored libwebp decode-only SOUP
        const webp_files = fs_glob.globBySuffix(
            b,
            "../apps/shared_libs/third_party/libwebp/src",
            ".c",
            true,
            &.{},
        );
        if (webp_files.len > 0) {
            core_mod.addCSourceFiles(.{
                .root = b.path("../apps/shared_libs/third_party/libwebp/src"),
                .files = webp_files,
                .flags = &paths.webp_soup_c_flags,
            });
        }

        const lib = b.addLibrary(.{
            .name = "ra8_core_hal",
            .linkage = .static,
            .root_module = core_mod,
        });

        // Separate object for ra8_fake_mmap.c so its constructor is always linked.
        const mmap_mod = b.createModule(.{
            .target = target,
            .optimize = c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        paths.addCommonIncludes(b, mmap_mod, esp_hosted);
        mmap_mod.addCSourceFile(.{
            .file = b.path("mocks/src/ra8_fake_mmap.c"),
            .flags = &paths.core_hal_c_flags,
        });
        const fake_mmap_obj = b.addObject(.{
            .name = "ra8_fake_mmap",
            .root_module = mmap_mod,
        });

        const fixture_specs = [_]struct { name: []const u8, path: []const u8 }{
            .{ .name = "ahem_fixture", .path = "fixtures/ahem_fixture.zig" },
            .{ .name = "unarch_xz_fixture", .path = "../apps/shared_libs/unarch/tests/unarch_xz_fixture.zig" },
            .{ .name = "rabook_parity_fixtures", .path = "../apps/shared_libs/rabook_compile/tests/rabook_parity_fixtures.zig" },
            .{ .name = "mg_page_fixture", .path = "../examples/ek_ra8d2/hw_pending/ereader_manga/fixtures/mg_page_fixture.zig" },
        };
        var fixture_objs: [4]*std.Build.Step.Compile = undefined;
        for (fixture_specs, 0..) |spec, idx| {
            const fmod = b.createModule(.{
                .root_source_file = b.path(spec.path),
                .target = target,
                .optimize = .ReleaseSafe,
            });
            fixture_objs[idx] = b.addObject(.{
                .name = spec.name,
                .root_module = fmod,
            });
        }

        return .{
            .lib = lib,
            .fake_mmap_obj = fake_mmap_obj,
            .fixture_objs = fixture_objs,
            .zig_archives = archives,
            .esp_hosted = esp_hosted,
            .protobuf_c = protobuf_c,
        };
    }

    /// Attach `ra8_fake_mmap.o`, `libra8_core_hal.a`, all standard Zig archives,
    /// libc/libm, and the Linux host image base pin to a test executable.
    pub fn attach(
        self: CoreHalBundle,
        exe: *std.Build.Step.Compile,
        target: std.Build.ResolvedTarget,
    ) void {
        exe.root_module.addObject(self.fake_mmap_obj);
        for (self.fixture_objs) |fobj| exe.root_module.addObject(fobj);
        exe.root_module.linkLibrary(self.lib);
        self.zig_archives.linkAll(exe.root_module);
        exe.root_module.linkSystemLibrary("m", .{});
        paths.applyHostImagePin(exe, target);
    }
};
