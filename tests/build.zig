//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Standalone Zig build graph for host C unit tests, fuzz smoke/regression
//! harnesses, and performance benchmarks.
//!
//! Usage from `tests/`:
//!   zig build test -Dsuite=core -j2
//!   zig build test -Dsuite=security -Dfilter=psa -j2
//!   zig build test -Dsuite=all -Dshard=1/4 -j2
//!   zig build test -Dchanged=libs/ra8_box/src/box.c -j2
//!   zig build fuzz -j2
//!   zig build bench -j2
//!   zig build unit-tests -j2
//!   zig build select-affected -Dchanged=libs/ra8_box/src/box.c
//!   zig build build-only -Dsuite=hal -j2
//!   zig build check-core-hal -j2

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const affected = @import("zig_host/affected.zig");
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
const security_tests = @import("zig_host/security_tests.zig");
const fuzz_bench = @import("zig_host/fuzz_bench.zig");
const shard = @import("zig_host/shard.zig");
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
    const shard_opt = b.option(
        []const u8,
        "shard",
        "Deterministic 1-based shard selector <k>/<n> (e.g. 1/4)",
    );
    const changed_opt = b.option(
        []const u8,
        "changed",
        "Comma-separated repo-relative changed file paths for affected-test selection",
    );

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
    const fuzz_step = b.step("fuzz", "Build and smoke-run all 21 libFuzzer harnesses against corpus fixtures");
    const bench_step = b.step("bench", "Build and run host microbenchmarks");

    // Unit tests for Zig host build helpers (sharding + affected-target selection).
    const unit_tests_step = b.step("unit-tests", "Run Zig unit tests for sharding and affected-target selection");
    for ([_][]const u8{ "zig_host/shard.zig", "zig_host/affected.zig" }) |test_file| {
        const ut = b.addTest(.{
            .root_module = b.createModule(.{
                .root_source_file = b.path(test_file),
                .target = b.graph.host,
            }),
        });
        const run_ut = b.addRunArtifact(ut);
        ra8_build.configureHostTestRun(b, unit_tests_step, ut, run_ut);
        unit_tests_step.dependOn(&run_ut.step);
    }

    // Compute affected-target plan when `-Dchanged=` is supplied.
    var affected_plan: ?affected.Plan = null;
    if (changed_opt) |changed_csv| {
        var changed_list: std.ArrayList([]const u8) = .empty;
        var it = std.mem.splitScalar(u8, changed_csv, ',');
        while (it.next()) |tok| {
            const norm = affected.normalizeRepoPath(tok);
            if (norm.len > 0) changed_list.append(b.allocator, norm) catch @panic("OOM");
        }
        var root_dir = std.Io.Dir.cwd().openDir(b.graph.io, repo_root, .{ .iterate = true }) catch |err|
            std.debug.panic("ra8: cannot open repo root '{s}': {s}", .{ repo_root, @errorName(err) });
        defer root_dir.close(b.graph.io);
        const graph = affected.buildRepoGraph(b.allocator, root_dir, b.graph.io) catch |err|
            std.debug.panic("ra8: failed building dependency graph: {s}", .{@errorName(err)});
        affected_plan = affected.planAffected(b.allocator, &graph, changed_list.items) catch |err|
            std.debug.panic("ra8: failed planning affected tests: {s}", .{@errorName(err)});
    }

    const select_step = b.step("select-affected", "Print JSON affected-test selection plan for -Dchanged=...");
    {
        const plan = affected_plan orelse affected.Plan{
            .mode = .full,
            .run_host_tests = true,
            .affected_modules = &.{},
            .selected_tests = &.{},
        };
        const json = affected.formatJsonPlan(b.allocator, plan) catch @panic("OOM");
        const wf = b.addWriteFiles();
        const plan_file = wf.add("affected_plan.json", json);
        const print_plan = b.addSystemCommand(&.{"cat"});
        print_plan.addFileArg(plan_file);
        select_step.dependOn(&print_plan.step);
    }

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

    var manifest: std.ArrayList(u8) = .empty;
    var active_set_storage: std.StringHashMap(void) = undefined;
    var active_set_ptr: ?*const std.StringHashMap(void) = null;

    if (shard_opt != null or affected_plan != null) {
        var candidates: std.ArrayList([]const u8) = .empty;
        for (selected.items) |entry| {
            candidates.append(b.allocator, entry.name) catch @panic("OOM");
        }
        const collect_ctx: special_tests.SpecialContext = .{
            .bundle = bundle,
            .target = target,
            .c_optimize = c_optimize,
            .suite = suite,
            .filter = filter,
            .build_step = build_only_step,
            .run_step = test_step,
            .manifest = &manifest,
            .collect_names = &candidates,
            .allocator = b.allocator,
        };
        _ = mocks_tests.wireMocksSuites(b, collect_ctx);
        _ = core_if_host_tests.wireCoreIfHostSuites(b, collect_ctx);
        _ = usb_tests.wireUsbSuites(b, collect_ctx);
        _ = graphics_tests.wireGraphicsSuites(b, collect_ctx);
        _ = hal_tests.wireHalSuites(b, collect_ctx);
        _ = hal_tests_part2.wireHalSuites(b, collect_ctx);
        _ = hal_tests_part3.wireHalSuites(b, collect_ctx);
        _ = storage_tests.wireStorageSuites(b, collect_ctx);
        _ = storage_tests_part2.wireStorageSuites(b, collect_ctx);
        _ = storage_tests_part3.wireStorageSuites(b, collect_ctx);
        _ = fuzz_tests.wireFuzzSuites(b, collect_ctx);
        _ = security_tests.wireSecuritySuites(b, collect_ctx);
        _ = special_tests.wireCoreCryptoNpuStorage(b, collect_ctx);
        _ = wireless_net_tests.wireWirelessNetSuites(b, collect_ctx);
        _ = misc_part1_a.wireMiscPart1A(b, collect_ctx);
        _ = misc_part1_b.wireMiscPart1B(b, collect_ctx);
        _ = misc_part2_a.wireMiscPart2A(b, collect_ctx);
        _ = misc_part2_b.wireMiscPart2B(b, collect_ctx);
        _ = special_wireless_cxx.wireWirelessAndCxx(b, collect_ctx);
        _ = shared_libs_reflow_tests.wireReflowTests(b, collect_ctx);
        _ = shared_libs_book_comic_tests.wireBookComicAndMiscTests(b, collect_ctx);
        _ = shared_libs_jof_rabook_tests.wireJofAndRabookTests(b, collect_ctx);
        _ = shared_libs_epub_unarch_tests.wireEpubAndUnarchTests(b, collect_ctx);
        _ = ereader_tests.wireEreaderTests(b, collect_ctx);
        _ = fuzz_bench.wireFuzz(b, collect_ctx, fuzz_step, false);

        var filtered_names: std.ArrayList([]const u8) = .empty;
        if (affected_plan) |plan| {
            switch (plan.mode) {
                .skip => {},
                .full => filtered_names.appendSlice(b.allocator, candidates.items) catch @panic("OOM"),
                .scoped => {
                    var allow = std.StringHashMap(void).init(b.allocator);
                    for (plan.selected_tests) |t| allow.put(t, {}) catch @panic("OOM");
                    for (candidates.items) |c| {
                        if (allow.contains(c)) filtered_names.append(b.allocator, c) catch @panic("OOM");
                    }
                },
            }
        } else {
            filtered_names.appendSlice(b.allocator, candidates.items) catch @panic("OOM");
        }

        if (shard_opt) |raw_shard| {
            const spec = shard.parseShardSpec(raw_shard) catch {
                const fail = b.addFail(b.fmt("ra8: invalid -Dshard={s} (expected <k>/<n> with 1 <= k <= n)", .{raw_shard}));
                test_step.dependOn(&fail.step);
                build_only_step.dependOn(&fail.step);
                return;
            };
            active_set_storage = shard.selectShardSet(b.allocator, filtered_names.items, spec) catch @panic("OOM");
        } else {
            active_set_storage = std.StringHashMap(void).init(b.allocator);
            for (filtered_names.items) |name| active_set_storage.put(name, {}) catch @panic("OOM");
        }
        active_set_ptr = &active_set_storage;

        var kept: std.ArrayList(test_catalog.TestEntry) = .empty;
        for (selected.items) |entry| {
            if (active_set_storage.contains(entry.name)) {
                kept.append(b.allocator, entry) catch @panic("OOM");
            }
        }
        selected = kept;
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
        .selected_names = active_set_ptr,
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
    _ = security_tests.wireSecuritySuites(b, special_ctx);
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
    _ = fuzz_bench.wireFuzz(b, special_ctx, fuzz_step, true);
    fuzz_bench.wireBench(b, special_ctx, bench_step);

    const wf = b.addWriteFiles();
    const manifest_file = wf.add("selected_tests.tsv", manifest.items);
    const print_cmd = b.addSystemCommand(&.{"cat"});
    print_cmd.addFileArg(manifest_file);
    list_step.dependOn(&print_cmd.step);
}
