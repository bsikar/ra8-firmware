//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root Zig build graph for ra8-firmware (Zig).
//!
//! Owns the library, host-tool, host-test, and ARM cross-build graph with zero
//! C sources or headers.
//!
//! Steps (matching `zig build --help`):
//!   install (default)     Build and install the default Zig library archives to the prefix path
//!   uninstall             Remove build artifacts from the prefix path
//!   test                  Build and run the whole migrated-library slice
//!   test-zig              Run the Zig-native suites of the migrated libraries
//!   freestanding-libs     Compile-check all workspace libs/* for thumb-freestanding Cortex-M85
//!   test-codecs           Run Zig codec suites (fw_unarch, fw_xz, fw_deflate, fw_webp, fw_imgdec, fw_ttf)
//!   tcpip-host            Run the ra8_ipif host harness over posix_runtime and ra8_tcpip
//!   arm                   Cross-build every app in build/app_table.zig
//!   mod-hello-m33         Build the hello-world RMOD module for CPU1 as arm/mod_hello_m33.elf
//!   mod-tour-m33          Build the syscall-tour module for CPU1 as arm/mod_tour_m33.elf
//!   mod-translate-m33     Build the translation module shell for CPU1 as arm/mod_translate_m33.elf
//!   mod-touch-led-m33     Build the touch-to-LED demo module for CPU1 as arm/mod_touch_led_m33.elf
//!   rtos-module-check     Build the Zig-to-C module probes for both cores and check relocations
//!   shapes                Hold the committed app-shape ledger to ra8_add_app() declarations
//!   parity                Print the cross-build app manifest
//!
//! The `arm` step cross-builds every app in build/app_table.zig
//! (plus app_table_tail.zig and app_table_m85_mod.zig): EK-RA8D2, RA8P1, and
//! FPB-RA8E1 Cortex-M85 images, FPB-RA4T1 and dual-core CPU1 Cortex-M33 images,
//! TrustZone Secure and Non-Secure image pairs, and middleware stacks.

const std = @import("std");
pub const app_local = @import("build/app_local.zig");
pub const cpu1_image = @import("build/cpu1_image.zig");
pub const cpu1_mod_hello = @import("build/cpu1_mod_hello.zig");
pub const rtos_module_object = @import("build/rtos_module_object.zig");
pub const rtos_module_target = @import("build/rtos_module_target.zig");
pub const rtos_module_check = @import("build/rtos_module_check.zig");
pub const cross_sources = @import("build/cross_sources.zig");
const eil = @import("build/eil.zig");
pub const middleware = @import("build/middleware.zig");
pub const ns_image = @import("build/ns_image.zig");
const ns_linker_script = @import("build/ns_linker_script.zig");
pub const command_surface = @import("build/command_surface.zig");
pub const app_manifest = @import("build/app_manifest.zig");
pub const app_shapes = @import("build/app_shapes.zig");
pub const codec_suites = @import("build/codec_suites.zig");
pub const tcpip_host = @import("build/tcpip_host.zig");
pub const zig_lib_tests = @import("build/zig_lib_tests.zig");
pub const freestanding_lib_checks = @import("build/freestanding_lib_checks.zig");
pub const workspace = @import("build/workspace/all.zig");
pub const tools = @import("build/tools.zig");
pub const host_tools = tools.host_tools;
pub const host_tests = tools.host_tests;
pub const build_checks = @import("build/build_checks.zig");
pub const size_gates = @import("build/size_gates.zig");

/// The root graph's own Zig test root, declared in .zig-test-contract.json
/// so `check_zig.py --test` (bsikar/ra8-ci) covers this build root too.
const build_graph_test_source = "tests/zig_build_graph/build_graph.zig";

pub const ExportSpec = struct {
    name: []const u8,
    pkg: []const u8,
    mod: ?[]const u8 = null,
};

