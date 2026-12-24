//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig compilation unit builders for ARM firmware images (`main.zig`, board boot
//! units, TrustZone NSC veneers) and native Zig `@import(...)` module graph
//! wiring (`RA8FW-1923`).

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

/// Core and shared workspace modules exposed natively via `@import(...)` to
/// every ARM firmware Zig compilation unit. All entries resolve to zero-export
/// facades or pure-Zig libraries so importing them never collides with the
/// static archives linked during Stage-2 migration.
pub const universal_firmware_modules = [_]ModuleBinding{
    .{ .import_name = "fw_core", .pkg_name = "fw_core", .module_name = "fw_core" },
    .{ .import_name = "fw_if", .pkg_name = "if", .module_name = "fw_if" },
    .{ .import_name = "fw_if_api", .pkg_name = "if", .module_name = "fw_if_api" },
    .{ .import_name = "ra8_hal", .pkg_name = "ra8_hal", .module_name = "ra8_hal" },
    .{ .import_name = "ra8_regs", .pkg_name = "ra8_hal", .module_name = "ra8_regs" },
    .{ .import_name = "ra8_io", .pkg_name = "ra8_io", .module_name = "ra8_io" },
    .{ .import_name = "fw_rtos", .pkg_name = "fw_rtos", .module_name = "fw_rtos" },
    .{ .import_name = "ra8_display_pal", .pkg_name = "ra8_display_pal", .module_name = "ra8_display_pal" },
    .{ .import_name = "ra8_net_pal", .pkg_name = "ra8_net_pal", .module_name = "ra8_net_pal" },
    .{ .import_name = "ra8_usb_pal", .pkg_name = "ra8_usb_pal", .module_name = "ra8_usb_pal" },
    .{ .import_name = "ra8_usb_core", .pkg_name = "ra8_usb_core", .module_name = "ra8_usb_core" },
    .{ .import_name = "usb_types", .pkg_name = "ra8_usb_core", .module_name = "usb_types" },
    .{ .import_name = "ra8_tcpip", .pkg_name = "ra8_tcpip", .module_name = "ra8_tcpip" },
    .{ .import_name = "net_types", .pkg_name = "ra8_tcpip", .module_name = "net_types" },
    .{ .import_name = "ra8_wear_level", .pkg_name = "ra8_wear_level", .module_name = "ra8_wear_level" },
    .{ .import_name = "ra8_devcfg", .pkg_name = "ra8_devcfg", .module_name = "ra8_devcfg" },
    .{ .import_name = "ra8_rot", .pkg_name = "ra8_rot", .module_name = "ra8_rot" },
    .{ .import_name = "ra8_mpu", .pkg_name = "ra8_mpu", .module_name = "ra8_mpu" },
    .{ .import_name = "ra8_c6proto", .pkg_name = "ra8_c6proto", .module_name = "ra8_c6proto" },
    .{ .import_name = "fw_gfx", .pkg_name = "fw_gfx", .module_name = "fw_gfx" },
    .{ .import_name = "fw_fs", .pkg_name = "fw_fs", .module_name = "fw_fs" },
    .{ .import_name = "fw_tls", .pkg_name = "fw_tls", .module_name = "fw_tls" },
    .{ .import_name = "fw_crypto", .pkg_name = "fw_crypto", .module_name = "fw_crypto" },
    .{ .import_name = "fw_secure_app", .pkg_name = "fw_secure_app", .module_name = "fw_secure_app" },
    .{ .import_name = "fw_mem", .pkg_name = "fw_mem", .module_name = "fw_mem" },
};

/// Optional clean zero-export workspace modules wired automatically whenever
/// an app declares the matching library in `libraries`, `zig_libraries`, or
/// `off_target_libs`.
pub const declared_workspace_modules = [_][]const u8{
    "fw_app",         "fw_audio",          "fw_batt",       "fw_book",
    "fw_c6link",      "fw_cache_store",    "fw_camera",     "fw_camera_io",
    "fw_comic",       "fw_compress",       "fw_deflate",    "fw_epd_cal",
    "fw_epub",        "fw_fmt",            "fw_fonts",      "fw_ftl",
    "fw_imgdec",      "fw_jpeg",           "fw_keyboard",   "fw_layout",
    "fw_lsm6dso",     "fw_mem",            "fw_npu",        "fw_ota",
    "fw_ov5640",      "fw_power_profile",  "fw_rpc",        "fw_rpc_rtos",
    "fw_touch_cal",   "fw_translate",      "fw_ttf",        "fw_unarch",
    "fw_update",      "fw_wdt_supervisor", "fw_webp",       "fw_wifi",
    "fw_xml",         "ra8_ble_host",      "ra8_dfu",       "ra8_dfu_device",
    "ra8_rot_launch", "ra8_sdfont",        "ra8_sdmmc_spi", "ra8_tz_secure_boot",
};

