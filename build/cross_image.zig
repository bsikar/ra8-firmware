//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ARM cross-build orchestration (`zig build arm`): compiles Zig
//! entry/boot/NSC/middleware objects, resolves workspace static archives, and
//! links Cortex-M85, dual-core CPU1 Cortex-M33, TrustZone S+NS, and `.fwapp`
//! firmware images.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const app_local = @import("app_local.zig");
const app_zig_source = @import("app_zig_source.zig");
const archives = @import("archives.zig");
const arm_flags = @import("arm_flags.zig");
const build_type = @import("build_type.zig");
const cpu1_image = @import("cpu1_image.zig");
const cpu1_mod_hello = @import("cpu1_mod_hello.zig");
const cross_build = @import("cross_build.zig");
const cross_image_zig = @import("cross_image_zig.zig");
const cross_sources = @import("cross_sources.zig");
const device = @import("device.zig");
const fwapp_pack = @import("fwapp_pack.zig");
const ld_fragments = @import("ld_fragments.zig");
pub const lld_toolchain = @import("lld_toolchain.zig");
const middleware = @import("middleware.zig");
pub const mram_budget_check = @import("mram_budget_check.zig");
const ns_image = @import("ns_image.zig");
const rtos_module_check = @import("rtos_module_check.zig");
const rtos_module_target = @import("rtos_module_target.zig");

const CrossApp = cross_sources.CrossApp;

const universal_zig_libs = [_][]const u8{
    "ra8_usb_pal",
    "ra8_net_pal",
    "fw_secure_app",
    "ra8_hal",
};

pub const ArmTools = cross_build.Tools;
pub const findArmTools = cross_build.findTools;

pub fn base() build_type.Base {
    return .{
        .cpu_flags = &arm_flags.cpu_flags,
        .link_flags = &arm_flags.link_flags,
    };
}

pub fn mramBudgetChecker(b: *std.Build) *std.Build.Step.Compile {
    return b.addExecutable(.{
        .name = "mram_budget_check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/mram_budget_check.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseFast,
        }),
    });
}

pub fn selectCrossApps(allocator: std.mem.Allocator, app_filter: ?[]const u8) []const CrossApp {
    return selectCrossAppsFrom(allocator, &cross_sources.cross_apps, app_filter);
}

pub fn selectCrossAppsFrom(
    allocator: std.mem.Allocator,
    pool: []const CrossApp,
    app_filter: ?[]const u8,
) []const CrossApp {
    const wanted = app_filter orelse return pool;
    var selected: std.ArrayList(CrossApp) = .empty;
    for (pool) |app| {
        if (std.mem.eql(u8, app.name, wanted)) selected.append(allocator, app) catch @panic("OOM");
    }
    return selected.toOwnedSlice(allocator) catch @panic("OOM");
}

pub fn addCrossBuild(
    b: *std.Build,
    arm_step: *std.Build.Step,
    globals: build_type.Globals,
    app_filter: ?[]const u8,
    toolchain: lld_toolchain.Toolchain,
    opt_override: lld_toolchain.OptOverride,
) void {
    const all_apps = cross_sources.allCrossApps(b);
    const selected = selectCrossAppsFrom(b.allocator, all_apps, app_filter);
    if (selected.len == 0) {
        arm_step.dependOn(&b.addFail(b.fmt("ra8: -Dapp={s} is not in cross_apps", .{app_filter.?})).step);
        return;
    }
    addCrossBuildSelected(b, arm_step, globals, selected, toolchain, opt_override);
}

pub fn addCrossBuildSelected(
    b: *std.Build,
    arm_step: *std.Build.Step,
    globals: build_type.Globals,
    selected: []const CrossApp,
    toolchain: lld_toolchain.Toolchain,
    opt_override: lld_toolchain.OptOverride,
) void {
    const tools = cross_build.findToolsWithOptionsAndToolchain(b, toolchain, opt_override) orelse {
        arm_step.dependOn(&b.addFail("arm-none-eabi-gcc not found on PATH; pass -Dtoolchain=zigcc or install Arm GNU Toolchain").step);
        return;
    };
    const budget_checker = mramBudgetChecker(b);
    for (selected) |app| {
        addCrossAppWithExtra(b, arm_step, tools, budget_checker, app, globals, null);
    }
}