pub const exported_modules = [_]ExportSpec{
    // Core / HAL / target model / RPC
    .{ .name = "ra8_hal", .pkg = "ra8_hal" },
    .{ .name = "ra8_hal_options", .pkg = "ra8_hal" },
    .{ .name = "ra8_regs", .pkg = "ra8_hal" },
    .{ .name = "ra8_target_model", .pkg = "ra8_target_model" },
    .{ .name = "ra8_mpu", .pkg = "ra8_mpu" },
    .{ .name = "fw_rpc", .pkg = "fw_rpc" },
    .{ .name = "fw_core", .pkg = "fw_core" },
    .{ .name = "fw_arch_armv8m", .pkg = "fw_arch_armv8m" },
    .{ .name = "fw_wdt_supervisor", .pkg = "fw_wdt_supervisor" },
    .{ .name = "fw_rtos", .pkg = "fw_rtos" },
    // Boards
    .{ .name = "ra8_board_ek_ra8d2", .pkg = "ra8_board_ek_ra8d2" },
    .{ .name = "ra8_board_ra8p1", .pkg = "ra8_board_ra8p1" },
    .{ .name = "ra8_board_fpb_ra8e1", .pkg = "ra8_board_fpb_ra8e1" },
    .{ .name = "ra8_board_fpb_ra4t1", .pkg = "ra8_board_fpb_ra4t1" },
    // Net / wireless / BLE / TCP-IP
    .{ .name = "fw_c6link", .pkg = "fw_c6link" },
    .{ .name = "ra8_c6proto", .pkg = "ra8_c6proto" },
    .{ .name = "ra8_ble_host", .pkg = "ra8_ble_host" },
    .{ .name = "ra8_tcpip", .pkg = "ra8_tcpip" },
    .{ .name = "fw_wifi", .pkg = "fw_wifi" },
    // Security / OTA / DFU / RoT
    .{ .name = "fw_tls", .pkg = "fw_tls" },
    .{ .name = "fw_crypto", .pkg = "fw_crypto" },
    .{ .name = "fw_ota", .pkg = "fw_ota" },
    .{ .name = "fw_update", .pkg = "fw_update" },
    .{ .name = "ra8_dfu", .pkg = "ra8_dfu" },
    .{ .name = "ra8_rot", .pkg = "ra8_rot" },
    // Platform I/O, display PAL, USB, storage, audio
    .{ .name = "ra8_display_pal", .pkg = "ra8_display_pal" },
    .{ .name = "ra8_ext_ic", .pkg = "ra8_ext_ic" },
    .{ .name = "ra8_io", .pkg = "ra8_io" },
    .{ .name = "ra8_usb_core", .pkg = "ra8_usb_core" },
    .{ .name = "ra8_wear_level", .pkg = "ra8_wear_level" },
    .{ .name = "fw_fs", .pkg = "fw_fs" },
    .{ .name = "fw_audio", .pkg = "fw_audio" },
    // UI / graphics / fonts / apps
    .{ .name = "fw_app", .pkg = "fw_app" },
    .{ .name = "fw_ttf", .pkg = "fw_ttf" },
    .{ .name = "fw_gfx", .pkg = "fw_gfx" },
    .{ .name = "fw_ui", .pkg = "fw_ui" },
    .{ .name = "fw_widget", .pkg = "fw_widget" },
    .{ .name = "panel_paint", .pkg = "fw_widget" },
    .{ .name = "fw_widget_host", .pkg = "fw_widget" },
    .{ .name = "fw_fonts", .pkg = "fw_fonts" },
    // Codecs & NPU
    .{ .name = "fw_deflate", .pkg = "fw_deflate" },
    .{ .name = "fw_jpeg", .pkg = "fw_jpeg" },
    .{ .name = "fw_webp", .pkg = "fw_webp" },
    .{ .name = "fw_imgdec", .pkg = "fw_imgdec" },
    .{ .name = "fw_npu", .pkg = "fw_npu" },
    // OS services
    .{ .name = "fw_os", .pkg = "fw_os" },
    .{ .name = "fw_os_audio", .pkg = "fw_os_audio" },
    .{ .name = "fw_os_diagnostics", .pkg = "fw_os_diagnostics" },
    .{ .name = "fw_os_security", .pkg = "fw_os_security" },
    .{ .name = "fw_os_sync", .pkg = "fw_os_sync" },
    // External IC drivers
    .{ .name = "fw_drv_audio", .pkg = "fw_drv_audio" },
    .{ .name = "fw_drv_camera", .pkg = "fw_drv_camera" },
    .{ .name = "fw_drv_comms", .pkg = "fw_drv_comms" },
    .{ .name = "fw_drv_display", .pkg = "fw_drv_display" },
    .{ .name = "fw_drv_ext", .pkg = "fw_drv_ext" },
    .{ .name = "fw_drv_power", .pkg = "fw_drv_power" },
    .{ .name = "fw_drv_rtc", .pkg = "fw_drv_rtc" },
    .{ .name = "fw_drv_sensors", .pkg = "fw_drv_sensors" },
    // Diagnostics & logging
    .{ .name = "fw_diag", .pkg = "fw_diag" },
    .{ .name = "fw_log", .pkg = "fw_log" },
};

