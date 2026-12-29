//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig compilation unit builders for ARM firmware images (`main.zig`, board boot
//! units, TrustZone NSC veneers) and native Zig `@import(...)` module wiring.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const app_table = @import("app_table.zig");
const arm_flags = @import("arm_flags.zig");
const cross_build = @import("cross_build.zig");
const cross_sources = @import("cross_sources.zig");
const device = @import("device.zig");
const lld_toolchain = @import("lld_toolchain.zig");
const CrossApp = app_table.CrossApp;

const ModuleBinding = struct {
    import_name: []const u8,
    pkg_name: []const u8,
    module_name: []const u8,
};

fn sameMod(comptime name: []const u8) ModuleBinding {
    return .{ .import_name = name, .pkg_name = name, .module_name = name };
}

pub const universal_firmware_modules = [_]ModuleBinding{
    sameMod("fw_core"),
    sameMod("fw_arch_armv8m"),
    .{ .import_name = "fw_if", .pkg_name = "if", .module_name = "fw_if" },
    .{ .import_name = "fw_if_api", .pkg_name = "if", .module_name = "fw_if_api" },
    sameMod("if_ra8_cgc"),
    sameMod("if_ra8_gpt"),
    sameMod("if_ra8_vfs"),
    sameMod("ra8_hal"),
    .{ .import_name = "ra8_regs", .pkg_name = "ra8_hal", .module_name = "ra8_regs" },
    sameMod("ra8_io"),
    sameMod("fw_rtos"),
    .{ .import_name = "rtos_runtime", .pkg_name = "fw_rtos", .module_name = "rtos_runtime" },
    .{ .import_name = "network_provision", .pkg_name = "ra8_net_provision", .module_name = "network_provision" },
    sameMod("ra8_display_pal"),
    sameMod("ra8_net_pal"),
    sameMod("ra8_usb_pal"),
    sameMod("ra8_usb_core"),
    .{ .import_name = "usb_types", .pkg_name = "ra8_usb_core", .module_name = "usb_types" },
    .{ .import_name = "ra8_usb_core_runtime", .pkg_name = "ra8_usb_core", .module_name = "ra8_usb_core_runtime" },
    .{ .import_name = "ux_dcd_ra8_usb", .pkg_name = "ra8_usb_core", .module_name = "ux_dcd_ra8_usb" },
    sameMod("ra8_tcpip"),
    .{ .import_name = "net_types", .pkg_name = "ra8_tcpip", .module_name = "net_types" },
    sameMod("ra8_wear_level"),
    .{ .import_name = "ra8_wear_level_nor", .pkg_name = "ra8_wear_level", .module_name = "ra8_wear_level_nor" },
    .{ .import_name = "ra8_lx_fs_backend", .pkg_name = "ra8_wear_level", .module_name = "ra8_lx_fs_backend" },
    .{ .import_name = "ra8_lx_xspi", .pkg_name = "ra8_wear_level", .module_name = "ra8_lx_xspi" },
    sameMod("ra8_devcfg"),
    sameMod("ra8_rot"),
    sameMod("ra8_tz_secure_boot"),
    sameMod("ra8_mpu"),
    sameMod("ra8_c6proto"),
    sameMod("fw_gfx"),
    sameMod("fw_fs"),
    sameMod("fw_tls"),
    sameMod("fw_crypto"),
    sameMod("fw_secure_app"),
    sameMod("fw_mem"),
};

pub const declared_workspace_modules = [_][]const u8{
    "fw_app",           "fw_audio",           "fw_batt",
    "fw_box",           "fw_c6link",          "fw_cache_store",
    "fw_camera",        "fw_camera_io",       "fw_compress",
    "fw_deflate",       "fw_epd_cal",         "fw_fonts",
    "fw_ftl",           "fw_imgdec",          "fw_jpeg",
    "fw_keyboard",      "fw_layout",          "fw_lsm6dso",
    "fw_mem",           "fw_modem_at",        "fw_net_policy",
    "fw_npu",           "fw_ota",             "fw_ov5640",
    "fw_power_profile", "fw_rpc",             "fw_rpc_rtos",
    "fw_touch_cal",     "fw_ttf",             "fw_ui",
    "fw_unarch",        "fw_update",          "fw_wdt_supervisor",
    "fw_webp",          "fw_widget",          "fw_wifi",
    "fw_xml",           "ra8_ble_host",       "ra8_dfu",
    "ra8_dfu_device",   "ra8_rot_launch",     "ra8_sdfont",
    "ra8_sdmmc_spi",    "ra8_tz_secure_boot",
};

