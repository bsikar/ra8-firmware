//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root Zig build graph for ra8-firmware (pure Zig).
//!
//! Owns the library, host-tool, host-test, and ARM cross-build graph with zero
//! first-party C sources or headers.
//!
//! Steps (matching `zig build --help`):
//!   install (default)     Copy the slice archives to the prefix path
//!   uninstall             Remove build artifacts from the prefix path
//!   test                  Build and run the whole migrated-library slice
//!   test-zig              Run the Zig-native suites of the migrated libraries
//!   test-codecs           Run pure-Zig codec suites (fw_unarch, fw_xz, fw_deflate, fw_webp, fw_imgdec, fw_ttf)
//!   test-soup             Alias for test-codecs (retained for CI compatibility)
//!   tcpip-host            Run the ra8_ipif host harness over posix_runtime and ra8_tcpip
//!   netxduo-host          Alias for tcpip-host (retained for compatibility)
//!   arm                   Cross-build every app in tests/zig_build_graph/app_table.zig
//!   txm-hello-m33         Build the hello-world ThreadX module for CPU1 as arm/txm_hello_m33.elf
//!   txm-tour-m33          Build the syscall-tour module for CPU1 as arm/txm_tour_m33.elf
//!   txm-translate-m33     Build the translation module shell for CPU1 as arm/txm_translate_m33.elf
//!   txm-touch-led-m33     Build the touch-to-LED demo module for CPU1 as arm/txm_touch_led_m33.elf
//!   txm-module-check      Build the Zig-to-C module probes for both cores and check relocations
//!   shapes                Hold the committed app-shape ledger to ra8_add_app() declarations
//!   parity                Print the slice manifest the CMake parity check reads
//!
//! The `arm` step cross-builds every app in tests/zig_build_graph/app_table.zig
//! (plus app_table_tail.zig and app_table_m85_txm.zig): RA8D2 and RA8P1
//! Cortex-M85 images, dual-core CPU1 Cortex-M33 images, TrustZone Secure and
//! Non-Secure image pairs, and vendored middleware stacks.

const std = @import("std");
pub const app_local = @import("tests/zig_build_graph/app_local.zig");
pub const cpu1_image = @import("tests/zig_build_graph/cpu1_image.zig");
pub const cpu1_txm_hello = @import("tests/zig_build_graph/cpu1_txm_hello.zig");
pub const txm_module_object = @import("tests/zig_build_graph/txm_module_object.zig");
pub const txm_module_target = @import("tests/zig_build_graph/txm_module_target.zig");
pub const txm_module_check = @import("tests/zig_build_graph/txm_module_check.zig");
pub const cross_sources = @import("tests/zig_build_graph/cross_sources.zig");
pub const middleware = @import("tests/zig_build_graph/middleware.zig");
pub const pkg_path = @import("tests/zig_build_graph/pkg_path.zig");
pub const ns_image = @import("tests/zig_build_graph/ns_image.zig");
const ns_linker_script = @import("tests/zig_build_graph/ns_linker_script.zig");
pub const command_surface = @import("tests/zig_build_graph/command_surface.zig");
pub const app_manifest = @import("tests/zig_build_graph/app_manifest.zig");
pub const app_shapes = @import("tests/zig_build_graph/app_shapes.zig");
pub const arm_extra = @import("tests/zig_build_graph/arm_extra.zig");
pub const codec_suites = @import("tests/zig_build_graph/codec_suites.zig");
pub const tcpip_host = @import("tests/zig_build_graph/tcpip_host.zig");
pub const zig_lib_tests = @import("tests/zig_build_graph/zig_lib_tests.zig");
const workspace = @import("tests/zig_build_graph/workspace/all.zig");
pub const gen_tools = @import("tests/zig_build_graph/gen_tools.zig");
pub const dev_tools = @import("tests/zig_build_graph/dev_tools.zig");
pub const ci_tools = @import("tests/zig_build_graph/ci_tools.zig");
pub const emu_hil_tools = @import("tests/zig_build_graph/emu_hil_tools.zig");
pub const host_tools = @import("tests/zig_build_graph/host_tools.zig");
pub const host_tests = @import("tests/zig_build_graph/host_tests.zig");
pub const build_checks = @import("tests/zig_build_graph/build_checks.zig");
pub const size_gates = @import("tests/zig_build_graph/size_gates.zig");
pub const dfu_tool = @import("tests/zig_build_graph/dfu_tool.zig");