pub fn defaultOffTarget(target: std.Build.ResolvedTarget) bool {
    return target.result.os.tag != .freestanding;
}

pub fn build(b: *std.Build) void {
    const target = thumb_freestanding_target(b, b.standardTargetOptions(.{}));
    const optimize = b.standardOptimizeOption(.{});
    const off_target = b.option(
        bool,
        "off_target",
        "Use host stubs/shadows for guarded HAL paths (default: target.os.tag != .freestanding)",
    ) orelse defaultOffTarget(target);
    const periph_ns_alias = b.option(
        bool,
        "periph_ns_alias",
        "Reach peripherals through the IDAU bit[28]=1 Non-secure alias",
    ) orelse false;
    const ofs1 = b.option(
        []const u8,
        "ofs1",
        "OFS1 value for ra8_hal (hex or decimal; default 0xFFFFFFFF)",
    );
    const ofs1_sec = b.option(
        []const u8,
        "ofs1_sec",
        "OFS1_SEC value for ra8_hal (hex or decimal; default 0xFFFFFFFF)",
    );
    const dlm_lockdown_opt_in_dep = b.option(
        bool,
        "dlm_lockdown_opt_in",
        "Arm DLM debug-port lockdown APIs in ra8_hal",
    ) orelse false;

    const consumer_opts: workspace.Options = .{
        .target = target,
        .optimize = optimize,
        .off_target = off_target,
        .periph_ns_alias = periph_ns_alias,
        .ofs1 = ofs1,
        .ofs1_sec = ofs1_sec,
        .dlm_lockdown_opt_in = dlm_lockdown_opt_in_dep,
    };
    exportConsumerModules(b, consumer_opts);

    // As a dependency, those modules are all this package offers: stop before any lazy dependency.
    if (b.dep_prefix.len != 0) return;

    // Build configuration name (Debug, Release, RelWithDebInfo). RelWithDebInfo
    // by default (aligned with `zig build eil` and `just apps::build`); an
    // unrecognised name is refused rather than silently built.
    const explicit_build_type = b.option(
        []const u8,
        "build-type",
        b.fmt("Build configuration: {s} (default RelWithDebInfo)", .{build_type.names(b.allocator)}),
    );
    const build_type_name = explicit_build_type orelse "RelWithDebInfo";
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
    const dlm_lockdown_opt_in = dlm_lockdown_opt_in_dep or (b.option(bool, "dlm-lockdown-opt-in", "Arm DLM debug-port lockdown APIs (required for production SKU releases; see docs/ROOT_OF_TRUST.md)") orelse false);
    const allow_test_signing_key = b.option(bool, "allow-test-signing-key", "Permit libs/os/fw_app/tools/test_key.zig in mod_* verifiers (defaults to !production-build)") orelse !production_build;
    const appimg_pubkey_hex = b.option([]const u8, "appimg-pubkey", "Configured 64-hex Ed25519 .fwapp verification public key");
    const toolchain = b.option(
        cross_image.lld_toolchain.Toolchain,
        "toolchain",
        "ARM linker/C toolchain: zigcc (default, Zig + LLD) or gcc (legacy arm-none-eabi-gcc)",
    ) orelse cross_image.lld_toolchain.Toolchain.zigcc;
    const zigcc_opt = b.option(cross_image.lld_toolchain.OptOverride, "zigcc-opt", "Optimization override for zigcc toolchain: default (Release=-Os, Debug/RelWithDebInfo=-Oz), og, os, oz") orelse .default;
    if (build_type.validateProductionBuild(production_build, selected)) |reason| std.debug.panic("{s}", .{reason});
    arm = build_type.globalsWithProduction(b.allocator, selected, cross_image.base(), production_build);
    arm.full_nsc_surface = full_nsc_surface;
    arm.dlm_lockdown_opt_in = dlm_lockdown_opt_in;
    arm.allow_test_signing_key = allow_test_signing_key;
    arm.appimg_pubkey_hex = appimg_pubkey_hex;

    installDefaultArchives(b, target, optimize);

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
    // This file and just/zig.just, so command_surface.zig can hold the
    // steps declared here to the recipes that expose them.
    command_surface.addSources(b, graph_test_module);
    // The committed app-shape ledger and the listfile that declares
    // ra8_add_app()'s keywords, so app_shapes.zig holds the cross-built
    // table to every kind of app the tree actually has.
    graph_test_module.addAnonymousImport("app_shape_ledger_source", .{
        .root_source_file = b.path(app_shapes.ledger_path),
    });
    graph_test_module.addAnonymousImport("tls_client_main", .{
        .root_source_file = b.path("examples/ek_ra8d2/tls_client/src/main.zig"),
    });

    app_manifest.addTests(b, zig_test_step, graph_test_module);
    const graph_tests = b.addTest(.{ .root_module = graph_test_module });
    zig_test_step.dependOn(&b.addRunArtifact(graph_tests).step);
    tools.addCoreToolTests(b, zig_test_step, optimize);
    codec_suites.addParityTests(b, zig_test_step, graph_test_module.import_table.get("build_graph").?);

    cross_build.addMiddlewareParityTests(b, zig_test_step, graph_test_module.import_table.get("build_graph").?);

    // The fwapp setup example (examples/rtos_modules/fwapp_setup_hello),
    // so the pack, sign, verify and gate walkthrough runs under `zig build
    // test` against the same module_pack and test key the build graph packs
    // with.
    const app_dep = workspace.dependency(b, "fw_app", .{});
    const setup_example_module = b.createModule(.{
        .root_source_file = b.path("examples/rtos_modules/fwapp_setup_hello/setup_example.zig"),
        .target = b.graph.host,
    });
    setup_example_module.addImport("module_pack", app_dep.module("module_pack"));
    setup_example_module.addImport("test_key", app_dep.module("test_key"));

    const fwapp_setup_module = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/fwapp_setup.zig"),
        .target = b.graph.host,
    });
    fwapp_setup_module.addImport("module_pack", app_dep.module("module_pack"));
    fwapp_setup_module.addImport("setup_example", setup_example_module);
    const fwapp_setup_tests = b.addTest(.{ .root_module = fwapp_setup_module });
    zig_test_step.dependOn(&b.addRunArtifact(fwapp_setup_tests).step);

    const ra8_hal_host_dep = workspace.dependency(b, "ra8_hal", .{});
    const target_model_dep = workspace.dependency(b, "ra8_target_model", .{});
    zig_test_step.dependOn(ra8_hal_host_dep.step("test"));
    zig_test_step.dependOn(ra8_hal_host_dep.step("freestanding-check"));
    zig_test_step.dependOn(target_model_dep.step("test"));
    const tm_parity_module = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/target_model_parity.zig"),
        .target = b.graph.host,
    });
    tm_parity_module.addImport("ra8_target_model", target_model_dep.module("ra8_target_model"));
    tm_parity_module.addImport("ra8_regs", ra8_hal_host_dep.module("ra8_regs"));
    tm_parity_module.addImport("build_graph", graph_test_module.import_table.get("build_graph").?);
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tm_parity_module })).step);

    const arch_dep = workspace.dependency(b, "fw_arch_armv8m", .{
        .target = target,
        .optimize = optimize,
    });
    zig_test_step.dependOn(arch_dep.step("test"));
    zig_lib_tests.wire(b, zig_test_step, target, optimize, production_build);
    const freestanding_libs_step = b.step("freestanding-libs", freestanding_lib_checks.step_description);
    freestanding_lib_checks.wire(b, freestanding_libs_step);
    zig_test_step.dependOn(freestanding_libs_step);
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
    for ([_][]const u8{ "ra8_board_fpb_ra8e1", "ra8_board_fpb_ra4t1" }) |board_pkg| {
        const board_dep = workspace.dependency(b, board_pkg, .{
            .target = target,
            .optimize = optimize,
        });
        zig_test_step.dependOn(board_dep.step("test"));
    }

    const codecs_step = b.step("test-codecs", "Run Zig codec suites (fw_unarch, fw_xz, fw_deflate, fw_webp, fw_imgdec, fw_ttf)");
    codec_suites.addSuite(b, codecs_step, target, optimize);
    test_step.dependOn(codecs_step);

    const tcpip_host_step = b.step("tcpip-host", tcpip_host.step_description);
    tcpip_host.add(b, tcpip_host_step, target, optimize);
    test_step.dependOn(tcpip_host_step);

    const tools_step = b.step("tools", host_tools.step_description);
    host_tools.add(b, tools_step, tool_filter);

    const all_apps = cross_sources.allCrossApps(b);
    const arm_step = b.step("arm", b.fmt("Cross-build {d} example apps for EK-RA8D2, RA8P1, FPB-RA8E1 (CM85) and FPB-RA4T1 (CM33)", .{all_apps.len}));
    cross_image.addCrossBuild(b, arm_step, arm, app_filter, toolchain, zigcc_opt);

    const eil_board = b.option([]const u8, "board", "Target board for zig build eil (ek-ra8d2, fpb-ra8e1, fpb-ra4t1, ra8p1)") orelse "ek-ra8d2";
    const eil_only = b.option([]const u8, "only", "Optional comma-separated app filter for zig build eil");
    const eil_skip_build = b.option(bool, "skip-build", "Reuse prebuilt zig-out/arm/*.elf in zig build eil") orelse false;
    const eil_bin = b.option([]const u8, "ra8-eil", "Optional path to prebuilt ra8_eil binary");
    const eil_manifest = b.option([]const u8, "manifest", "Optional pre-exported verify manifest.json for zig build eil");
    const eil_artifacts = b.option([]const u8, "artifacts", "Artifacts output directory for zig build eil");
    const eil_jobs = b.option([]const u8, "eil-jobs", "Optional worker count (-j) passed to ra8_eil");
    const eil_emu_opt = b.option([]const u8, "emu-optimize", "Emulator optimize mode when building ra8_eil on demand") orelse "ReleaseFast";
    const eil_step = b.step("eil", eil.step_description);
    const eil_arm = arm;
    eil.add(b, eil_step, eil_arm, toolchain, zigcc_opt, .{
        .board = eil_board,
        .only = eil_only,
        .skip_build = eil_skip_build,
        .ra8_eil_bin = eil_bin,
        .manifest_path = eil_manifest,
        .artifacts_dir = eil_artifacts,
        .eil_jobs = eil_jobs,
        .emu_optimize = eil_emu_opt,
    });

    const host_tests_step = b.step("host-tests", host_tests.step_description);
    host_tests.add(b, host_tests_step, shard_filter, changed_filter);

    const mod_hello_m33_step = b.step("mod-hello-m33", cpu1_mod_hello.step_description);
    cross_image.addModHelloM33(b, mod_hello_m33_step, test_step, arm);
    const mod_tour_m33_step = b.step("mod-tour-m33", "Build the syscall-tour module for CPU1 (Cortex-M33) as arm/mod_tour_m33.elf");
    cross_image.addModTourM33(b, mod_tour_m33_step, arm);

    const mod_translate_m33_step = b.step("mod-translate-m33", "Build the translation module's shell for CPU1 (Cortex-M33) as arm/mod_translate_m33.elf");
    cross_image.addModTranslateM33(b, mod_translate_m33_step, arm);

    const mod_touch_led_m33_step = b.step("mod-touch-led-m33", "Build the touch-to-LED demo module for CPU1 (Cortex-M33) as arm/mod_touch_led_m33.elf");
    cross_image.addModTouchLedM33(b, mod_touch_led_m33_step, arm);

    // Optional override for `rtos-module-check`, which needs Arm GNU GCC 13.3+
    // for the GCC-only `-msingle-pic-base` relocation probe. Defaults to PATH
    // lookup with `/opt/arm-gnu-toolchain-*` fallbacks.
    const arm_gnu_dir = b.option(
        []const u8,
        rtos_module_target.toolchain_option,
        "Optional Arm GNU Toolchain 13.3+ bin directory for " ++ rtos_module_check.step_name ++
            " (default: PATH, then /opt/arm-gnu-toolchain-*)",
    );
    const rtos_module_check_step = b.step("rtos-module-check", rtos_module_check.step_description);
    cross_image.addRtosModuleCheck(b, rtos_module_check_step, arm, arm_gnu_dir);

    // The app tree's own shape ledger: every ra8_add_app() declaration under
    // examples/ and apps/, reduced to its shape and diffed against the
    // committed file, so a new KIND of app fails this step.
    const gen_tool_step = b.step("gen-tool", tools.gen_tool_desc);
    const gen_check_step = b.step("gen-check", tools.gen_check_desc);
    tools.addGenTools(b, gen_tool_step, gen_check_step, zig_test_step, target, optimize);
    const checks_step = b.step("checks", build_checks.step_description);
    build_checks.add(b, checks_step, zig_test_step, target, optimize);
    const su_step = b.step("stack-usage", size_gates.stack_usage_desc);
    const sz_step = b.step("app-sizes", size_gates.app_sizes_desc);
    size_gates.add(b, su_step, sz_step, zig_test_step, target, optimize);
    const dfu_step = b.step("dfu-tool", tools.dfu_step_desc);
    tools.addDfuTool(b, dfu_step, zig_test_step, target, optimize);
    const shapes_step = b.step("shapes", app_shapes.step_description);
    const shape_summary = app_shapes.add(b, shapes_step, test_step);

    const parity_step = b.step("parity", "Print the cross-build app manifest");
    addParityPrintStep(b, parity_step, all_apps, shape_summary);
}

