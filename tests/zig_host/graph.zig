//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit test, fuzz, and benchmark graph, wired into the root build
//! (`zig build host-tests`). Every in-tree package comes from the root
//! `Workspace` registry (`zig_build_graph/workspace`), so no nested package, no
//! `build.zig.zon` path dependency, and no second `zig build` invocation sits
//! between the root graph and the suites.
//!
//! Steps (all on the root build; options are declared here):
//!   host-tests            Build and run the selected host unit tests
//!   host-build-only       Compile the selected host unit tests without running them
//!   host-fuzz             Build and smoke-run the fuzz harnesses against corpus fixtures
//!   host-bench            Build and run host microbenchmarks
//!   host-unit-tests       Run the Zig unit tests of sharding and affected-target selection
//!   host-select-affected  Print the JSON affected-test plan for -Dchanged=...
//!   host-list             Print the selected host unit test names
//!   host-mocks-support    Build and install the Zig mock/support archives and fake_mmap objects
//!   host-check-core-hal   Build ra8_fake_mmap.o and all migrated Zig archives
//!
//! Options: -Dsuite=<name> -Dfilter=<substring> -Dshard=<k>/<n> -Dchanged=<paths>
//! -Dzig-optimize=<mode> -Dhost-optimize=<mode>

const std = @import("std");
const ra8_build = @import("../../tools/zig_build/build.zig");
const workspace = @import("../zig_build_graph/workspace/all.zig");
const affected = @import("affected.zig");
const core_hal = @import("core_hal.zig");
const core_if_host_tests = @import("core_if_host_tests.zig");
const ereader_tests = @import("ereader_tests.zig");
const fuzz_bench = @import("fuzz_bench.zig");
const fuzz_tests = @import("fuzz_tests.zig");
const graphics_tests = @import("graphics_tests.zig");
const hal_tests = @import("hal_tests.zig");
const hal_tests_part2 = @import("hal_tests_part2.zig");
const hal_tests_part3 = @import("hal_tests_part3.zig");
const misc_part1_a = @import("misc_part1_a_tests.zig");
const misc_part1_b = @import("misc_part1_b_tests.zig");
const misc_part2_a = @import("misc_part2_a_tests.zig");
const misc_part2_b = @import("misc_part2_b_tests.zig");
const mocks_support = @import("mocks_support.zig");
const mocks_tests = @import("mocks_tests.zig");
const repo = @import("repo.zig");
const security_tests = @import("security_tests.zig");
const shard = @import("shard.zig");
const shared_libs_book_comic_tests = @import("shared_libs_book_comic_tests.zig");
const shared_libs_epub_unarch_tests = @import("shared_libs_epub_unarch_tests.zig");
const shared_libs_jof_rabook_tests = @import("shared_libs_jof_rabook_tests.zig");
const shared_libs_reflow_tests = @import("shared_libs_reflow_tests.zig");
const special_tests = @import("special_tests.zig");
const storage_tests = @import("storage_tests.zig");
const storage_tests_part2 = @import("storage_tests_part2.zig");
const storage_tests_part3 = @import("storage_tests_part3.zig");
const usb_tests = @import("usb_tests.zig");
const wireless_net_tests = @import("wireless_net_tests.zig");

pub const step_description = "Build and run the selected host unit tests (tests/zig_host)";

fn wireAll(b: *std.Build, ctx: special_tests.SpecialContext, fuzz_step: *std.Build.Step, install_fuzz_step: bool) void {
    _ = mocks_tests.wireMocksSuites(b, ctx);
    _ = core_if_host_tests.wireCoreIfHostSuites(b, ctx);
    _ = usb_tests.wireUsbSuites(b, ctx);
    _ = graphics_tests.wireGraphicsSuites(b, ctx);
    _ = hal_tests.wireHalSuites(b, ctx);
    _ = hal_tests_part2.wireHalSuites(b, ctx);
    _ = hal_tests_part3.wireHalSuites(b, ctx);
    _ = storage_tests.wireStorageSuites(b, ctx);
    _ = storage_tests_part2.wireStorageSuites(b, ctx);
    _ = storage_tests_part3.wireStorageSuites(b, ctx);
    _ = fuzz_tests.wireFuzzSuites(b, ctx);
    _ = security_tests.wireSecuritySuites(b, ctx);
    _ = special_tests.wireCoreCryptoNpuStorage(b, ctx);
    _ = wireless_net_tests.wireWirelessNetSuites(b, ctx);
    _ = misc_part1_a.wireMiscPart1A(b, ctx);
    _ = misc_part1_b.wireMiscPart1B(b, ctx);
    _ = misc_part2_a.wireMiscPart2A(b, ctx);
    _ = misc_part2_b.wireMiscPart2B(b, ctx);
    _ = shared_libs_reflow_tests.wireReflowTests(b, ctx);
    _ = shared_libs_book_comic_tests.wireBookComicAndMiscTests(b, ctx);
    _ = shared_libs_jof_rabook_tests.wireJofAndRabookTests(b, ctx);
    _ = shared_libs_epub_unarch_tests.wireEpubAndUnarchTests(b, ctx);
    _ = ereader_tests.wireEreaderTests(b, ctx);
    _ = fuzz_bench.wireBenchTests(b, ctx);
    _ = fuzz_bench.wireFuzz(b, ctx, fuzz_step, install_fuzz_step);
}