fn addImportIfMissing(module: *std.Build.Module, name: []const u8, dep_mod: *std.Build.Module) void {
    if (module.import_table.contains(name)) return;
    module.addImport(name, dep_mod);
}

fn isDeclaredWorkspaceModule(name: []const u8) bool {
    for (declared_workspace_modules) |candidate| {
        if (std.mem.eql(u8, name, candidate)) return true;
    }
    return false;
}

/// Resolve the target board's zero-export Zig facade module from `board_dir`.
pub fn resolveBoardModule(
    b: *std.Build,
    board_dir: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) ?struct { concrete_name: []const u8, module: *std.Build.Module } {
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    const board_name = std.fs.path.basename(board_dir);
    if (std.mem.eql(u8, board_name, "ra8_board_ek_ra8d2") or
        std.mem.eql(u8, board_name, "ra8_board_ra8p1"))
    {
        return .{
            .concrete_name = board_name,
            .module = workspace.dependency(b, board_name, dep_args).module(board_name),
        };
    }
    if (std.mem.eql(u8, board_name, "ra8_board_fpb_ra8e1") or
        std.mem.eql(u8, board_name, "ra8_board_fpb_ra4t1"))
    {
        const board_path = b.fmt("{s}/src/{s}.zig", .{ board_dir, board_name });
        return .{
            .concrete_name = board_name,
            .module = b.createModule(.{
                .root_source_file = b.path(board_path),
                .target = target,
                .optimize = optimize,
                .unwind_tables = .none,
            }),
        };
    }
    return null;
}