// ARM cross-build slice
// Example apps cross-built for EK-RA8D2, RA8P1, FPB-RA8E1 (Cortex-M85), and
// FPB-RA4T1 (Cortex-M33, plus dual-core
// CPU1 Cortex-M33 and TrustZone NS images) directly through `zig build`. Each
// row in `cross_apps` produces .elf / .hex / .bin artifacts using the board
// linker scripts and selected build type.
//
// An app that also links a MIGRATED Zig library on ARM (such as power_profiler,
// which names fw_power_profile in LIBS) hits the AEABI unwind edge case:
// linking those archives can reference __aeabi_unwind_cpp_pr0/pr1, pulling
// libgcc's unwind-arm.o into a -nostdlib image against __exidx_start /
// __exidx_end / abort instead of g_ra8_ls_exidx_start / _end. The
// `zig_libraries` hook on CrossApp wires migrated Zig archives into the apps
// that request them.
//

/// The apps this slice cross-builds. The table itself lives beside the
/// source-set rules it exercises, in cross_sources.zig, because that is what
/// each entry is FOR: an app is in here when it takes an arm of an
/// ra8_add_app() rule no other app does.
pub const cross_apps = cross_sources.cross_apps;

/// The flag sets a cross configure hands each kind of translation unit, and
/// the two flags TrustZone adds. Data with tests, in its own module since
/// the TrustZone build: kept separate from build.zig because these are measurements,
/// not wiring. Aliased here under their old names so every call site below
/// still reads as the flag set it is.
pub const arm_flags = @import("build/arm_flags.zig");
pub const build_type = @import("build/build_type.zig");
pub const cross_build = @import("build/cross_build.zig");
pub const cross_image = @import("build/cross_image.zig");
pub const device = @import("build/device.zig");
pub const elf_tool = @import("build/elf_tool.zig");