/// Run `bytes` through the host `print_file` tool so a step can show it on
/// stdout without `cat` (absent from native Windows shells).
fn addPrintStep(b: *std.Build, name: []const u8, description: []const u8, wf_name: []const u8, bytes: []const u8) void {
    const print_tool = b.addExecutable(.{
        .name = "host_print_file",
        .root_module = b.createModule(.{
            .root_source_file = repo.path(b, "zig_host/print_file.zig"),
            .target = b.graph.host,
            .optimize = .Debug,
        }),
    });
    const wf = b.addWriteFiles();
    const file = wf.add(wf_name, bytes);
    const print_cmd = b.addRunArtifact(print_tool);
    print_cmd.addFileArg(file);
    b.step(name, description).dependOn(&print_cmd.step);
}

pub fn add(
    b: *std.Build,
    host_tests_step: *std.Build.Step,
    shard_opt: ?[]const u8,
    changed_opt: ?[]const u8,
) void {
    const target = b.resolveTargetQuery(ra8_build.hostDefaultTargetQuery(b));
    const c_optimize = b.option(
        std.lang.Optimize,
        "host-optimize",
        "Optimization mode for host test executables and their glue modules (default: debug)",
    ) orelse .debug;
    const zig_optimize = b.option(
        std.lang.Optimize,
        "zig-optimize",
        "Optimization mode for in-tree Zig packages linked into host tests (default: safe)",
    ) orelse .safe;
    const suite = b.option(
        []const u8,
        "suite",
        "Host test suite selector: all, bench, core, fuzz, if, security, host, hal, graphics, misc, mocks, net, storage, usb, wireless, apps, app_<name>, board_<name>, special, crypto, npu, storage_special, c6link, wifi, xml_cpp",
    ) orelse "all";
    const filter = b.option(
        []const u8,
        "filter",
        "Only build and run host tests whose name contains this substring",
    );

    const bundle = core_hal.CoreHalBundle.init(b, target, c_optimize, zig_optimize);
    const repo_root = repo.rootPath(b);

    const check_core_step = b.step(
        "host-check-core-hal",
        "Build ra8_fake_mmap.o and all migrated Zig archives",
    );
    if (bundle.lib) |lib| check_core_step.dependOn(&lib.step);
    check_core_step.dependOn(&bundle.fake_mmap_obj.step);
    for (bundle.zig_archives.standard) |lib| {
        check_core_step.dependOn(&lib.step);
    }

    const build_only_step = b.step("host-build-only", "Compile selected host unit tests without running them");
    const test_step = host_tests_step;
    const fuzz_step = b.step("host-fuzz", "Build and smoke-run the fuzz harnesses against corpus fixtures");
    const bench_step = b.step("host-bench", "Build and run host microbenchmarks");

    // Unit tests for Zig host build helpers (sharding + affected-target selection).
    const unit_tests_step = b.step("host-unit-tests", "Run Zig unit tests for sharding and affected-target selection");
    for ([_][]const u8{ "zig_host/shard.zig", "zig_host/affected.zig" }) |test_file| {
        const ut = b.addTest(.{
            .root_module = b.createModule(.{
                .root_source_file = repo.path(b, test_file),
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

    {
        const plan = affected_plan orelse affected.Plan{
            .mode = .full,
            .run_host_tests = true,
            .affected_modules = &.{},
            .selected_tests = &.{},
        };
        const json = affected.formatJsonPlan(b.allocator, plan) catch @panic("OOM");
        addPrintStep(b, "host-select-affected", "Print JSON affected-test selection plan for -Dchanged=...", "affected_plan.json", json);
    }

    var manifest: std.ArrayList(u8) = .empty;
    var active_set_storage: std.StringHashMap(void) = undefined;
    var active_set_ptr: ?*const std.StringHashMap(void) = null;

    if (shard_opt != null or affected_plan != null) {
        var candidates: std.ArrayList([]const u8) = .empty;
        const collect_ctx: special_tests.SpecialContext = .{
            .bundle = bundle,
            .target = target,
            .c_optimize = c_optimize,
            .zig_optimize = zig_optimize,
            .suite = suite,
            .filter = filter,
            .build_step = build_only_step,
            .run_step = test_step,
            .manifest = &manifest,
            .collect_names = &candidates,
            .allocator = b.allocator,
        };
        wireAll(b, collect_ctx, fuzz_step, false);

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
    }

    const special_ctx: special_tests.SpecialContext = .{
        .bundle = bundle,
        .target = target,
        .c_optimize = c_optimize,
        .zig_optimize = zig_optimize,
        .suite = suite,
        .filter = filter,
        .build_step = build_only_step,
        .run_step = test_step,
        .manifest = &manifest,
        .selected_names = active_set_ptr,
    };
    wireAll(b, special_ctx, fuzz_step, true);
    fuzz_bench.wireBench(b, special_ctx, bench_step);

    const mocks_support_step = b.step(
        "host-mocks-support",
        "Build and install Zig mock/support archives and fake_mmap objects",
    );
    const install_mocks = b.addInstallArtifact(bundle.mocks_lib, .{});
    const install_fw_os = b.addInstallArtifact(bundle.support_fw_os, .{});
    const install_fw_if_fs = b.addInstallArtifact(bundle.support_fw_if_fs, .{});
    const install_c6_model = b.addInstallArtifact(bundle.c6_model, .{});
    const install_c6link_model = b.addInstallArtifact(bundle.support_c6link_model, .{});
    const install_mmap_obj = b.addInstallFile(bundle.fake_mmap_obj.getEmittedBin(), "lib/ra8_fake_mmap.o");
    const fake_mmap_asan_obj = mocks_support.buildFakeMmapObj(b, target, zig_optimize, bundle.c6proto, true);
    const install_mmap_asan_obj = b.addInstallFile(fake_mmap_asan_obj.getEmittedBin(), "lib/ra8_fake_mmap_asan.o");
    mocks_support_step.dependOn(&install_mocks.step);
    mocks_support_step.dependOn(&install_fw_os.step);
    mocks_support_step.dependOn(&install_fw_if_fs.step);
    mocks_support_step.dependOn(&install_c6_model.step);
    mocks_support_step.dependOn(&install_c6link_model.step);
    mocks_support_step.dependOn(&install_mmap_obj.step);
    mocks_support_step.dependOn(&install_mmap_asan_obj.step);
    const ra8_wear_level = workspace.dependency(b, "ra8_wear_level", .{ .target = target, .optimize = zig_optimize });
    const lx_fake = mocks_support.buildLxNorFakeRamLib(b, target, zig_optimize, bundle.c6proto, ra8_wear_level);
    const install_lx_fake = b.addInstallArtifact(lx_fake, .{});
    mocks_support_step.dependOn(&install_lx_fake.step);

    // Windows loader seam: ra8_fake_mmap.o must keep compiling for a native
    // Windows host (VirtualAlloc window mapping, `.CRT$XCU` constructor).
    const win_target = b.resolveTargetQuery(.{ .cpu_arch = .x86_64, .os_tag = .windows, .abi = .gnu });
    const win_c6proto = workspace.dependency(b, "ra8_c6proto", .{ .target = win_target, .optimize = zig_optimize });
    const win_fake_mmap = mocks_support.buildFakeMmapObj(b, win_target, zig_optimize, win_c6proto, false);
    const install_win_mmap = b.addInstallFile(win_fake_mmap.getEmittedBin(), "lib/ra8_fake_mmap_windows.obj");
    b.step(
        "host-fake-mmap-windows",
        "Cross-compile ra8_fake_mmap.o for x86_64-windows-gnu (installed as lib/ra8_fake_mmap_windows.obj)",
    ).dependOn(&install_win_mmap.step);

    addPrintStep(b, "host-list", "Print selected host unit test names", "selected_tests.tsv", manifest.items);
}