/// Wire the native Zig `@import(...)` firmware module graph (`fw_core`,
/// `ra8_hal`, `ra8_regs`, polymorphic `ra8_board`, `ra8_io`, `fw_rtos`, shared
/// `libs/*`, and declared app libraries) onto `module` without overwriting any
/// explicit imports already bound on `module`.
fn addExampleHelpersImport(
    b: *std.Build,
    module: *std.Build.Module,
    board_dir: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    if (module.import_table.contains("example_helpers")) return;
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    const helpers_mod = b.createModule(.{
        .root_source_file = b.path("examples/ek_ra8d2/common/example_helpers/src/root.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const deps = [_]ModuleBinding{
        .{ .import_name = "fw_core", .pkg_name = "fw_core", .module_name = "fw_core" },
        .{ .import_name = "fw_if_api", .pkg_name = "if", .module_name = "fw_if_api" },
        .{ .import_name = "ra8_hal", .pkg_name = "ra8_hal", .module_name = "ra8_hal" },
        .{ .import_name = "ra8_io", .pkg_name = "ra8_io", .module_name = "ra8_io" },
        .{ .import_name = "fw_fs", .pkg_name = "fw_fs", .module_name = "fw_fs" },
        .{ .import_name = "fw_gfx", .pkg_name = "fw_gfx", .module_name = "fw_gfx" },
        .{ .import_name = "ra8_display_pal", .pkg_name = "ra8_display_pal", .module_name = "ra8_display_pal" },
        .{ .import_name = "ra8_usb_pal", .pkg_name = "ra8_usb_pal", .module_name = "ra8_usb_pal" },
        .{ .import_name = "ra8_sdmmc_spi", .pkg_name = "ra8_sdmmc_spi", .module_name = "ra8_sdmmc_spi" },
    };
    for (deps) |binding| {
        helpers_mod.addImport(binding.import_name, workspace.dependency(b, binding.pkg_name, dep_args).module(binding.module_name));
    }
    if (resolveBoardModule(b, board_dir, target, optimize)) |board| {
        helpers_mod.addImport("ra8_board", board.module);
    }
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
        const mod = workspace.dependency(b, binding.pkg_name, dep_args).module(binding.module_name);
        module.addImport(binding.import_name, mod);
    }
    if (target.result.os.tag != .freestanding and !module.import_table.contains("ra8_posix")) {
        module.addImport("ra8_posix", workspace.dependency(b, "ra8_posix", dep_args).module("ra8_posix"));
    }
    if (resolveBoardModule(b, board_dir, target, optimize)) |board| {
        addImportIfMissing(module, "ra8_board", board.module);
        addImportIfMissing(module, board.concrete_name, board.module);
    }
    const lib_lists = [_][]const []const u8{ libraries, zig_libraries, off_target_libs };
    for (lib_lists) |list| {
        for (list) |raw_name| {
            const lib_name = if (std.mem.eql(u8, raw_name, "ra8_nimble_c6link")) "ra8_ble_host" else raw_name;
            if (!isDeclaredWorkspaceModule(lib_name)) continue;
            if (module.import_table.contains(lib_name)) continue;
            const mod = workspace.dependency(b, lib_name, dep_args).module(lib_name);
            module.addImport(lib_name, mod);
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
    const module = b.createModule(.{
        .root_source_file = b.path(b.pathJoin(&.{ app.dir, root })),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    for (app.zig_main_imports) |import| {
        const imp_mod = if (import.dep) |dep_name|
            workspace.dependency(b, dep_name, if (std.mem.eql(u8, dep_name, "ra8_nsc")) .{
                .production_build = policy.production_build,
                .allow_test_signing_key = policy.allow_test_signing_key,
                .appimg_pubkey_hex = policy.appimg_pubkey_hex,
            } else .{}).module(import.module.?)
        else
            b.createModule(.{
                .root_source_file = b.path(import.path.?),
                .target = target,
                .optimize = optimize,
                .unwind_tables = .none,
            });
        module.addImport(import.name, imp_mod);
    }
    addFirmwareImports(
        b,
        module,
        app.board,
        app.libraries,
        app.zig_libraries,
        app.off_target_libs,
        target,
        optimize,
    );
    if (std.mem.eql(u8, app.name, "fw_reader_hil")) {
        addImportIfMissing(module, "fw_reader", b.createModule(.{
            .root_source_file = b.path("libs/fw_reader/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        }));
    }
    if (std.mem.eql(u8, app.name, "fw_sys_diag_hil")) {
        const fw_log_mod = b.createModule(.{
            .root_source_file = b.path("libs/fw_log/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        const fw_diag_mod = b.createModule(.{
            .root_source_file = b.path("libs/fw_diag/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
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
    const module = createAppMainModule(b, app, root, target, optimize, policy);
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(root) }),
        .root_module = module,
    });
    return object.getEmittedBin();
}

/// Build `app_main`, `vector_table`, and `system_init` together in one object
/// via `vector_table.BindStartup`, calling `app_main.main()` and
/// `system_init.systemInit()` directly with no `export fn main` / `SystemInit`
/// linker seam.
pub fn zigEntryWithBoot(
    b: *std.Build,
    app: CrossApp,
    root: []const u8,
    vector_table_unit: []const u8,
    system_init_unit: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    policy: AppBuildPolicy,
) std.Build.LazyPath {
    const app_mod = createAppMainModule(b, app, root, target, optimize, policy);
    const vt_mod = b.createModule(.{
        .root_source_file = b.path(vector_table_unit),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const sys_mod = b.createModule(.{
        .root_source_file = b.path(system_init_unit),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const options = b.addOptions();
    const values = cross_sources.bootOptions(app);
    const boot = @typeInfo(cross_sources.BootOptions).@"struct";
    inline for (boot.field_names, boot.field_types) |name, field_type| {
        options.addOption(field_type, name, @field(values, name));
    }
    sys_mod.addOptions("boot_options", options);

    const wf = b.addWriteFiles();
    const entry_src = wf.add("ra8_entry.zig",
        \\const app_main = @import("app_main");
        \\const vector_table = @import("vector_table");
        \\const system_init = @import("system_init");
        \\const Startup = vector_table.BindStartup(
        \\    app_main,
        \\    system_init.systemInit,
        \\);
        \\comptime {
        \\    Startup.exportVectors();
        \\}
        \\
    );
    const entry_mod = b.createModule(.{
        .root_source_file = entry_src,
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    entry_mod.addImport("app_main", app_mod);
    entry_mod.addImport("vector_table", vt_mod);
    entry_mod.addImport("system_init", sys_mod);
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(root) }),
        .root_module = entry_mod,
    });
    return object.getEmittedBin();
}

/// Build `Default_Handler` and all weak exception/IRQ defaults from
/// `vector_table.exportWeakHandlers()` in a standalone object file so strong
/// `@export` handlers inside `app_main` always beat weak defaults at link time.
pub fn zigWeakVectorsObject(
    b: *std.Build,
    app: CrossApp,
    vector_table_unit: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const vt_mod = b.createModule(.{
        .root_source_file = b.path(vector_table_unit),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const wf = b.addWriteFiles();
    const weak_src = wf.add("ra8_weak_vectors.zig",
        \\const vector_table = @import("vector_table");
        \\comptime {
        \\    vector_table.exportWeakHandlers();
        \\}
        \\
    );
    const weak_mod = b.createModule(.{
        .root_source_file = weak_src,
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    weak_mod.addImport("vector_table", vt_mod);
    const object = b.addObject(.{
        .name = b.fmt("{s}_weak_vectors", .{app.name}),
        .root_module = weak_mod,
    });
    return object.getEmittedBin();
}

pub fn zigBootObject(
    b: *std.Build,
    app: CrossApp,
    unit: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = b.path(unit),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const options = b.addOptions();
    const values = cross_sources.bootOptions(app);
    const boot = @typeInfo(cross_sources.BootOptions).@"struct";
    inline for (boot.field_names, boot.field_types) |name, field_type| {
        options.addOption(field_type, name, @field(values, name));
    }
    module.addOptions("boot_options", options);
    addFirmwareImports(b, module, app.board, app.libraries, app.zig_libraries, app.off_target_libs, target, optimize);
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(unit) }),
        .root_module = module,
    });
    return object.getEmittedBin();
}

pub fn zigNscObject(
    b: *std.Build,
    app: CrossApp,
    nsc_opts: cross_sources.NscOptions,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = b.path("libs/ra8_nsc/src/root.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const options = b.addOptions();
    options.addOption(bool, "trust_zone", nsc_opts.trust_zone);
    options.addOption(bool, "app_uart_log", nsc_opts.app_uart_log);
    options.addOption(bool, "has_ek_ra8d2_panel", nsc_opts.has_ek_ra8d2_panel);
    options.addOption(bool, "full_nsc_surface", nsc_opts.full_nsc_surface);
    options.addOption([]const []const u8, "modules", nsc_opts.modules);
    module.addOptions("nsc_options", options);
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    module.addImport("fw_core", workspace.dependency(b, "fw_core", dep_args).module("fw_core"));
    module.addImport("ra8_hal", workspace.dependency(b, "ra8_hal", dep_args).module("ra8_hal"));
    module.addImport("ra8_board_ek_ra8d2", workspace.dependency(b, "ra8_board_ek_ra8d2", dep_args).module("ra8_board_ek_ra8d2"));
    module.addImport("ra8_net_pal", workspace.dependency(b, "ra8_net_pal", dep_args).module("ra8_net_pal"));
    module.addImport("fw_secure_app", workspace.dependency(b, "fw_secure_app", dep_args).module("fw_secure_app"));
    const object = b.addObject(.{
        .name = b.fmt("{s}_ra8_nsc", .{app.name}),
        .root_module = module,
    });
    return object.getEmittedBin();
}

const StandaloneTarget = struct {
    cpu_model: *const std.Target.Cpu.Model,
    rt_cpu: lld_toolchain.Cpu,
    select_flags: []const []const u8,
};

fn standaloneTargetFor(b: *std.Build, board: []const u8) StandaloneTarget {
    const force_m33 = if (b.graph.environ_map.get("RA8_ZIG_EIL_M33")) |v| std.mem.eql(u8, v, "1") else false;
    if (std.mem.endsWith(u8, board, "fpb_ra4t1") or
        (force_m33 and std.mem.endsWith(u8, board, "fpb_ra8e1")))
    {
        return .{
            .cpu_model = &std.Target.arm.cpu.cortex_m33,
            .rt_cpu = .cortex_m33,
            .select_flags = &arm_flags.m33_cpu_select_flags,
        };
    }
    return .{
        .cpu_model = &std.Target.arm.cpu.cortex_m85,
        .rt_cpu = .cortex_m85,
        .select_flags = &arm_flags.cpu_select_flags,
    };
}

/// Build and link a pure-Zig standalone board app (`startup.zig`,
/// `<board>.zig`, and `main.zig`) into `.elf`/`.hex`/`.bin`/`.map`.
pub fn addStandaloneBoardZigApp(
    b: *std.Build,
    arm_step: *std.Build.Step,
    tools: cross_build.Tools,
    app: CrossApp,
) void {
    const spec = standaloneTargetFor(b, app.board);
    const arm_target = b.resolveTargetQuery(arm_flags.hardFloatQuery(spec.cpu_model, null));
    const board_name = std.fs.path.basename(app.board);
    const startup_path = b.fmt("{s}/src/boot/startup.zig", .{app.board});
    const board_path = b.fmt("{s}/src/{s}.zig", .{ app.board, board_name });
    const main_path = b.fmt("{s}/{s}", .{ app.dir, app.zig_main orelse "src/main.zig" });

    const link = lld_toolchain.startLink(b, tools.zigcc, tools.gcc);
    lld_toolchain.addLinkArgs(link, tools.zigcc, spec.select_flags);
    lld_toolchain.addLinkArgs(link, tools.zigcc, device.linkFlags(app.board));
    lld_toolchain.addLinkArgs(link, tools.zigcc, &arm_flags.link_flags);
    link.addPrefixedFileArg("-T", b.path(app.linker_script));
    const map = link.addPrefixedOutputFileArg(lld_toolchain.mapPrefix(tools.zigcc), b.fmt("{s}.map", .{app.name}));
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{app.name}));

    const board_mod = b.createModule(.{
        .root_source_file = b.path(board_path),
        .target = arm_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
    const startup_mod = b.createModule(.{
        .root_source_file = b.path(startup_path),
        .target = arm_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
    const main_mod = b.createModule(.{
        .root_source_file = b.path(main_path),
        .target = arm_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
    main_mod.addImport("ra8_board", board_mod);
    main_mod.addImport(board_name, board_mod);

    const wf = b.addWriteFiles();
    const entry_src = wf.add("standalone_entry.zig",
        \\const app_main = @import("app_main");
        \\const ra8_board = @import("ra8_board");
        \\const startup = @import("startup");
        \\const Startup = startup.BindStartup(app_main.main);
        \\comptime {
        \\    _ = ra8_board;
        \\    Startup.exportVectors();
        \\}
        \\
    );
    const entry_mod = b.createModule(.{
        .root_source_file = entry_src,
        .target = arm_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
    entry_mod.addImport("app_main", main_mod);
    entry_mod.addImport("ra8_board", board_mod);
    entry_mod.addImport("startup", startup_mod);
    const entry_obj = b.addObject(.{
        .name = b.fmt("{s}_entry", .{app.name}),
        .root_module = entry_mod,
    });
    link.addFileArg(entry_obj.getEmittedBin());
    if (tools.zigcc != null) {
        lld_toolchain.addRuntimeLib(link, tools.zigcc, spec.rt_cpu);
    } else {
        link.addArg("-lgcc");
    }
    const elf = lld_toolchain.finalizeElf(b, tools.zigcc, raw_elf, b.fmt("{s}.elf", .{app.name}));
    const hex = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "ihex", &.{}, elf, b.fmt("{s}.hex", .{app.name}));
    const bin = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "binary", &.{}, elf, b.fmt("{s}.bin", .{app.name}));

    arm_step.dependOn(&b.addInstallFileWithDir(elf, .{ .custom = "arm" }, b.fmt("{s}.elf", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(hex, .{ .custom = "arm" }, b.fmt("{s}.hex", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(bin, .{ .custom = "arm" }, b.fmt("{s}.bin", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(map, .{ .custom = "arm" }, b.fmt("{s}.map", .{app.name})).step);
}