/// The global flag sets at the configuration THIS invocation selected, and the
/// one piece of build-wide state in this file. A configuration is a single
/// choice for the whole graph (Debug, Release, RelWithDebInfo), and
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

fn exportConsumerModules(b: *std.Build, opts: workspace.Options) void {
    for (exported_modules) |spec| {
        const dep = workspace.dependency(b, spec.pkg, workspace.scopedOpts(spec.pkg, opts));
        exportModule(b, spec.name, dep.module(spec.mod orelse spec.name));
    }
}

fn installDefaultArchives(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const dep_opts: workspace.Options = .{ .target = target, .optimize = optimize };
    const archives = [_]struct { name: []const u8, mod: *std.Build.Module }{
        .{ .name = "fw_core", .mod = workspace.dependency(b, "fw_core", dep_opts).module("fw_core") },
        .{ .name = "fw_deflate", .mod = b.createModule(.{
            .root_source_file = b.path("libs/codecs/fw_deflate/src/root.zig"),
            .target = target,
            .optimize = optimize,
        }) },
        .{ .name = "fw_mem", .mod = workspace.dependency(b, "fw_mem", dep_opts).module("fw_mem") },
    };
    const is_freestanding = target.result.os.tag == .freestanding;
    for (archives) |entry| {
        const lib = b.addLibrary(.{
            .name = entry.name,
            .linkage = .static,
            .root_module = entry.mod,
        });
        lib.link_function_sections = true;
        lib.link_data_sections = true;
        lib.bundle_compiler_rt = !is_freestanding;
        b.installArtifact(lib);
    }
}