fn addImportIfMissing(module: *std.Build.Module, name: []const u8, dep_mod: *std.Build.Module) void {
    if (!module.import_table.contains(name)) module.addImport(name, dep_mod);
}

fn isDeclaredWorkspaceModule(name: []const u8) bool {
    for (declared_workspace_modules) |c| if (std.mem.eql(u8, name, c)) return true;
    return false;
}

fn armMod(
    b: *std.Build,
    src: std.Build.LazyPath,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = src,
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
}

fn createBootOptionsModule(b: *std.Build, app: CrossApp) *std.Build.Module {
    const options = b.addOptions();
    const values = cross_sources.bootOptions(app);
    const boot = @typeInfo(cross_sources.BootOptions).@"struct";
    inline for (boot.field_names, boot.field_types) |name, field_type| {
        options.addOption(field_type, name, @field(values, name));
    }
    return options.createModule();
}

fn applyBootOptions(b: *std.Build, app: CrossApp, module: *std.Build.Module) void {
    module.addImport("boot_options", createBootOptionsModule(b, app));
}

pub fn resolveBoardModule(
    b: *std.Build,
    board_dir: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) ?struct { concrete_name: []const u8, module: *std.Build.Module } {
    const board_name = std.fs.path.basename(board_dir);
    if (std.mem.eql(u8, board_name, "ra8_board_ek_ra8d2") or std.mem.eql(u8, board_name, "ra8_board_ra8p1")) {
        return .{
            .concrete_name = board_name,
            .module = workspace.dependency(b, board_name, .{ .target = target, .optimize = optimize }).module(board_name),
        };
    }
    if (std.mem.eql(u8, board_name, "ra8_board_fpb_ra8e1") or std.mem.eql(u8, board_name, "ra8_board_fpb_ra4t1")) {
        return .{
            .concrete_name = board_name,
            .module = armMod(b, b.path(b.fmt("{s}/src/{s}.zig", .{ board_dir, board_name })), target, optimize),
        };
    }
    return null;
}

fn addExampleHelpersImport(
    b: *std.Build,
    module: *std.Build.Module,
    board_dir: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    if (module.import_table.contains("example_helpers")) return;
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    const helpers_mod = armMod(b, b.path("examples/ek_ra8d2/common/example_helpers/src/root.zig"), target, optimize);
    const deps = [_]ModuleBinding{
        sameMod("fw_core"),
        .{ .import_name = "fw_if_api", .pkg_name = "if", .module_name = "fw_if_api" },
        sameMod("ra8_hal"),
        sameMod("ra8_io"),
        sameMod("fw_fs"),
        sameMod("fw_app"),
        sameMod("fw_box"),
        sameMod("fw_gfx"),
        sameMod("fw_ui"),
        sameMod("fw_widget"),
        sameMod("ra8_display_pal"),
        sameMod("ra8_usb_pal"),
        sameMod("ra8_sdmmc_spi"),
        .{ .import_name = "usb_types", .pkg_name = "ra8_usb_core", .module_name = "usb_types" },
        .{ .import_name = "ra8_usb_core_runtime", .pkg_name = "ra8_usb_core", .module_name = "ra8_usb_core_runtime" },
        .{ .import_name = "ux_dcd_ra8_usb", .pkg_name = "ra8_usb_core", .module_name = "ux_dcd_ra8_usb" },
        .{ .import_name = "rtos_runtime", .pkg_name = "fw_rtos", .module_name = "rtos_runtime" },
    };
    for (deps) |binding| {
        helpers_mod.addImport(binding.import_name, workspace.dependency(b, binding.pkg_name, dep_args).module(binding.module_name));
    }
    if (resolveBoardModule(b, board_dir, target, optimize)) |board| helpers_mod.addImport("ra8_board", board.module);
    helpers_mod.addAnonymousImport("ahem_ttf", .{ .root_source_file = b.path("tests/fixtures/ahem.ttf") });
    module.addImport("example_helpers", helpers_mod);
}

