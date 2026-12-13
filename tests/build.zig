// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Standalone Zig build graph for host C unit tests.
//!
//! Compiles `libra8_core_hal.a`, `ra8_fake_mmap.o`, and all migrated Zig
//! static archives once, then builds and executes consolidated or standalone
//! host unit test suites without CMake in the loop.
//!
//! Usage from `tests/`:
//!   zig build test -Dsuite=core -j2
//!   zig build test -Dsuite=security -Dfilter=psa -j2
//!   zig build test -Dsuite=all -j2
//!   zig build build-only -Dsuite=hal -j2
//!   zig build check-core-hal -j2

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const core_hal = @import("zig_host/core_hal.zig");
const core_if_host_tests = @import("zig_host/core_if_host_tests.zig");
const fs_glob = @import("zig_host/fs_glob.zig");
const mocks_support = @import("zig_host/mocks_support.zig");
const mocks_tests = @import("zig_host/mocks_tests.zig");
const graphics_tests = @import("zig_host/graphics_tests.zig");
const hal_tests = @import("zig_host/hal_tests.zig");
const hal_tests_part2 = @import("zig_host/hal_tests_part2.zig");
const hal_tests_part3 = @import("zig_host/hal_tests_part3.zig");
const storage_tests = @import("zig_host/storage_tests.zig");
const storage_tests_part2 = @import("zig_host/storage_tests_part2.zig");
const storage_tests_part3 = @import("zig_host/storage_tests_part3.zig");
const fuzz_tests = @import("zig_host/fuzz_tests.zig");
const runner = @import("zig_host/runner.zig");
const shared_libs_book_comic_tests = @import("zig_host/shared_libs_book_comic_tests.zig");
const shared_libs_epub_unarch_tests = @import("zig_host/shared_libs_epub_unarch_tests.zig");
const shared_libs_jof_rabook_tests = @import("zig_host/shared_libs_jof_rabook_tests.zig");
const shared_libs_reflow_tests = @import("zig_host/shared_libs_reflow_tests.zig");
const ereader_tests = @import("zig_host/ereader_tests.zig");
const special_tests = @import("zig_host/special_tests.zig");
const usb_tests = @import("zig_host/usb_tests.zig");
const misc_part1_a = @import("zig_host/misc_part1_a_tests.zig");
const misc_part1_b = @import("zig_host/misc_part1_b_tests.zig");
const misc_part2_a = @import("zig_host/misc_part2_a_tests.zig");
const misc_part2_b = @import("zig_host/misc_part2_b_tests.zig");
const special_wireless_cxx = @import("zig_host/special_wireless_cxx.zig");
const wireless_net_tests = @import("zig_host/wireless_net_tests.zig");
const test_catalog = @import("zig_host/test_catalog.zig");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const c_optimize = b.standardOptimizeOption(.{});
    const zig_optimize = b.option(
        std.lang.Optimize,
        "zig-optimize",
        "Optimization mode for migrated Zig static archives (default: safe)",
    ) orelse .safe;

    const suite = b.option(
        []const u8,
        "suite",
        "Test suite selector: all, bench, core, fuzz, if, security, host, hal, graphics, misc, mocks, net, storage, usb, wireless, apps, app_<name>, board_<name>, special, crypto, npu, storage_special, c6link, wifi, xml_cpp, tflm",
    ) orelse "all";
    const filter = b.option(
        []const u8,
        "filter",
        "Only build and run tests whose name contains this substring",
    );
    const consolidate = b.option(
        bool,
        "consolidate",
        "Consolidate standard tests into one runner executable per module (default: true)",
    ) orelse true;
    const reflow_litehtml = b.option(
        bool,
        "reflow-litehtml",
        "Use the LiteHTML v2 reflow engine and build test_reflow_v2 (REFLOW_USE_LITEHTML)",
    ) orelse false;

    const bundle = core_hal.CoreHalBundle.init(b, target, c_optimize, zig_optimize, reflow_litehtml);
    const repo_root = fs_glob.absolutePath(b, "..");

    const check_core_step = b.step(
        "check-core-hal",
        "Build libra8_core_hal.a, ra8_fake_mmap.o, and all migrated Zig archives",
    );
    check_core_step.dependOn(&bundle.lib.step);
    check_core_step.dependOn(&bundle.fake_mmap_obj.step);
    for (bundle.zig_archives.standard) |lib| {
        check_core_step.dependOn(&lib.step);
    }

    const build_only_step = b.step("build-only", "Compile selected host unit tests without running them");
    const test_step = b.step("test", "Build and run selected host unit tests");

    const all_entries = test_catalog.discover(b, target);
    var selected: std.ArrayList(test_catalog.TestEntry) = .empty;
    for (all_entries) |entry| {
        if (reflow_litehtml and (std.mem.eql(u8, entry.name, "test_reflow") or std.mem.eql(u8, entry.name, "test_reflow_api_mcdc"))) {
            continue;
        }
        if (test_catalog.matchesSelection(entry, suite, filter)) {
            selected.append(b.allocator, entry) catch @panic("OOM");
        }
    }

    _ = runner.wireStandardTests(
        b,
        bundle,
        selected.items,
        .{
            .target = target,
            .c_optimize = c_optimize,
            .zig_optimize = zig_optimize,
            .consolidate = consolidate,
            .repo_root = repo_root,
        },
        build_only_step,
        test_step,
    );

    const list_step = b.step("list", "Print selected host unit test names");
    var manifest: std.ArrayList(u8) = .empty;
    for (selected.items) |entry| {
        manifest.print(b.allocator, "{s}\t{s}\t{s}\n", .{
            entry.suite,
            entry.module,
            entry.name,
        }) catch @panic("OOM");
    }

    const special_ctx: special_tests.SpecialContext = .{
        .bundle = bundle,
        .target = target,
        .c_optimize = c_optimize,
        .suite = suite,
        .filter = filter,
        .build_step = build_only_step,
        .run_step = test_step,
        .manifest = &manifest,
        .reflow_litehtml = reflow_litehtml,
    };
    _ = mocks_tests.wireMocksSuites(b, special_ctx);
    _ = core_if_host_tests.wireCoreIfHostSuites(b, special_ctx);
    _ = usb_tests.wireUsbSuites(b, special_ctx);
    _ = graphics_tests.wireGraphicsSuites(b, special_ctx);
    _ = hal_tests.wireHalSuites(b, special_ctx);
    _ = hal_tests_part2.wireHalSuites(b, special_ctx);
    _ = hal_tests_part3.wireHalSuites(b, special_ctx);
    _ = storage_tests.wireStorageSuites(b, special_ctx);
    _ = storage_tests_part2.wireStorageSuites(b, special_ctx);
    _ = storage_tests_part3.wireStorageSuites(b, special_ctx);
    _ = fuzz_tests.wireFuzzSuites(b, special_ctx);
    _ = special_tests.wireCoreCryptoNpuStorage(b, special_ctx);
    _ = wireless_net_tests.wireWirelessNetSuites(b, special_ctx);
    _ = misc_part1_a.wireMiscPart1A(b, special_ctx);
    _ = misc_part1_b.wireMiscPart1B(b, special_ctx);
    _ = misc_part2_a.wireMiscPart2A(b, special_ctx);
    _ = misc_part2_b.wireMiscPart2B(b, special_ctx);
    _ = special_wireless_cxx.wireWirelessAndCxx(b, special_ctx);
    _ = shared_libs_reflow_tests.wireReflowTests(b, special_ctx);
    _ = shared_libs_book_comic_tests.wireBookComicAndMiscTests(b, special_ctx);
    _ = shared_libs_jof_rabook_tests.wireJofAndRabookTests(b, special_ctx);
    _ = shared_libs_epub_unarch_tests.wireEpubAndUnarchTests(b, special_ctx);

    const mocks_support_step = b.step(
        "mocks-support",
        "Build and install Zig mock/support archives and fake_mmap objects for CMake",
    );
    const install_mocks = b.addInstallArtifact(bundle.mocks_lib, .{});
    const install_fw_os = b.addInstallArtifact(bundle.support_fw_os, .{});
    const install_fw_if_fs = b.addInstallArtifact(bundle.support_fw_if_fs, .{});
    const install_c6_model = b.addInstallArtifact(bundle.c6_model, .{});
    const install_c6link_model = b.addInstallArtifact(bundle.support_c6link_model, .{});
    const install_mmap_obj = b.addInstallFile(bundle.fake_mmap_obj.getEmittedBin(), "lib/ra8_fake_mmap.o");
    const fake_mmap_asan_obj = mocks_support.buildFakeMmapObj(b, target, zig_optimize, bundle.esp_hosted, true);
    const install_mmap_asan_obj = b.addInstallFile(fake_mmap_asan_obj.getEmittedBin(), "lib/ra8_fake_mmap_asan.o");
    mocks_support_step.dependOn(&install_mocks.step);
    mocks_support_step.dependOn(&install_fw_os.step);
    mocks_support_step.dependOn(&install_fw_if_fs.step);
    mocks_support_step.dependOn(&install_c6_model.step);
    mocks_support_step.dependOn(&install_c6link_model.step);
    mocks_support_step.dependOn(&install_mmap_obj.step);
    mocks_support_step.dependOn(&install_mmap_asan_obj.step);
    if (b.lazyDependency("levelx", .{})) |levelx| {
        const lx_fake = mocks_support.buildLxNorFakeRamLib(b, target, zig_optimize, bundle.esp_hosted, levelx);
        const install_lx_fake = b.addInstallArtifact(lx_fake, .{});
        mocks_support_step.dependOn(&install_lx_fake.step);
    }
    _ = ereader_tests.wireEreaderTests(b, special_ctx);

    const wf = b.addWriteFiles();
    const manifest_file = wf.add("selected_tests.tsv", manifest.items);
    const print_cmd = b.addSystemCommand(&.{"cat"});
    print_cmd.addFileArg(manifest_file);
    list_step.dependOn(&print_cmd.step);
}