fn addParityPrintStep(
    b: *std.Build,
    parity_step: *std.Build.Step,
    all_apps: []const cross_sources.CrossApp,
    shape_summary: app_shapes.Summary,
) void {
    var out: std.Io.Writer.Allocating = .init(b.allocator);
    for (all_apps) |app| {
        out.writer.print("{s}\t{s}\t{d} TUs\n", .{
            app.name,
            app.linker_script,
            cross_sources.crossSources(b, app).len,
        }) catch @panic("OOM");

        if (app.cpu1) |image| {
            const app_ref = cpu1_image.App{ .name = app.name, .dir = app.dir, .board = app.board };
            out.writer.print("{s}\t{s}\t1 Zig entry -> {s}\n", .{
                cpu1_image.imageName(b.allocator, app_ref),
                b.pathJoin(&.{ app.dir, image.linker_script }),
                image.section,
            }) catch @panic("OOM");
        }

        if (app.ns) |image| {
            const ns_ld = if (image.linker_script) |named|
                b.pathJoin(&.{ app.dir, named })
            else
                b.pathJoin(&.{ ns_linker_script.board_dir, ns_linker_script.template_name });
            out.writer.print("{s}\t{s}\t{d} Zig units\n", .{
                image.name,
                ns_ld,
                image.app_sources.len + image.zig_sources.len,
            }) catch @panic("OOM");
        }
    }
    out.writer.writeAll(app_shapes.formatParityRow(b, shape_summary)) catch @panic("OOM");

    const wf = b.addWriteFiles();
    const manifest_file = wf.add("parity_manifest.tsv", out.toOwnedSlice() catch @panic("OOM"));
    const printer_src = wf.add("parity_print.zig",
        \\const std = @import("std");
        \\const manifest = @embedFile("manifest");
        \\pub fn main(init: std.process.Init) !void {
        \\    var buf: [4096]u8 = undefined;
        \\    var stdout = std.Io.File.stdout().writer(init.io, &buf);
        \\    try stdout.interface.writeAll(manifest);
        \\    try stdout.interface.flush();
        \\}
        \\
    );
    const printer_mod = b.createModule(.{
        .root_source_file = printer_src,
        .target = b.graph.host,
    });
    printer_mod.addAnonymousImport("manifest", .{ .root_source_file = manifest_file });
    const printer = b.addExecutable(.{
        .name = "parity_print",
        .root_module = printer_mod,
    });
    parity_step.dependOn(&b.addRunArtifact(printer).step);
}