/// The root graph's own Zig test root, declared in .zig-test-contract.json
/// so `check_zig.py --test` (bsikar/ra8-ci) covers this build root too.
const build_graph_test_source = "tests/zig_build_graph/build_graph_test.zig";

pub fn build(b: *std.Build) void {
    // The modules this package exports (fw_rpc here, the widget and fw_gfx
    // ones in addWidgetModules). A consumer in another repository pins a
    // tarball of this one and calls `dependency.module("fw_rpc")`. No target
    // and no optimize mode: each takes both from whatever imports it.
    exportModule(b, "fw_rpc", workspace.dependency(b, "fw_rpc", .{}).module("fw_rpc"));
    const ra8_hal_dep = workspace.dependency(b, "ra8_hal", .{});
    exportModule(b, "ra8_regs", ra8_hal_dep.module("ra8_regs"));
    const target_model_dep = workspace.dependency(b, "ra8_target_model", .{});
    exportModule(b, "ra8_target_model", target_model_dep.module("ra8_target_model"));
    addWidgetModules(b);
    // As a dependency, those modules are all this package offers: stop before any lazy dependency.
    if (b.pkg_hash.len != 0) return;

    const target = thumb_freestanding_target(b, b.standardTargetOptions(.{}));
    const optimize = b.standardOptimizeOption(.{});

    // CMAKE_BUILD_TYPE, by its CMake name. Debug by default so every existing
    // invocation builds exactly what it did before build types existed; an unrecognised name
    // is refused rather than silently built as Debug, which is the whole
    // failure this option exists to end.
    const build_type_name = b.option(
        []const u8,
        "build-type",
        b.fmt("CMAKE_BUILD_TYPE to build at: {s} (default Debug)", .{build_type.names(b.allocator)}),
    ) orelse "Debug";
    const selected = build_type.parse(build_type_name) orelse std.debug.panic(
        "ra8: -Dbuild-type={s} is not a configuration this graph declares; it knows {s}",
        .{ build_type_name, build_type.names(b.allocator) },
    );
    const app_filter = b.option([]const u8, "app", "Build only the named firmware app in arm");
    const tool_filter = b.option([]const u8, "tool", "Build and test only the named host app or tool in tools");
    const shard_filter = b.option([]const u8, "shard", "Deterministic 1-based shard <k>/<n> for host-tests");
    const changed_filter = b.option([]const u8, "changed", "Comma-separated changed paths for affected host-tests selection");
    const production_build = (b.option(bool, "production", "Alias for -Dproduction-build (-DRA8_PRODUCTION_BUILD)") orelse false) or (b.option(bool, "production-build", "Arm ship-only guards (-DRA8_PRODUCTION_BUILD) and require RelWithDebInfo or Release") orelse false);
    const full_nsc_surface = b.option(bool, "full-nsc-surface", "Export all RA8 platform NSC veneers instead of minimal per-app consumer veneers") orelse false;
    const toolchain = b.option(
        cross_image.lld_toolchain.Toolchain,
        "toolchain",
        "ARM C/C++/linker toolchain: gcc (when arm-none-eabi-gcc is on PATH) or zigcc",
    ) orelse if (cross_build.findProgram(b, "arm-none-eabi-gcc") != null)
        cross_image.lld_toolchain.Toolchain.gcc
    else
        cross_image.lld_toolchain.Toolchain.zigcc;
    const zigcc_opt = b.option(cross_image.lld_toolchain.OptOverride, "zigcc-opt", "Optimization override for zigcc toolchain: default (Release=-Os, Debug/RelWithDebInfo=-Oz), og, os, oz") orelse .default;
    if (build_type.validateProductionBuild(production_build, selected)) |reason| std.debug.panic("{s}", .{reason});
    arm = build_type.globalsWithProduction(b.allocator, selected, cross_image.base(), production_build);
    arm.full_nsc_surface = full_nsc_surface;

    const test_step = b.step("test", "Build and run the whole migrated-library slice");
    const zig_test_step = b.step("test-zig", "Run the Zig-native suites of the migrated libraries");
    test_step.dependOn(zig_test_step);

    // The graph's own Zig tests. Everything this file encodes that a directory
    // listing cannot tell you -- the board opt-in gate, the vendored
    // suppression order, the database's JSON escaping -- is ordinary data and
    // ordinary functions, so it is unit-tested directly rather than only being
    // exercised the long way round through a build. It is also what makes the
    // repository root a Zig build root the `check_zig` gate can contract: see
    // .zig-test-contract.json beside this file.
    const graph_test_module = b.createModule(.{
        .root_source_file = b.path(build_graph_test_source),
        .target = target,
        .optimize = optimize,
    });
    // This file, imported as an ordinary module. A relative import would reach
    // outside the test's module path, and duplicating the rules into the test
    // would be testing a copy of them.
    graph_test_module.addImport("build_graph", b.createModule(.{
        .root_source_file = b.path("build.zig"),
        .target = target,
        .optimize = optimize,
    }));
    // This file and just/zig.just, so command_surface_test.zig can hold the
    // steps declared here to the recipes that expose them.
    command_surface.addSources(b, graph_test_module);
    // The committed app-shape ledger and the listfile that declares
    // ra8_add_app()'s keywords, so app_shapes_test.zig holds the cross-built
    // table to every kind of app the tree actually has.
    graph_test_module.addAnonymousImport("app_shape_ledger_source", .{
        .root_source_file = b.path(app_shapes.ledger_path),
    });

    app_manifest.addTests(b, zig_test_step, graph_test_module);
    const graph_tests = b.addTest(.{ .root_module = graph_test_module });
    zig_test_step.dependOn(&b.addRunArtifact(graph_tests).step);
    dev_tools.addTests(b, zig_test_step, optimize);
    ci_tools.addTests(b, zig_test_step, optimize);
    emu_hil_tools.addTests(b, zig_test_step, optimize);
    codec_suites.addParityTests(b, zig_test_step, graph_test_module.import_table.get("build_graph").?);

    cross_build.addSoupParityTests(b, zig_test_step, graph_test_module.import_table.get("build_graph").?);

    // The ra8app setup example (apps/board/threadx_modules/ra8app_setup_hello),
    // so the pack, sign, verify and gate walkthrough runs under `zig build
    // test` against the same module_pack and test key the build graph packs
    // with.
    const app_dep = workspace.dependency(b, "fw_app", .{});
    const setup_example_module = b.createModule(.{
        .root_source_file = b.path("apps/board/threadx_modules/ra8app_setup_hello/setup_example.zig"),
        .target = b.graph.host,
    });
    setup_example_module.addImport("module_pack", app_dep.module("module_pack"));
    setup_example_module.addImport("test_key", app_dep.module("test_key"));

    const ra8app_setup_module = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/ra8app_setup_test.zig"),
        .target = b.graph.host,
    });
    ra8app_setup_module.addImport("module_pack", app_dep.module("module_pack"));
    ra8app_setup_module.addImport("setup_example", setup_example_module);
    const ra8app_setup_tests = b.addTest(.{ .root_module = ra8app_setup_module });
    zig_test_step.dependOn(&b.addRunArtifact(ra8app_setup_tests).step);

    zig_test_step.dependOn(ra8_hal_dep.step("test"));
    zig_test_step.dependOn(ra8_hal_dep.step("freestanding-check"));
    zig_test_step.dependOn(target_model_dep.step("test"));
    const tm_parity_module = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/target_model_parity_test.zig"),
        .target = b.graph.host,
    });
    tm_parity_module.addImport("ra8_target_model", target_model_dep.module("ra8_target_model"));
    tm_parity_module.addImport("ra8_regs", ra8_hal_dep.module("ra8_regs"));
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tm_parity_module })).step);

    const arch_dep = workspace.dependency(b, "fw_arch_armv8m", .{
        .target = target,
        .optimize = optimize,
    });
    zig_test_step.dependOn(arch_dep.step("test"));
    zig_lib_tests.wire(b, zig_test_step, target, optimize, production_build);
    const fw_update_dep = workspace.dependency(b, "fw_update", .{
        .target = target,
        .optimize = optimize,
    });
    zig_test_step.dependOn(fw_update_dep.step("test"));
    const fw_layout_dep = workspace.dependency(b, "fw_layout", .{
        .target = b.graph.host,
        .optimize = optimize,
    });
    zig_test_step.dependOn(fw_layout_dep.step("test"));
    zig_test_step.dependOn(fw_layout_dep.step("freestanding-check"));

    const codecs_step = b.step("test-codecs", "Run pure-Zig codec suites (fw_unarch, fw_xz, fw_deflate, fw_webp, fw_imgdec, fw_ttf)");
    codec_suites.addSuite(b, codecs_step, target, optimize);
    const soup_step = b.step("test-soup", "Alias for test-codecs (retained for CI compatibility)");
    soup_step.dependOn(codecs_step);
    test_step.dependOn(codecs_step);

    const tcpip_host_step = b.step("tcpip-host", tcpip_host.step_description);
    tcpip_host.add(b, tcpip_host_step, target, optimize);
    const netxduo_alias_step = b.step("netxduo-host", "Alias for tcpip-host (retained for compatibility)");
    netxduo_alias_step.dependOn(tcpip_host_step);
    test_step.dependOn(tcpip_host_step);

    const tools_step = b.step("tools", host_tools.step_description);
    host_tools.add(b, tools_step, tool_filter);

    const all_apps = cross_sources.allCrossApps(b);
    const arm_step = b.step("arm", b.fmt("Cross-build {d} example apps for RA8D2 and RA8P1 (Cortex-M85)", .{all_apps.len}));
    cross_image.addCrossBuild(b, arm_step, arm, app_filter, toolchain, zigcc_opt);

    const host_tests_step = b.step("host-tests", host_tests.step_description);
    host_tests.add(b, host_tests_step, shard_filter, changed_filter);

    const txm_hello_m33_step = b.step("txm-hello-m33", cpu1_txm_hello.step_description);
    cross_image.addTxmHelloM33(b, txm_hello_m33_step, test_step, arm);
    const txm_tour_m33_step = b.step("txm-tour-m33", "Build the syscall-tour module for CPU1 (Cortex-M33) as arm/txm_tour_m33.elf");
    cross_image.addTxmTourM33(b, txm_tour_m33_step, arm);

    const txm_translate_m33_step = b.step("txm-translate-m33", "Build the translation module's shell for CPU1 (Cortex-M33) as arm/txm_translate_m33.elf");
    cross_image.addTxmTranslateM33(b, txm_translate_m33_step, arm);

    const txm_touch_led_m33_step = b.step("txm-touch-led-m33", "Build the touch-to-LED demo module for CPU1 (Cortex-M33) as arm/txm_touch_led_m33.elf");
    cross_image.addTxmTouchLedM33(b, txm_touch_led_m33_step, arm);

    // Not PATH: the cortex-m85 half needs Arm GNU 13.3, and an older
    // arm-none-eabi-gcc found first would reject the core.
    const arm_gnu_dir = b.option(
        []const u8,
        txm_module_target.toolchain_option,
        "Arm GNU Toolchain 13.3 bin directory for " ++ txm_module_check.step_name ++
            " (default " ++ txm_module_target.default_toolchain_dir ++ ")",
    ) orelse txm_module_target.default_toolchain_dir;
    const txm_module_check_step = b.step("txm-module-check", txm_module_check.step_description);
    cross_image.addTxmModuleCheck(b, txm_module_check_step, arm, arm_gnu_dir);

    // The app tree's own shape ledger: every ra8_add_app() declaration under
    // examples/ and apps/, reduced to its shape and diffed against the
    // committed file, so a new KIND of app fails this step.
    const gen_tool_step = b.step("gen-tool", gen_tools.tool_step_description);
    const gen_check_step = b.step("gen-check", gen_tools.check_step_description);
    gen_tools.add(b, gen_tool_step, gen_check_step, zig_test_step, target, optimize);
    const emit_app_zon = b.option(bool, "emit-app-zon", "Emit app.zon manifests for all CMakeLists apps under zig-out/app_zon/") orelse false;
    const checks_step = b.step("checks", build_checks.step_description);
    build_checks.add(b, checks_step, zig_test_step, target, optimize);
    const su_step = b.step("stack-usage", size_gates.stack_usage_desc);
    const sz_step = b.step("app-sizes", size_gates.app_sizes_desc);
    size_gates.add(b, su_step, sz_step, zig_test_step, target, optimize);
    const dfu_step = b.step("dfu-tool", dfu_tool.step_description);
    dfu_tool.add(b, dfu_step, zig_test_step, target, optimize);
    const shapes_step = b.step("shapes", app_shapes.step_description);
    const shape_summary = app_shapes.add(b, shapes_step, test_step, emit_app_zon);

    const parity_step = b.step("parity", "Print the slice manifest the CMake parity check reads");

    // One manifest row per cross-built app: app, linker script, and the count
    // of translation units its ELF compiles. The TU count is the number the
    // parity check compares against a real CMake configure of the same app,
    // and it is what makes a second app worth having here -- two apps with
    // different counts prove the source rules are rules.
    for (all_apps) |app| {
        const print_app = b.addSystemCommand(&.{ "printf", "%s\t%s\t%s\n" });
        print_app.addArg(app.name);
        print_app.addArg(app.linker_script);
        print_app.addArg(b.fmt("{d} TUs", .{cross_sources.crossSources(b, app).len}));
        parity_step.dependOn(&print_app.step);

        // A dual-core app gets a second row: the embedded M33 image, the
        // linker script that places it, and the units it compiles.
        if (app.cpu1) |image| {
            const app_ref = cpu1_image.App{ .name = app.name, .dir = app.dir, .board = app.board };
            const print_cpu1 = b.addSystemCommand(&.{ "printf", "%s\t%s\t%s\n" });
            print_cpu1.addArg(cpu1_image.imageName(b.allocator, app_ref));
            print_cpu1.addArg(b.pathJoin(&.{ app.dir, image.linker_script }));
            print_cpu1.addArg(b.fmt("{d} TUs -> {s}", .{
                cpu1_image.sources(b.allocator, app_ref, image).len,
                image.section,
            }));
            parity_step.dependOn(&print_cpu1.step);
        }

        // A two-project TrustZone app gets a row for its Non-Secure image: the
        // script it links with (the app's override, else the board template
        // CMake configures) and the units it compiles. Without it the manifest
        // describes one of the app's two images and nothing says so.
        if (app.ns) |image| {
            const print_ns = b.addSystemCommand(&.{ "printf", "%s\t%s\t%s\n" });
            print_ns.addArg(image.name);
            print_ns.addArg(if (image.linker_script) |named|
                b.pathJoin(&.{ app.dir, named })
            else
                b.pathJoin(&.{ ns_linker_script.board_dir, ns_linker_script.template_name }));
            print_ns.addArg(b.fmt("{d} TUs", .{ns_image.units(b, app.dir, image).len}));
            parity_step.dependOn(&print_ns.step);
        }
    }

    // The vendored-C slice's own manifest row: the SOUP tree, the porting
    // header that configures it, and the C suite that exercises it.
    const print_soup = b.addSystemCommand(&.{ "printf", "%s\t%s\t%s\n" });
    print_soup.addArg(codec_suites.slice.name);
    print_soup.addArg(codec_suites.slice.porting_header);
    print_soup.addArg(codec_suites.slice.zig_suite_path);
    parity_step.dependOn(&print_soup.step);

    // The app tree's row. Its third number is how many kinds of app the
    // cross-build table has never built: the distance left to RA8FW-332.
    app_shapes.addParityRow(b, parity_step, shape_summary);
}

