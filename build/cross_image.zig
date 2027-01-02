//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig ARM cross-build orchestration (`zig build arm`): compiles Zig
//! entry/boot/NSC/middleware objects, resolves workspace static archives, and
//! links Cortex-M85, dual-core CPU1 Cortex-M33, TrustZone S+NS, and `.fwapp`
//! firmware images.

const std = @import("std");
const app_local = @import("app_local.zig");
const app_zig_source = @import("app_zig_source.zig");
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

const CrossApp = cross_sources.CrossApp;

pub fn baseForBoard(board: []const u8) build_type.Base {
    return .{
        .cpu_flags = device.cpuFlags(board),
        .link_flags = &arm_flags.link_flags,
    };
}

pub fn base() build_type.Base {
    return baseForBoard("libs/boards/ra8_board_ek_ra8d2");
}

fn mramBudgetChecker(b: *std.Build) *std.Build.Step.Compile {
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
    opt_override: lld_toolchain.OptOverride,
) void {
    const all_apps = cross_sources.allCrossApps(b);
    const selected = selectCrossAppsFrom(b.allocator, all_apps, app_filter);
    if (selected.len == 0) {
        arm_step.dependOn(&b.addFail(b.fmt("ra8: -Dapp={s} is not in cross_apps", .{app_filter.?})).step);
        return;
    }
    addCrossBuildSelected(b, arm_step, globals, selected, opt_override);
}

pub fn addCrossBuildSelected(
    b: *std.Build,
    arm_step: *std.Build.Step,
    globals: build_type.Globals,
    selected: []const CrossApp,
    opt_override: lld_toolchain.OptOverride,
) void {
    const tools = cross_build.initTools(b, opt_override);
    const budget_checker = mramBudgetChecker(b);
    for (selected) |app| {
        addCrossAppWithExtra(b, arm_step, tools, budget_checker, app, globals, null);
    }
}

fn rtosModuleObjects(b: *std.Build, named: ?[]const u8, tools: cross_build.Tools, _: build_type.Globals) []const std.Build.LazyPath {
    const wanted = named orelse return &.{};
    const module = cpu1_mod_hello.find(wanted) orelse @panic("unknown rtos_module");
    const built = cpu1_mod_hello.image(b, tools.lld, module);
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_mod_hello.pack(b, tools.lld, module, built.bin)}) catch @panic("OOM");
}
}

fn fwappModuleObjects(b: *std.Build, step: *std.Build.Step, named: ?[]const u8, tools: cross_build.Tools, _: build_type.Globals) []const std.Build.LazyPath {
    const wanted = named orelse return &.{};
    const module = cpu1_mod_hello.find(wanted) orelse @panic("unknown fwapp_module");
    const built = cpu1_mod_hello.image(b, tools.lld, module);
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
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_mod_hello.pack(b, tools.lld, module, fwapp)}) catch @panic("OOM");
}

fn fwappModulesObjects(b: *std.Build, step: *std.Build.Step, names: []const []const u8, tools: cross_build.Tools, globals: build_type.Globals) []const std.Build.LazyPath {
    var out: std.ArrayList(std.Build.LazyPath) = .empty;
    for (names) |name| out.appendSlice(b.allocator, fwappModuleObjects(b, step, name, tools, globals)) catch @panic("OOM");
    return out.items;
}

pub fn addModHelloM33(b: *std.Build, step: *std.Build.Step, test_step: *std.Build.Step, _: build_type.Globals) void {
    const tools = cross_build.initTools(b, .default);
    const built = cpu1_mod_hello.add(b, step, tools.lld, cpu1_mod_hello.hello_world);
    fwapp_pack.addCheck(b, test_step, fwapp_pack.add(b, step, cpu1_mod_hello.hello_world.name, built.bin, fwapp_pack.hello));
    const fault = cpu1_mod_hello.image(b, tools.lld, cpu1_mod_hello.fault);
    _ = fwapp_pack.add(b, step, cpu1_mod_hello.fault.name, fault.bin, fwapp_pack.hello);
}