pub fn addFirmwareImports(
    b: *std.Build,
    module: *std.Build.Module,
    board_dir: []const u8,
    libraries: []const []const u8,
    zig_libraries: []const []const u8,
    off_target_libs: []const []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    for (universal_firmware_modules) |binding| {
        if (module.import_table.contains(binding.import_name)) continue;
        module.addImport(binding.import_name, workspace.dependency(b, binding.pkg_name, dep_args).module(binding.module_name));
    }
    if (target.result.os.tag != .freestanding) {
        addImportIfMissing(module, "ra8_posix", workspace.dependency(b, "ra8_posix", dep_args).module("ra8_posix"));
    }
    if (resolveBoardModule(b, board_dir, target, optimize)) |board| {
        addImportIfMissing(module, "ra8_board", board.module);
        addImportIfMissing(module, board.concrete_name, board.module);
    }
    for ([_][]const []const u8{ libraries, zig_libraries, off_target_libs }) |list| {
        for (list) |raw_name| {
            if (std.mem.eql(u8, raw_name, "ra8_c6_camera_server") and target.result.os.tag == .freestanding) {
                addImportIfMissing(module, "c6_camera_server", workspace.dependency(b, "ra8_c6_camera_server", dep_args).module("c6_camera_server"));
                continue;
            }
            const lib_name = if (std.mem.eql(u8, raw_name, "ra8_nimble_c6link")) "ra8_ble_host" else raw_name;
            if (!isDeclaredWorkspaceModule(lib_name) or module.import_table.contains(lib_name)) continue;
            module.addImport(lib_name, workspace.dependency(b, lib_name, dep_args).module(lib_name));
        }
    }
    addExampleHelpersImport(b, module, board_dir, target, optimize);
}

pub const AppBuildPolicy = struct {
    production_build: bool = false,
    allow_test_signing_key: bool = true,
    appimg_pubkey_hex: ?[]const u8 = null,
};

fn createAppMainModule(
    b: *std.Build,
    app: CrossApp,
    root: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    policy: AppBuildPolicy,
) *std.Build.Module {
    const module = armMod(b, b.path(b.pathJoin(&.{ app.dir, root })), target, optimize);
    for (app.zig_main_imports) |import| {
        const imp_mod = if (import.dep) |dep_name|
            workspace.dependency(b, dep_name, if (std.mem.eql(u8, dep_name, "ra8_nsc")) .{
                .production_build = policy.production_build,
                .allow_test_signing_key = policy.allow_test_signing_key,
                .appimg_pubkey_hex = policy.appimg_pubkey_hex,
            } else .{}).module(import.module.?)
        else
            armMod(b, b.path(import.path.?), target, optimize);
        module.addImport(import.name, imp_mod);
    }
    addFirmwareImports(b, module, app.board, app.libraries, app.zig_libraries, app.off_target_libs, target, optimize);
    if (std.mem.eql(u8, app.name, "fw_sys_diag_hil")) {
        const fw_log_mod = armMod(b, b.path("libs/core/fw_log/src/root.zig"), target, optimize);
        const fw_diag_mod = armMod(b, b.path("libs/core/fw_diag/src/root.zig"), target, optimize);
        fw_diag_mod.addImport("fw_log", fw_log_mod);
        addImportIfMissing(module, "fw_log", fw_log_mod);
        addImportIfMissing(module, "fw_diag", fw_diag_mod);
    }
    return module;
}

pub fn zigMain(
    b: *std.Build,
    app: CrossApp,
    root: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    policy: AppBuildPolicy,
) std.Build.LazyPath {
    return b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(root) }),
        .root_module = createAppMainModule(b, app, root, target, optimize, policy),
    }).getEmittedBin();
}