// ARM cross-build slice
// Example apps cross-built for RA8D2 and RA8P1 (Cortex-M85, plus dual-core
// CPU1 Cortex-M33 and TrustZone NS images) with no CMake in the loop. Each row
// in `cross_apps` produces the .elf / .hex / .bin artifacts matching its CMake
// `ra8_add_app()` rule using the board linker scripts and selected build type.
//
// An app that also links a MIGRATED Zig library on ARM (such as power_profiler,
// which names fw_power_profile in LIBS) hits the AEABI unwind edge case:
// linking those archives can reference __aeabi_unwind_cpp_pr0/pr1, pulling
// libgcc's unwind-arm.o into a -nostdlib image against __exidx_start /
// __exidx_end / abort instead of g_ra8_ls_exidx_start / _end. The
// `zig_libraries` hook on CrossApp wires migrated Zig archives into the apps
// that request them.
//
// Nothing in CMake is changed or deleted; CMake stays authoritative.

/// The apps this slice cross-builds. The table itself lives beside the
/// source-set rules it exercises, in cross_sources.zig, because that is what
/// each entry is FOR: an app is in here when it takes an arm of an
/// ra8_add_app() rule no other app does.
pub const cross_apps = cross_sources.cross_apps;

/// The flag sets a cross configure hands each kind of translation unit, and
/// the two flags TrustZone adds. Data with tests, in its own module since
/// the TrustZone build: build.zig is at the file-size ceiling and these are measurements,
/// not wiring. Aliased here under their old names so every call site below
/// still reads as the flag set it is.
pub const arm_flags = @import("tests/zig_build_graph/arm_flags.zig");
pub const build_type = @import("tests/zig_build_graph/build_type.zig");
pub const cross_build = @import("tests/zig_build_graph/cross_build.zig");
pub const cross_image = @import("tests/zig_build_graph/cross_image.zig");
pub const device = @import("tests/zig_build_graph/device.zig");
pub const off_target = @import("tests/zig_build_graph/off_target.zig");
pub const armWarningFlags = arm_flags.warningFlags;