fn cpu1ZigArchives(b: *std.Build, image: cpu1_image.Cpu1Image, globals: build_type.Globals) []const std.Build.LazyPath {
    const m33_target = b.resolveTargetQuery(cpu1_image.zig_target_query);
    var out: std.ArrayList(std.Build.LazyPath) = .empty;
    for (image.zig_libraries) |lib_name| {
        out.append(b.allocator, archives.depArchive(b, lib_name, m33_target, globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    for (image.zig_archives) |entry| {
        const dep = workspace.dependency(b, entry.dep, .{ .target = m33_target, .optimize = globals.configuration.zig_optimize });
        out.append(b.allocator, dep.artifact(entry.artifact).getEmittedBin()) catch @panic("OOM");
    }
    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}

fn moduleToolchain(tools: cross_build.Tools) middleware.Toolchain {
    var gnu_tools = tools;
    gnu_tools.zigcc = null;
    return cross_build.middlewareToolchain(gnu_tools);
}

fn txmModuleObjects(b: *std.Build, named: ?[]const u8, tools: cross_build.Tools, _: build_type.Globals) []const std.Build.LazyPath {
    const wanted = named orelse return &.{};
    const module = cpu1_mod_hello.find(wanted) orelse @panic("unknown txm_module");
    const built = cpu1_mod_hello.image(b, moduleToolchain(tools), tools.objcopy, tools.zigcc, module);
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_mod_hello.pack(b, tools.zigcc, tools.objcopy, module, built.bin)}) catch @panic("OOM");
}

fn fwappModuleObjects(b: *std.Build, step: *std.Build.Step, named: ?[]const u8, tools: cross_build.Tools, _: build_type.Globals) []const std.Build.LazyPath {
    const wanted = named orelse return &.{};
    const module = cpu1_mod_hello.find(wanted) orelse @panic("unknown fwapp_module");
    const built = cpu1_mod_hello.image(b, moduleToolchain(tools), tools.objcopy, tools.zigcc, module);
    const identity: fwapp_pack.Identity = if (std.mem.eql(u8, wanted, "mod_translate_m33"))
        fwapp_pack.translate
    else if (std.mem.eql(u8, wanted, "mod_touch_led_m33"))
        fwapp_pack.touch_led
    else if (std.mem.eql(u8, wanted, "mod_tour_m33"))
        fwapp_pack.tour
    else if (std.mem.eql(u8, wanted, "mod_hello_m33") or std.mem.eql(u8, wanted, "mod_fault_m33"))
        fwapp_pack.hello
    else
        @panic("fwapp_pack has no Identity for module");
    const fwapp = fwapp_pack.add(b, step, module.name, built.bin, identity);
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_mod_hello.pack(b, tools.zigcc, tools.objcopy, module, fwapp)}) catch @panic("OOM");
}

fn fwappModulesObjects(b: *std.Build, step: *std.Build.Step, names: []const []const u8, tools: cross_build.Tools, globals: build_type.Globals) []const std.Build.LazyPath {
    var out: std.ArrayList(std.Build.LazyPath) = .empty;
    for (names) |name| out.appendSlice(b.allocator, fwappModuleObjects(b, step, name, tools, globals)) catch @panic("OOM");
    return out.items;
}

pub fn addModHelloM33(b: *std.Build, step: *std.Build.Step, test_step: *std.Build.Step, _: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "mod-hello-m33: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        test_step.dependOn(&notice.step);
        return;
    };
    const mtc = moduleToolchain(tools);
    const built = cpu1_mod_hello.add(b, step, mtc, tools.objcopy, null, cpu1_mod_hello.hello_world);
    fwapp_pack.addCheck(b, test_step, fwapp_pack.add(b, step, cpu1_mod_hello.hello_world.name, built.bin, fwapp_pack.hello));
    const fault = cpu1_mod_hello.image(b, mtc, tools.objcopy, null, cpu1_mod_hello.fault);
    _ = fwapp_pack.add(b, step, cpu1_mod_hello.fault.name, fault.bin, fwapp_pack.hello);
}

fn addNamedModM33(b: *std.Build, step: *std.Build.Step, mod: cpu1_mod_hello.Module, id: fwapp_pack.Identity) void {
    const tools = findArmTools(b) orelse {
        step.dependOn(&b.addSystemCommand(&.{ "echo", b.fmt("{s}: skipped -- no arm-none-eabi toolchain on PATH", .{mod.name}) }).step);
        return;
    };
    const built = cpu1_mod_hello.add(b, step, moduleToolchain(tools), tools.objcopy, null, mod);
    _ = fwapp_pack.add(b, step, mod.name, built.bin, id);
}