pub fn zigEntryWithBoot(
    b: *std.Build,
    app: CrossApp,
    root: []const u8,
    vector_table_unit: []const u8,
    system_init_unit: []const u8,
    tz_init_unit: ?[]const u8,
    extra_boot_units: []const []const u8,
    nsc_opts_opt: ?cross_sources.NscOptions,
    uses_rtos: bool,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    policy: AppBuildPolicy,
) std.Build.LazyPath {
    const app_mod = createAppMainModule(b, app, root, target, optimize, policy);
    const vt_mod = armMod(b, b.path(vector_table_unit), target, optimize);
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    const fw_core_dep = workspace.dependency(b, "fw_core", dep_args);
    const fw_arch_mod = workspace.dependency(b, "fw_arch_armv8m", dep_args).module("fw_arch_armv8m");
    const ra8_hal_mod = workspace.dependency(b, "ra8_hal", dep_args).module("ra8_hal");
    const fw_core_mod = fw_core_dep.module("fw_core");
    const freestanding_mod = fw_core_dep.module("freestanding");

    const boot_opts_mod = createBootOptionsModule(b, app);
    const tz_path = tz_init_unit orelse "libs/hal/ra8_hal/src/boot/trustzone_init.zig";
    const tz_mod = armMod(b, b.path(tz_path), target, optimize);
    tz_mod.addImport("boot_options", boot_opts_mod);
    tz_mod.addImport("fw_core", fw_core_mod);
    tz_mod.addImport("ra8_hal", ra8_hal_mod);
    tz_mod.addImport("ra8_tz_secure_boot", workspace.dependency(b, "ra8_tz_secure_boot", dep_args).module("ra8_tz_secure_boot"));
    if (resolveBoardModule(b, app.board, target, optimize)) |board| {
        tz_mod.addImport("ra8_board", board.module);
        tz_mod.addImport(board.concrete_name, board.module);
    }

    const sys_mod = armMod(b, b.path(system_init_unit), target, optimize);
    sys_mod.addImport("ra8_mpu", workspace.dependency(b, "ra8_mpu", dep_args).module("ra8_mpu"));
    sys_mod.addImport("ra8_hal", ra8_hal_mod);
    sys_mod.addImport("trustzone_init", tz_mod);
    sys_mod.addImport("boot_options", boot_opts_mod);

    var src_buf: std.ArrayList(u8) = .empty;
    src_buf.appendSlice(b.allocator,
        \\const app_main = @import("app_main");
        \\const vector_table = @import("vector_table");
        \\const system_init = @import("system_init");
        \\const fw_core = @import("fw_core");
        \\const fw_arch = @import("fw_arch_armv8m");
        \\const ra8_hal = @import("ra8_hal");
        \\const freestanding = @import("freestanding");
        \\const Startup = vector_table.BindStartupWith(app_main, system_init.systemInit, .{
        \\    .isr_dispatch = ra8_hal.abi.ra8_isr_dispatch,
        \\});
        \\export fn ra8_systick_default() callconv(.c) void {
        \\    fw_core.time.systickHandler();
        \\}
        \\comptime {
        \\    _ = freestanding;
        \\    _ = &fw_arch.exception.ra8_exception_report;
        \\    _ = &fw_arch.exception.ra8_exception_report_nmi;
        \\    Startup.exportVectors();
        \\
    ) catch @panic("OOM");
    for (extra_boot_units, 0..) |_, idx| {
        src_buf.appendSlice(b.allocator, b.fmt("    _ = @import(\"boot_extra_{d}\");\n", .{idx})) catch @panic("OOM");
    }
    if (nsc_opts_opt != null) {
        src_buf.appendSlice(b.allocator, "    _ = @import(\"ra8_nsc_unit\");\n") catch @panic("OOM");
    }
    if (uses_rtos) {
        src_buf.appendSlice(b.allocator, "    _ = @import(\"rtos_runtime\");\n") catch @panic("OOM");
    }
    src_buf.appendSlice(b.allocator, "}\n") catch @panic("OOM");

    const entry_src = b.addWriteFiles().add("ra8_entry.zig", src_buf.items);
    const entry_mod = armMod(b, entry_src, target, optimize);
    entry_mod.addImport("app_main", app_mod);
    entry_mod.addImport("vector_table", vt_mod);
    entry_mod.addImport("system_init", sys_mod);
    entry_mod.addImport("fw_core", fw_core_mod);
    entry_mod.addImport("fw_arch_armv8m", fw_arch_mod);
    entry_mod.addImport("ra8_hal", ra8_hal_mod);
    entry_mod.addImport("freestanding", freestanding_mod);

    for (extra_boot_units, 0..) |unit_path, idx| {
        const bmod = armMod(b, b.path(unit_path), target, optimize);
        bmod.addImport("fw_arch_armv8m", fw_arch_mod);
        bmod.addImport("ra8_hal", ra8_hal_mod);
        bmod.addImport("fw_core", fw_core_mod);
        entry_mod.addImport(b.fmt("boot_extra_{d}", .{idx}), bmod);
    }
    if (nsc_opts_opt) |nsc_opts| {
        const nsc_mod = armMod(b, b.path("libs/security/ra8_nsc/src/root.zig"), target, optimize);
        const options = b.addOptions();
        options.addOption(bool, "trust_zone", nsc_opts.trust_zone);
        options.addOption(bool, "app_uart_log", nsc_opts.app_uart_log);
        options.addOption(bool, "has_ek_ra8d2_panel", nsc_opts.has_ek_ra8d2_panel);
        options.addOption(bool, "full_nsc_surface", nsc_opts.full_nsc_surface);
        options.addOption([]const []const u8, "modules", nsc_opts.modules);
        options.addOption(bool, "has_ra8_io", true);
        nsc_mod.addOptions("nsc_options", options);
        for ([_][]const u8{ "fw_core", "ra8_hal", "ra8_io", "ra8_board_ek_ra8d2", "ra8_net_pal", "fw_secure_app", "fw_wdt_supervisor" }) |name| {
            nsc_mod.addImport(name, workspace.dependency(b, name, dep_args).module(name));
        }
        entry_mod.addImport("ra8_nsc_unit", nsc_mod);
    }
    if (uses_rtos) {
        entry_mod.addImport("rtos_runtime", workspace.dependency(b, "fw_rtos", dep_args).module("rtos_runtime"));
    }

    return b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(root) }),
        .root_module = entry_mod,
    }).getEmittedBin();
}