/// The global flag sets at the configuration THIS invocation selected, and the
/// one piece of build-wide state in this file. A configuration is a single
/// choice for the whole graph the way CMAKE_BUILD_TYPE is for a configure, and
/// threading it through ten signatures would say the same thing ten times.
/// Assembled once at the top of build() from `-Dbuild-type=`, before anything
/// below is called, so the `arm` step, both second images and every
/// compile-database row cannot disagree about which configuration they are.
var arm: build_type.Globals = undefined;

fn thumb_freestanding_target(
    b: *std.Build,
    requested: std.Build.ResolvedTarget,
) std.Build.ResolvedTarget {
    // thumb-freestanding is the Cortex-M image target in this tree: the
    // triple's baseline CPU has no M-profile features, and the firmware
    // graph assumes them (ra8_dfu's PRIMASK boot asm is the first thing
    // that fails to assemble). An unspecified CPU therefore promotes to
    // the board's Cortex-M85; an explicit -Dcpu still wins.
    const unspecified = switch (requested.query.cpu_model) {
        .baseline, .determined_by_arch_os => true,
        else => false,
    };
    if (requested.result.cpu.arch != .thumb or
        requested.result.os.tag != .freestanding or
        !unspecified)
    {
        return requested;
    }
    var promoted = requested.query;
    promoted.cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 };
    if (requested.result.abi == .eabihf and promoted.cpu_features_add.isEmpty()) {
        promoted.cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp});
    }
    return b.resolveTargetQuery(promoted);
}

fn exportModule(b: *std.Build, name: []const u8, module: *std.Build.Module) void {
    const gop = b.modules.getOrPutValue(
        b.graph.arena,
        b.graph.dupeString(name),
        module,
    ) catch @panic("OOM");
    if (gop.found_existing) {
        std.debug.panic("ra8: duplicate exported module '{s}'", .{name});
    }
}

/// The fw_widget exports (RA8FW-828): `fw_widget`, the widgets themselves,
/// which paint through the `Paint` callbacks and touch no board; and
/// `fw_widget_host`, the CPU canvas plus the Zig box, rect and widget core
/// symbols the widgets link against. Like `fw_rpc`, both take target and
/// optimize from whatever imports them.
fn addWidgetModules(b: *std.Build) void {
    const widget_dep = workspace.dependency(b, "fw_widget", .{});
    const gfx_dep = workspace.dependency(b, "fw_gfx", .{});
    exportModule(b, "fw_widget", widget_dep.module("fw_widget"));
    exportModule(b, "fw_gfx", gfx_dep.module("fw_gfx"));
    exportModule(b, "panel_paint", widget_dep.module("panel_paint"));
    exportModule(b, "fw_widget_host", widget_dep.module("fw_widget_host"));
}