pub fn addModTourM33(b: *std.Build, step: *std.Build.Step, _: build_type.Globals) void {
    addNamedModM33(b, step, cpu1_mod_hello.tour, fwapp_pack.tour);
}

pub fn addModTranslateM33(b: *std.Build, step: *std.Build.Step, _: build_type.Globals) void {
    addNamedModM33(b, step, cpu1_mod_hello.translate, fwapp_pack.translate);
}

pub fn addModTouchLedM33(b: *std.Build, step: *std.Build.Step, _: build_type.Globals) void {
    addNamedModM33(b, step, cpu1_mod_hello.touch_led, fwapp_pack.touch_led);
}

pub fn addRtosModuleCheck(b: *std.Build, step: *std.Build.Step, _: build_type.Globals, dir: []const u8) void {
    const gnu = rtos_module_target.findGnu(b, dir) orelse {
        rtos_module_check.addMissing(b, step, dir);
        return;
    };
    const tools: ArmTools = .{ .gcc = gnu.gcc, .objcopy = gnu.objcopy, .size = "", .ar = gnu.ar };
    rtos_module_check.add(b, step, gnu, cross_build.middlewareToolchain(tools));
}

pub fn addCrossAppWithExtra(
    b: *std.Build,
    arm_step: *std.Build.Step,
    tools: ArmTools,
    budget_checker: *std.Build.Step.Compile,
    app: CrossApp,
    globals: build_type.Globals,
    extra_archive: ?std.Build.LazyPath,
) void {
    if (app.local.standalone_board_zig) {
        cross_image_zig.addStandaloneBoardZigApp(b, arm_step, tools, app);
        return;
    }
    const app_globals = build_type.globalsForTarget(b.allocator, globals, app.min_build_type, base());
    const global_defines = arm_flags.globalDefines(app_globals.production_build);
    const arm_target = b.resolveTargetQuery(cross_sources.zig_target_query);
    const opt = app_globals.configuration.zig_optimize;

    var arc_list: std.ArrayList(std.Build.LazyPath) = .empty;
    var seen = std.StringHashMap(void).init(b.allocator);
    var names_core = false;
    var names_board = false;
    const board_lib = archives.boardNameFor(app.board);

    for (app.zig_libraries) |lib_name| {
        if (std.mem.eql(u8, lib_name, archives.core_lib_name)) names_core = true;
        if (std.mem.eql(u8, lib_name, board_lib)) names_board = true;
        const dep = workspace.dependency(b, lib_name, .{
            .target = arm_target,
            .optimize = opt,
            .dlm_lockdown_opt_in = if (std.mem.eql(u8, lib_name, "ra8_hal")) app_globals.dlm_lockdown_opt_in else null,
        });
        arc_list.append(b.allocator, dep.artifact(lib_name).getEmittedBin()) catch @panic("OOM");
    }
    if (!names_core) arc_list.append(b.allocator, archives.depArchive(b, archives.core_lib_name, arm_target, opt)) catch @panic("OOM");
    arc_list.append(b.allocator, archives.depArchive(b, archives.arch_lib_name, arm_target, opt)) catch @panic("OOM");

    for (universal_zig_libs) |uni_lib| {
        if (hasStr(app.zig_libraries, uni_lib) or hasStr(app.off_target_libs, uni_lib)) continue;
        if (!archives.contributesArchive(b, uni_lib)) continue;
        const dep = workspace.dependency(b, uni_lib, .{
            .target = arm_target,
            .optimize = opt,
            .dlm_lockdown_opt_in = if (std.mem.eql(u8, uni_lib, "ra8_hal")) app_globals.dlm_lockdown_opt_in else null,
        });
        arc_list.append(b.allocator, dep.artifact(uni_lib).getEmittedBin()) catch @panic("OOM");
    }

    if (!names_board and archives.hasBoard(b, app.board)) {
        arc_list.append(b.allocator, archives.depArchive(b, board_lib, arm_target, opt)) catch @panic("OOM");
    }
    for ([_][]const u8{ archives.chip_clock_adapter, archives.chip_gpt_adapter }) |adapter| {
        if (archives.hasChipAdapter(b, adapter) and !hasStr(app.zig_libraries, adapter)) {
            arc_list.append(b.allocator, archives.depArchive(b, adapter, arm_target, opt)) catch @panic("OOM");
        }
    }
    if (archives.hasInterface(b) and !hasStr(app.zig_libraries, archives.interface_name) and !hasStr(app.libraries, archives.interface_name)) {
        arc_list.append(b.allocator, archives.depArchive(b, archives.interface_name, arm_target, opt)) catch @panic("OOM");
    }

    for (app.local.zig_archives) |entry| {
        seen.put(b.fmt("{s}|{s}", .{ entry.dep, entry.artifact }), {}) catch @panic("OOM");
        const dep = workspace.dependency(b, entry.dep, .{ .target = arm_target, .optimize = opt });
        arc_list.append(b.allocator, dep.artifact(entry.artifact).getEmittedBin()) catch @panic("OOM");
    }
    archives.appendLibraryArchives(b, &arc_list, &seen, app.libraries, app.zig_libraries, arm_target, opt, app_globals.production_build, board_lib, archives.core_lib_name);

    for (app.off_target_libs) |library| {
        if (std.mem.eql(u8, library, board_lib) or std.mem.eql(u8, library, archives.core_lib_name) or hasStr(app.zig_libraries, library)) continue;
        if (!archives.contributesArchive(b, library)) continue;
        const dep = workspace.dependency(b, library, .{ .target = arm_target, .optimize = opt, .off_target = true });
        arc_list.append(b.allocator, dep.artifact(library).getEmittedBin()) catch @panic("OOM");
    }
    if (cross_sources.declaresLibrary(app, "fw_camera") and !cross_sources.declaresLibrary(app, "fw_jpeg") and archives.contributesArchive(b, "fw_jpeg")) {
        arc_list.append(b.allocator, archives.depArchive(b, "fw_jpeg", arm_target, opt)) catch @panic("OOM");
    }
    if (cross_sources.declaresLibrary(app, "fw_camera") and !cross_sources.declaresLibrary(app, "ra8_io") and !cross_sources.declaresLibrary(app, "ra8_io_bus")) {
        arc_list.append(b.allocator, archives.depArchive(b, "ra8_io", arm_target, opt)) catch @panic("OOM");
    }
    for (cross_sources.library_aliases) |alias| {
        const archive = alias.zig_archive orelse continue;
        if (!cross_sources.declaresLibrary(app, alias.name)) continue;
        var superseded = false;
        for (alias.superseded_by) |fuller| if (cross_sources.declaresLibrary(app, fuller)) {
            superseded = true;
        };
        if (!superseded) arc_list.append(b.allocator, archives.depArchive(b, archive, arm_target, opt)) catch @panic("OOM");
    }

    const middlewares = middleware.resolve(b.allocator, app.uses);
    var mw_archives: std.ArrayList(std.Build.LazyPath) = .empty;
    var mw_objects: std.ArrayList(std.Build.LazyPath) = .empty;
    const mw_tc = cross_build.middlewareToolchain(tools);
    for (middlewares) |mw| {
        if (mw.link_objects) {
            mw_objects.appendSlice(b.allocator, middleware.addObjects(b, mw)) catch @panic("OOM");
        } else {
            mw_archives.append(b.allocator, middleware.add(b, mw, mw_tc)) catch @panic("OOM");
        }
        for (mw.zig_libraries) |library| {
            if (std.mem.eql(u8, library, board_lib) or std.mem.eql(u8, library, archives.core_lib_name) or
                cross_sources.declaresLibrary(app, library) or hasStr(&universal_zig_libs, library) or
                hasStr(app.zig_libraries, library) or !archives.contributesArchive(b, library)) continue;
            arc_list.append(b.allocator, archives.depArchive(b, library, arm_target, opt)) catch @panic("OOM");
        }
        for (mw.zig_archives) |entry| {
            const dep = workspace.dependency(b, entry.dep, .{ .target = arm_target, .optimize = opt });
            mw_archives.append(b.allocator, dep.artifact(entry.artifact).getEmittedBin()) catch @panic("OOM");
        }
    }

    var zig_app_defs: std.ArrayList([]const u8) = .empty;
    zig_app_defs.appendSlice(b.allocator, global_defines) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, middleware.appDefines(b.allocator, middlewares)) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, app_local.appDefines(app.local)) catch @panic("OOM");

    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    const boot_units = cross_sources.crossBootZigUnits(b, app);
    var vt_unit: ?[]const u8 = null;
    var sys_unit: ?[]const u8 = null;
    for (boot_units) |unit| {
        if (std.mem.endsWith(u8, unit, "/vector_table.zig")) vt_unit = unit else if (std.mem.endsWith(u8, unit, "/system_init.zig")) sys_unit = unit;
    }
    const fused_boot = app.zig_main != null and vt_unit != null and sys_unit != null;
    const app_policy: cross_image_zig.AppBuildPolicy = .{
        .production_build = app_globals.production_build,
        .allow_test_signing_key = app_globals.allow_test_signing_key,
        .appimg_pubkey_hex = app_globals.appimg_pubkey_hex,
    };
    if (app.zig_main) |root| {
        const main_obj = if (fused_boot)
            cross_image_zig.zigEntryWithBoot(b, app, root, vt_unit.?, sys_unit.?, arm_target, opt, app_policy)
        else
            cross_image_zig.zigMain(b, app, root, arm_target, opt, app_policy);
        objects.append(b.allocator, main_obj) catch @panic("OOM");
    }
    if (fused_boot) {
        objects.append(b.allocator, cross_image_zig.zigWeakVectorsObject(b, app, vt_unit.?, arm_target, opt)) catch @panic("OOM");
    }
    for (boot_units) |unit| {
        if (fused_boot and (std.mem.eql(u8, unit, vt_unit.?) or std.mem.eql(u8, unit, sys_unit.?))) continue;
        objects.append(b.allocator, cross_image_zig.zigBootObject(b, app, unit, arm_target, opt)) catch @panic("OOM");
    }
    if (cross_sources.nscOptionsForAppWithFullSurface(b.allocator, app, app_globals.full_nsc_surface)) |nsc_opts| {
        objects.append(b.allocator, cross_image_zig.zigNscObject(b, app, nsc_opts, arm_target, opt)) catch @panic("OOM");
    }
    for (app.local.zig_objects) |zig_rel| {
        objects.append(b.allocator, cross_image_zig.zigMain(b, app, zig_rel, arm_target, opt, app_policy)) catch @panic("OOM");
    }

    var zig_srcs: std.ArrayList([]const u8) = .empty;
    zig_srcs.appendSlice(b.allocator, cross_sources.crossSources(b, app)) catch @panic("OOM");
    zig_srcs.appendSlice(b.allocator, middleware.appSources(b.allocator, middlewares)) catch @panic("OOM");
    app_local.appendExtraSources(b.allocator, app.local, &zig_srcs);
    for (zig_srcs.items) |source| {
        objects.append(b.allocator, app_zig_source.build(b, app.name, source, arm_target, opt, zig_app_defs.items)) catch @panic("OOM");
    }

    const cpu1_blob: ?std.Build.LazyPath = if (app.cpu1) |image| cpu1_image.add(b, arm_step, .{
        .gcc = tools.gcc,
        .objcopy = tools.objcopy,
        .size = tools.size,
        .app = .{ .name = app.name, .dir = app.dir, .board = app.board },
        .image = image,
        .core_archive = archives.coreForCpu(b, &std.Target.arm.cpu.cortex_m33, opt),
        .arch_archive = archives.archForCpu(b, &std.Target.arm.cpu.cortex_m33, opt),
        .global_link_flags = app_globals.link_flags,
        .zig_optimize = opt,
        .extra_objects = txmModuleObjects(b, image.txm_module, tools, app_globals),
        .zig_archives = cpu1ZigArchives(b, image, app_globals),
        .zigcc = tools.zigcc,
    }) else null;

    if (!app.links_in_debug and app_globals.configuration.build_type == .debug) {
        for (objects.items) |object| object.addStepDependencies(arm_step);
        arm_step.dependOn(&b.addSystemCommand(&.{ "echo", b.fmt("ra8: {s}: compiled (Debug link skipped; use -Dbuild-type=RelWithDebInfo)", .{app.name}) }).step);
        return;
    }

    const link = lld_toolchain.startLink(b, tools.zigcc, tools.gcc);
    lld_toolchain.addLinkArgs(link, tools.zigcc, app_globals.link_flags);
    if (app.trust_zone) lld_toolchain.addLinkArgs(link, tools.zigcc, &.{arm_flags.trust_zone.cmse});
    link.addPrefixedDirectoryArg("-L", ld_fragments.directory(b, app));
    if (ld_fragments.composes(b, app)) {
        link.addPrefixedFileArg("-T", b.addWriteFiles().add(ld_fragments.composed_name, ld_fragments.composed(b, app)));
    } else {
        link.addPrefixedFileArg("-T", b.path(app.linker_script));
    }
    const map = link.addPrefixedOutputFileArg(lld_toolchain.mapPrefix(tools.zigcc), b.fmt("{s}.map", .{app.name}));
    const implib: ?std.Build.LazyPath = if (app.cmse_implib) |name| blk: {
        lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,--cmse-implib"});
        break :blk link.addPrefixedOutputFileArg(lld_toolchain.outImplibPrefix(tools.zigcc), name);
    } else null;
    lld_toolchain.addLinkArgs(link, tools.zigcc, middleware.appLinkOptions(b.allocator, middlewares));
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{app.name}));
    if (cpu1_blob) |blob| link.addFileArg(blob);
    for (txmModuleObjects(b, app.txm_module, tools, app_globals)) |blob| link.addFileArg(blob);
    for (fwappModuleObjects(b, arm_step, app.fwapp_module, tools, app_globals)) |blob| link.addFileArg(blob);
    for (fwappModulesObjects(b, arm_step, app.fwapp_modules, tools, app_globals)) |blob| link.addFileArg(blob);
    for (objects.items) |object| link.addFileArg(object);
    for (mw_objects.items) |object| link.addFileArg(object);
    if (cross_sources.declaresLibrary(app, "ra8_io") or cross_sources.declaresLibrary(app, "ra8_io_bus") or cross_sources.declaresLibrary(app, "fw_camera")) {
        lld_toolchain.addLinkArgs(link, tools.zigcc, &.{ "-Wl,-u,ra8_io_i2c_bus_as_ops", "-Wl,-u,ra8_io_i2c_bus_bind_i3c", "-Wl,-u,ra8_io_i2c_bus_bind_riic" });
    }
    if (cross_sources.declaresLibrary(app, "ra8_io")) {
        lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,-u,ra8_io_stream_uart_init"});
    }
    lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,--start-group"});
    if (extra_archive) |archive| link.addFileArg(archive);
    for (mw_archives.items) |archive| link.addFileArg(archive);
    for (arc_list.items) |archive| link.addFileArg(archive);
    lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,--end-group"});
    if (tools.zigcc != null) lld_toolchain.addRuntimeLib(link, tools.zigcc, .cortex_m85) else link.addArg("-lgcc");
    if (archives.needsMathLib(app.libraries)) lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-lm"});
    const elf = lld_toolchain.finalizeElf(b, tools.zigcc, raw_elf, b.fmt("{s}.elf", .{app.name}));

    const hex = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "ihex", &.{}, elf, b.fmt("{s}.hex", .{app.name}));
    const bin = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "binary", &.{}, elf, b.fmt("{s}.bin", .{app.name}));
    if (app.mram_length) |mram_spec| {
        if (!app.cpu1_image) {
            const budget = build_type.parseMramBytes(mram_spec) orelse
                std.debug.panic("ra8: invalid mram_length '{s}' for {s}", .{ mram_spec, app.name });
            const check = b.addRunArtifact(budget_checker);
            check.addArg(app.name);
            check.addFileArg(bin);
            check.addArg(b.fmt("{d}", .{budget}));
            arm_step.dependOn(&check.step);
        }
    }
    arm_step.dependOn(&b.addInstallFileWithDir(elf, .{ .custom = "arm" }, b.fmt("{s}.elf", .{app.name})).step);
    if (app.ns == null) arm_step.dependOn(&b.addInstallFileWithDir(hex, .{ .custom = "arm" }, b.fmt("{s}.hex", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(bin, .{ .custom = "arm" }, b.fmt("{s}.bin", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(map, .{ .custom = "arm" }, b.fmt("{s}.map", .{app.name})).step);
    if (implib) |object| arm_step.dependOn(&b.addInstallFileWithDir(object, .{ .custom = "arm" }, app.cmse_implib.?).step);

    if (app.ns) |image| {
        var ctx = cross_build.nsContext(b, tools, app, image, app_globals, global_defines);
        ctx.core_archive = archives.depArchive(b, archives.core_lib_name, arm_target, opt);
        ctx.arch_archive = archives.depArchive(b, archives.arch_lib_name, arm_target, opt);
        ctx.library_archives = ns_image.resolveArchives(b, image, arm_target, opt);
        ctx.middleware_archive = if (image.uses.len != 0) middleware.add(b, ctx.middleware, mw_tc) else null;
        ctx.implib = implib;
        ctx.secure_elf = elf;
        ctx.merge_tool = ns_image.mergeTool(b);
        ns_image.add(b, arm_step, ctx);
    }
    lld_toolchain.reportSize(b, tools.zigcc, tools.size, arm_step, elf);
}

fn hasStr(slice: []const []const u8, target_str: []const u8) bool {
    for (slice) |s| if (std.mem.eql(u8, s, target_str)) return true;
    return false;
}