pub fn zigWeakVectorsObject(
    b: *std.Build,
    app: CrossApp,
    vector_table_unit: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const weak_src = b.addWriteFiles().add("ra8_weak_vectors.zig",
        \\const vector_table = @import("vector_table");
        \\fn defaultSysTickBridge() callconv(.naked) void {
        \\    asm volatile ("b ra8_systick_default");
        \\}
        \\comptime {
        \\    vector_table.exportWeakHandlersWith(.{
        \\        .sys_tick = &defaultSysTickBridge,
        \\    });
        \\}
        \\
    );
    const weak_mod = armMod(b, weak_src, target, optimize);
    weak_mod.addImport("vector_table", armMod(b, b.path(vector_table_unit), target, optimize));
    return b.addObject(.{
        .name = b.fmt("{s}_weak_vectors", .{app.name}),
        .root_module = weak_mod,
    }).getEmittedBin();
}

pub fn zigBootObject(
    b: *std.Build,
    app: CrossApp,
    unit: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = armMod(b, b.path(unit), target, optimize);
    applyBootOptions(b, app, module);
    addFirmwareImports(b, module, app.board, app.libraries, app.zig_libraries, app.off_target_libs, target, optimize);
    return b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(unit) }),
        .root_module = module,
    }).getEmittedBin();
}

pub fn zigNscObject(
    b: *std.Build,
    app: CrossApp,
    nsc_opts: cross_sources.NscOptions,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = armMod(b, b.path("libs/security/ra8_nsc/src/root.zig"), target, optimize);
    const options = b.addOptions();
    options.addOption(bool, "trust_zone", nsc_opts.trust_zone);
    options.addOption(bool, "app_uart_log", nsc_opts.app_uart_log);
    options.addOption(bool, "has_ek_ra8d2_panel", nsc_opts.has_ek_ra8d2_panel);
    options.addOption(bool, "full_nsc_surface", nsc_opts.full_nsc_surface);
    options.addOption([]const []const u8, "modules", nsc_opts.modules);
    options.addOption(bool, "has_ra8_io", true);
    module.addOptions("nsc_options", options);
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    for ([_][]const u8{ "fw_core", "ra8_hal", "ra8_io", "ra8_board_ek_ra8d2", "ra8_net_pal", "fw_secure_app", "fw_wdt_supervisor" }) |name| {
        module.addImport(name, workspace.dependency(b, name, dep_args).module(name));
    }
    return b.addObject(.{
        .name = b.fmt("{s}_ra8_nsc", .{app.name}),
        .root_module = module,
    }).getEmittedBin();
}

const StandaloneTarget = struct {
    cpu_model: *const std.Target.Cpu.Model,
    rt_cpu: lld_toolchain.Cpu,
    select_flags: []const []const u8,
};