fn addNamedModM33(b: *std.Build, step: *std.Build.Step, mod: cpu1_mod_hello.Module, id: fwapp_pack.Identity) void {
    const tools = cross_build.initTools(b, .default);
    const built = cpu1_mod_hello.add(b, step, tools.lld, mod);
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

pub fn addRtosModuleCheck(b: *std.Build, step: *std.Build.Step, _: build_type.Globals) void {
    const tools = cross_build.initTools(b, .default);
    rtos_module_check.add(b, step, tools.lld);
}

pub fn addCrossAppWithExtra(
    b: *std.Build,
    arm_step: *std.Build.Step,
    tools: cross_build.Tools,
    budget_checker: *std.Build.Step.Compile,
    app: CrossApp,
    globals: build_type.Globals,
    extra_archive: ?std.Build.LazyPath,
) void {
    const app_globals = build_type.globalsForTarget(b.allocator, globals, app.min_build_type, baseForBoard(app.board));
    const global_defines = arm_flags.globalDefines(app_globals.production_build);
    const arm_target = b.resolveTargetQuery(device.zigTargetQuery(app.board));
    const opt = app_globals.configuration.zig_optimize;

    // Zero legacy C-ABI `.a` archives: all libraries are compiled
    // directly as native Zig modules into the single per-image entry object.
    const middlewares = middleware.resolve(b.allocator, app.uses);
    var uses_rtos = false;
    for (middlewares) |mw| {
        if (std.mem.eql(u8, mw.name, "fw_rtos")) uses_rtos = true;
    }

    var zig_app_defs: std.ArrayList([]const u8) = .empty;
    zig_app_defs.appendSlice(b.allocator, global_defines) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, middleware.appDefines(b.allocator, middlewares)) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, app_local.appDefines(app.local)) catch @panic("OOM");

    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    const boot_units = cross_sources.crossBootZigUnits(b, app);
    var vt_unit: ?[]const u8 = null;
    var sys_unit: ?[]const u8 = null;
    var tz_unit: ?[]const u8 = null;
    var extra_boot: std.ArrayList([]const u8) = .empty;
    for (boot_units) |unit| {
        if (std.mem.endsWith(u8, unit, "/vector_table.zig")) {
            vt_unit = unit;
        } else if (std.mem.endsWith(u8, unit, "/system_init.zig")) {
            sys_unit = unit;
        } else if (std.mem.endsWith(u8, unit, "/trustzone_init.zig")) {
            tz_unit = unit;
        } else {
            extra_boot.append(b.allocator, unit) catch @panic("OOM");
        }
    }
    const is_fpb_board = std.mem.eql(u8, app.board, "libs/boards/ra8_board_fpb_ra8e1") or
        std.mem.eql(u8, app.board, "libs/boards/ra8_board_fpb_ra4t1");
    const nsc_opts = if (is_fpb_board and !app.trust_zone)
        null
    else
        cross_sources.nscOptionsForAppWithFullSurface(b.allocator, app, app_globals.full_nsc_surface);
    const fused_boot = app.zig_main != null and vt_unit != null and sys_unit != null;
    const app_policy: cross_image_zig.AppBuildPolicy = .{
        .production_build = app_globals.production_build,
        .allow_test_signing_key = app_globals.allow_test_signing_key,
        .appimg_pubkey_hex = app_globals.appimg_pubkey_hex,
    };
    if (app.zig_main) |root| {
        const main_obj = if (fused_boot)
            cross_image_zig.zigEntryWithBoot(
                b,
                app,
                root,
                vt_unit.?,
                sys_unit.?,
                tz_unit,
                extra_boot.items,
                nsc_opts,
                uses_rtos,
                arm_target,
                opt,
                app_policy,
            )
        else
            cross_image_zig.zigMain(b, app, root, arm_target, opt, app_policy);
        objects.append(b.allocator, main_obj) catch @panic("OOM");
    }
    if (fused_boot) {
        objects.append(b.allocator, cross_image_zig.zigWeakVectorsObject(b, app, vt_unit.?, arm_target, opt)) catch @panic("OOM");
    } else {
        for (boot_units) |unit| {
            objects.append(b.allocator, cross_image_zig.zigBootObject(b, app, unit, arm_target, opt)) catch @panic("OOM");
        }
        if (nsc_opts) |opts| {
            objects.append(b.allocator, cross_image_zig.zigNscObject(b, app, opts, arm_target, opt)) catch @panic("OOM");
        }
    }
    for (app.local.zig_objects) |zig_rel| {
        objects.append(b.allocator, cross_image_zig.zigMain(b, app, zig_rel, arm_target, opt, app_policy)) catch @panic("OOM");
    }

    var zig_srcs: std.ArrayList([]const u8) = .empty;
    zig_srcs.appendSlice(b.allocator, cross_sources.crossSources(b, app)) catch @panic("OOM");
    app_local.appendExtraSources(b.allocator, app.local, &zig_srcs);
    for (zig_srcs.items) |source| {
        objects.append(b.allocator, app_zig_source.build(b, app.name, source, arm_target, opt, zig_app_defs.items)) catch @panic("OOM");
    }

    const cpu1_blob: ?std.Build.LazyPath = if (app.cpu1) |image| cpu1_image.add(b, arm_step, .{
        .app = .{ .name = app.name, .dir = app.dir, .board = app.board },
        .image = image,
        .global_link_flags = app_globals.link_flags,
        .zig_optimize = opt,
        .extra_objects = rtosModuleObjects(b, image.rtos_module, tools, app_globals),
        .lld = tools.lld,
    }) else null;

    if (!app.links_in_debug and app_globals.configuration.build_type == .debug) {
        for (objects.items) |object| object.addStepDependencies(arm_step);
        arm_step.dependOn(&b.addSystemCommand(&.{ "echo", b.fmt("ra8: {s}: compiled (Debug link skipped; use -Dbuild-type=RelWithDebInfo)", .{app.name}) }).step);
        return;
    }

    const link = lld_toolchain.startLink(b);
    lld_toolchain.addLinkArgs(link, app_globals.link_flags);
    if (app.trust_zone) lld_toolchain.addLinkArgs(link, &.{arm_flags.trust_zone.cmse});
    link.addPrefixedDirectoryArg("-L", ld_fragments.directory(b, app));
    if (ld_fragments.composes(b, app)) {
        link.addPrefixedFileArg("-T", b.addWriteFiles().add(ld_fragments.composed_name, ld_fragments.composed(b, app)));
    } else {
        link.addPrefixedFileArg("-T", b.path(app.linker_script));
    }
    const map = link.addPrefixedOutputFileArg(lld_toolchain.mapPrefix(), b.fmt("{s}.map", .{app.name}));
    const implib: ?std.Build.LazyPath = if (app.cmse_implib) |name| blk: {
        lld_toolchain.addLinkArgs(link, &.{"-Wl,--cmse-implib"});
        break :blk link.addPrefixedOutputFileArg(lld_toolchain.outImplibPrefix(), name);
    } else null;
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{app.name}));
    if (cpu1_blob) |blob| link.addFileArg(blob);
    for (rtosModuleObjects(b, app.rtos_module, tools, app_globals)) |blob| link.addFileArg(blob);
    for (fwappModuleObjects(b, arm_step, app.fwapp_module, tools, app_globals)) |blob| link.addFileArg(blob);
    for (fwappModulesObjects(b, arm_step, app.fwapp_modules, tools, app_globals)) |blob| link.addFileArg(blob);
    for (objects.items) |object| link.addFileArg(object);

    if (extra_archive) |archive| {
        lld_toolchain.addLinkArgs(link, &.{"-Wl,--start-group"});
        link.addFileArg(archive);
        lld_toolchain.addLinkArgs(link, &.{"-Wl,--end-group"});
    }
    lld_toolchain.addRuntimeLib(link, tools.lld, device.rtCpu(app.board));
    const elf = lld_toolchain.finalizeElf(b, tools.lld, raw_elf, b.fmt("{s}.elf", .{app.name}));

    const hex = lld_toolchain.objcopyTo(b, tools.lld, "ihex", &.{}, elf, b.fmt("{s}.hex", .{app.name}));
    const bin = lld_toolchain.objcopyTo(b, tools.lld, "binary", &.{}, elf, b.fmt("{s}.bin", .{app.name}));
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

        ctx.implib = implib;
        ctx.secure_elf = elf;
        ctx.merge_tool = ns_image.mergeTool(b);
        ns_image.add(b, arm_step, ctx);
    }
    lld_toolchain.reportSize(b, tools.lld, arm_step, elf);
}