fn standaloneTargetFor(b: *std.Build, board: []const u8) StandaloneTarget {
    const force_m33 = if (b.graph.environ_map.get("RA8_ZIG_EIL_M33")) |v| std.mem.eql(u8, v, "1") else false;
    if (std.mem.endsWith(u8, board, "fpb_ra4t1") or (force_m33 and std.mem.endsWith(u8, board, "fpb_ra8e1"))) {
        return .{ .cpu_model = &std.Target.arm.cpu.cortex_m33, .rt_cpu = .cortex_m33, .select_flags = &arm_flags.m33_cpu_select_flags };
    }
    return .{ .cpu_model = &std.Target.arm.cpu.cortex_m85, .rt_cpu = .cortex_m85, .select_flags = &arm_flags.cpu_select_flags };
}

pub fn addStandaloneBoardZigApp(
    b: *std.Build,
    arm_step: *std.Build.Step,
    tools: cross_build.Tools,
    app: CrossApp,
) void {
    const spec = standaloneTargetFor(b, app.board);
    const arm_target = b.resolveTargetQuery(arm_flags.hardFloatQuery(spec.cpu_model, null));
    const board_name = std.fs.path.basename(app.board);

    const link = lld_toolchain.startLink(b, tools.zigcc, tools.gcc);
    lld_toolchain.addLinkArgs(link, tools.zigcc, spec.select_flags);
    lld_toolchain.addLinkArgs(link, tools.zigcc, device.linkFlags(app.board));
    lld_toolchain.addLinkArgs(link, tools.zigcc, &arm_flags.link_flags);
    link.addPrefixedFileArg("-T", b.path(app.linker_script));
    const map = link.addPrefixedOutputFileArg(lld_toolchain.mapPrefix(tools.zigcc), b.fmt("{s}.map", .{app.name}));
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{app.name}));

    const board_mod = armMod(b, b.path(b.fmt("{s}/src/{s}.zig", .{ app.board, board_name })), arm_target, .ReleaseSmall);
    const startup_mod = armMod(b, b.path(b.fmt("{s}/src/boot/startup.zig", .{app.board})), arm_target, .ReleaseSmall);
    const main_mod = armMod(b, b.path(b.fmt("{s}/{s}", .{ app.dir, app.zig_main orelse "src/main.zig" })), arm_target, .ReleaseSmall);
    main_mod.addImport("ra8_board", board_mod);
    main_mod.addImport(board_name, board_mod);

    const entry_src = b.addWriteFiles().add("standalone_entry.zig",
        \\const app_main = @import("app_main");
        \\const ra8_board = @import("ra8_board");
        \\const startup = @import("startup");
        \\const Startup = startup.BindStartup(app_main.main);
        \\comptime { _ = ra8_board; Startup.exportVectors(); }
        \\
    );
    const entry_mod = armMod(b, entry_src, arm_target, .ReleaseSmall);
    entry_mod.addImport("app_main", main_mod);
    entry_mod.addImport("ra8_board", board_mod);
    entry_mod.addImport("startup", startup_mod);
    link.addFileArg(b.addObject(.{ .name = b.fmt("{s}_entry", .{app.name}), .root_module = entry_mod }).getEmittedBin());
    if (tools.zigcc != null) {
        lld_toolchain.addRuntimeLib(link, tools.zigcc, spec.rt_cpu);
    } else {
        link.addArg("-lgcc");
    }
    const elf = lld_toolchain.finalizeElf(b, tools.zigcc, raw_elf, b.fmt("{s}.elf", .{app.name}));
    const hex = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "ihex", &.{}, elf, b.fmt("{s}.hex", .{app.name}));
    const bin = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "binary", &.{}, elf, b.fmt("{s}.bin", .{app.name}));

    for ([_]struct { f: std.Build.LazyPath, ext: []const u8 }{
        .{ .f = elf, .ext = "elf" },
        .{ .f = hex, .ext = "hex" },
        .{ .f = bin, .ext = "bin" },
        .{ .f = map, .ext = "map" },
    }) |out| {
        arm_step.dependOn(&b.addInstallFileWithDir(out.f, .{ .custom = "arm" }, b.fmt("{s}.{s}", .{ app.name, out.ext })).step);
    }
}
