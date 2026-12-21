//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ARM cross-build slice: one example app per row of the cross-app
//! table, cross-built for the RA8D2 (Cortex-M85) with no CMake in the loop,
//! plus the second images (CPU1, non-secure) that hang off the same configure.
//!
//! This is the wiring, not the data. The source-set rules live in
//! cross_sources.zig, the flag sets in arm_flags.zig, the toolchain and
//! per-sub-target contexts in cross_build.zig, and the configuration globals
//! in build_type.zig. Split out of the root build.zig for RA8FW-362, which had
//! reached the file-size ceiling with this block as its largest tenant.
//!
//! Every entry point takes the configuration it is building at as a
//! `build_type.Globals` parameter rather than reading a module-level global,
//! so a caller cannot wire two steps at configurations that disagree.

const std = @import("std");
const workspace = @import("workspace/all.zig");

const app_local = @import("app_local.zig");
const arm_flags = @import("arm_flags.zig");
const app_zig_source = @import("app_zig_source.zig");
const cross_image_zig = @import("cross_image_zig.zig");
const build_type = @import("build_type.zig");
const cpu1_image = @import("cpu1_image.zig");
const cpu1_txm_hello = @import("cpu1_txm_hello.zig");
const txm_ra8app = @import("txm_ra8app.zig");
const txm_module_target = @import("txm_module_target.zig");
const txm_module_check = @import("txm_module_check.zig");
const core_archive = @import("core_archive.zig");
const board_archive = @import("board_archive.zig");
const interface_archive = @import("interface_archive.zig");
const lib_archives = @import("lib_archives.zig");
const arm_extra = @import("arm_extra.zig");
const cross_build = @import("cross_build.zig");
const cross_sources = @import("cross_sources.zig");
pub const mram_budget_check = @import("mram_budget_check.zig");
const device = @import("device.zig");
const ld_fragments = @import("ld_fragments.zig");
const middleware = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");

const universal_zig_libs = [_][]const u8{
    "ra8_usb_pal",
    "ra8_net_pal",
    "fw_secure_app",
    "ra8_hal",
};
const ns_image = @import("ns_image.zig");
const ns_linker_script = @import("ns_linker_script.zig");
pub const lld_toolchain = @import("lld_toolchain.zig");

const CrossApp = cross_sources.CrossApp;

/// The flag sets, under the names every call site below already uses.
const arm_cpu_flags = arm_flags.cpu_flags;
const arm_dialect_flags = arm_flags.dialect_flags;
const arm_target_dialect_flags = arm_flags.target_dialect_flags;
const arm_link_flags = arm_flags.link_flags;
const armWarningFlags = arm_flags.warningFlags;

/// The cross toolchain and the per-sub-target contexts, in their own module
/// since the build-type slice. Aliased here so the call sites below read as they did.
pub const ArmTools = cross_build.Tools;
pub const findArmTools = cross_build.findTools;

/// The sets that do not vary by configuration, as build_type.Base names them.
pub fn base() build_type.Base {
    return .{
        .c_flags = &arm_cpu_flags,
        .c_dialect = &.{"-std=gnu2x"},
        .asm_flags = &arm_flags.cpu_select_flags,
        .link_flags = &arm_link_flags,
    };
}

/// Host helper checking binary size against app `mram_length`.
pub fn mramBudgetChecker(b: *std.Build) *std.Build.Step.Compile {
    return b.addExecutable(.{
        .name = "mram_budget_check",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/zig_build_graph/mram_budget_check.zig"),
            .target = b.graph.host,
            .optimize = build_type.release_tool_optimize,
        }),
    });
}

/// Return the cross-built apps matching `app_filter`, or all registered apps
/// when `app_filter` is null. Returns null when `app_filter` names no app.
pub fn selectCrossApps(
    allocator: std.mem.Allocator,
    app_filter: ?[]const u8,
) ?[]const CrossApp {
    return selectCrossAppsFrom(allocator, &cross_sources.cross_apps, app_filter);
}

pub fn selectCrossAppsFrom(
    allocator: std.mem.Allocator,
    apps: []const CrossApp,
    app_filter: ?[]const u8,
) ?[]const CrossApp {
    const wanted = app_filter orelse return apps;
    for (apps) |app| {
        if (std.mem.eql(u8, app.name, wanted)) {
            return allocator.dupe(CrossApp, &.{app}) catch @panic("OOM");
        }
    }
    return null;
}

/// Wire the cross-build into `arm_step`. Missing cross tools are a skip, not a
/// failure: the host slice above has to keep working on a machine with no Arm
/// GNU Toolchain installed.
pub fn addCrossBuild(
    b: *std.Build,
    arm_step: *std.Build.Step,
    globals: build_type.Globals,
    app_filter: ?[]const u8,
    toolchain: lld_toolchain.Toolchain,
    opt_override: lld_toolchain.OptOverride,
) void {
    addCrossBuildWithOptionsAndToolchain(b, arm_step, globals, app_filter, false, false, toolchain, opt_override);
}

pub fn addCrossBuildWithOptions(
    b: *std.Build,
    arm_step: *std.Build.Step,
    globals: build_type.Globals,
    app_filter: ?[]const u8,
    use_ccache: bool,
    mcdc: bool,
) void {
    addCrossBuildWithOptionsAndToolchain(b, arm_step, globals, app_filter, use_ccache, mcdc, .gcc, .default);
}

pub fn addCrossBuildWithOptionsAndToolchain(
    b: *std.Build,
    arm_step: *std.Build.Step,
    globals: build_type.Globals,
    app_filter: ?[]const u8,
    use_ccache: bool,
    mcdc: bool,
    toolchain: lld_toolchain.Toolchain,
    opt_override: lld_toolchain.OptOverride,
) void {
    const tools = cross_build.findToolsWithOptionsAndToolchain(b, use_ccache, mcdc, toolchain, opt_override) orelse {
        const notice = b.addSystemCommand(&.{
            "echo",
            "arm: skipped -- no arm-none-eabi-gcc/objcopy/size on PATH (pass -Dtoolchain=zigcc to build with Zig)",
        });
        arm_step.dependOn(&notice.step);
        return;
    };
    const selected = selectCrossAppsFrom(b.allocator, cross_sources.allCrossApps(b), app_filter) orelse {
        arm_step.dependOn(&b.addFail(b.fmt("ra8: -Dapp={s} is not in cross_apps", .{app_filter.?})).step);
        return;
    };
    const budget_checker = mramBudgetChecker(b);
    for (selected) |app| addCrossApp(b, arm_step, tools, budget_checker, app, globals);
}

/// The packed module a CPU1 image names, else nothing (RA8FW-431, RA8FW-458).
/// `image.zig_libraries`, each built for the M33 the way fw_core's CPU1
/// archive is (RA8FW-572).
fn cpu1ZigArchives(b: *std.Build, image: cpu1_image.Cpu1Image, globals: build_type.Globals) []const std.Build.LazyPath {
    const target = b.resolveTargetQuery(cpu1_image.zig_target_query);
    var archives: std.ArrayList(std.Build.LazyPath) = .empty;
    for (image.zig_libraries) |lib_name| {
        const dependency = workspace.dependency(b, lib_name, .{
            .target = target,
            .optimize = globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(lib_name).getEmittedBin()) catch @panic("OOM");
    }
    for (image.zig_archives) |entry| {
        const dependency = workspace.dependency(b, entry.dep, .{
            .target = target,
            .optimize = globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(entry.artifact).getEmittedBin()) catch @panic("OOM");
    }
    return archives.items;
}

/// The packed `.txm_module` object for the module `named` names, else
/// nothing. A CPU1 manager image passes its `txm_module`, an M85 manager app
/// its own (RA8FW-796); the blob and the packing are the same for both.
fn txmModuleObjects(b: *std.Build, named: ?[]const u8, tools: cross_build.Tools, globals: build_type.Globals) []const std.Build.LazyPath {
    const wanted = named orelse return &.{};
    const module = cpu1_txm_hello.find(wanted) orelse @panic("an image names a ThreadX module with no entry in cpu1_txm_hello.modules");
    var gnu_tools = tools;
    gnu_tools.zigcc = null;
    const module_tc = cross_build.middlewareToolchain(gnu_tools, globals, arm_flags.globalDefines(globals.production_build));
    const built = cpu1_txm_hello.image(b, module_tc, tools.objcopy, tools.zigcc, module);
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_txm_hello.pack(b, tools.zigcc, tools.objcopy, module, built.bin)}) catch @panic("OOM");
}

/// The signed `.ra8app` of a module an image carries to admit and load
/// itself (CrossApp.ra8app_module, RA8FW-680): the module is built, packed
/// into a `.ra8app` (txm_ra8app.add, the same packer the `txm-translate-m33`
/// step installs to arm/), and objcopied into a `.txm_module` object the
/// same way a raw module joins an image's link (pack), so the image and its
/// blob come from one build.
fn ra8appModuleObjects(b: *std.Build, step: *std.Build.Step, named: ?[]const u8, tools: cross_build.Tools, globals: build_type.Globals) []const std.Build.LazyPath {
    const wanted = named orelse return &.{};
    const module = cpu1_txm_hello.find(wanted) orelse @panic("an image names a ThreadX module with no entry in cpu1_txm_hello.modules");
    var gnu_tools = tools;
    gnu_tools.zigcc = null;
    const module_tc = cross_build.middlewareToolchain(gnu_tools, globals, arm_flags.globalDefines(globals.production_build));
    const built = cpu1_txm_hello.image(b, module_tc, tools.objcopy, tools.zigcc, module);
    const identity: txm_ra8app.Identity = if (std.mem.eql(u8, wanted, "txm_translate_m33"))
        txm_ra8app.translate
    else if (std.mem.eql(u8, wanted, "txm_touch_led_m33"))
        txm_ra8app.touch_led
    else if (std.mem.eql(u8, wanted, "txm_hello_m33"))
        txm_ra8app.hello
    else if (std.mem.eql(u8, wanted, "txm_fault_m33"))
        txm_ra8app.hello
    else if (std.mem.eql(u8, wanted, "txm_tour_m33"))
        txm_ra8app.tour
    else
        @panic("an image names a module txm_ra8app has no Identity for");
    const ra8app = txm_ra8app.add(b, step, module.name, built.bin, identity);
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_txm_hello.pack(b, tools.zigcc, tools.objcopy, module, ra8app)}) catch @panic("OOM");
}

fn ra8appModulesObjects(b: *std.Build, step: *std.Build.Step, names: []const []const u8, tools: cross_build.Tools, globals: build_type.Globals) []const std.Build.LazyPath {
    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    for (names) |name| {
        for (ra8appModuleObjects(b, step, name, tools, globals)) |blob| {
            objects.append(b.allocator, blob) catch @panic("OOM");
        }
    }
    return objects.items;
}

/// The `txm-hello-m33` step: the hello-world CPU1 module image (RA8FW-430).
/// Also signs it into arm/txm_hello_m33.ra8app and checks that file in
/// `test_step` (RA8FW-479), and signs the faulting module into
/// arm/txm_fault_m33.ra8app for txm_sd_hello_m85's card (RA8FW-837); all
/// skip without an ARM toolchain.
pub fn addTxmHelloM33(b: *std.Build, step: *std.Build.Step, test_step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "txm-hello-m33: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        test_step.dependOn(&notice.step);
        return;
    };
    var gnu_tools = tools;
    gnu_tools.zigcc = null;
    const module_tc = cross_build.middlewareToolchain(gnu_tools, globals, arm_flags.globalDefines(globals.production_build));
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, null, cpu1_txm_hello.hello_world);
    txm_ra8app.addCheck(b, test_step, txm_ra8app.add(b, step, cpu1_txm_hello.hello_world.name, built.bin, txm_ra8app.hello));
    const fault = cpu1_txm_hello.image(b, module_tc, tools.objcopy, null, cpu1_txm_hello.fault);
    _ = txm_ra8app.add(b, step, cpu1_txm_hello.fault.name, fault.bin, txm_ra8app.hello);
}

/// The `txm-tour-m33` step: the syscall-tour module, built natively and
/// packed as a `.ra8app` with the display and storage capabilities the
/// tour exercises (RA8FW-1023).
pub fn addTxmTourM33(b: *std.Build, step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "txm-tour-m33: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        return;
    };
    var gnu_tools = tools;
    gnu_tools.zigcc = null;
    const module_tc = cross_build.middlewareToolchain(gnu_tools, globals, arm_flags.globalDefines(globals.production_build));
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, null, cpu1_txm_hello.tour);
    _ = txm_ra8app.add(b, step, cpu1_txm_hello.tour.name, built.bin, txm_ra8app.tour);
}

/// The `txm-translate-m33` step: the translation module's shell, built
/// through C and packed as a `.ra8app` with its permission set, display and
/// storage, and no network (RA8FW-680).
pub fn addTxmTranslateM33(b: *std.Build, step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "txm-translate-m33: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        return;
    };
    var gnu_tools = tools;
    gnu_tools.zigcc = null;
    const module_tc = cross_build.middlewareToolchain(gnu_tools, globals, arm_flags.globalDefines(globals.production_build));
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, null, cpu1_txm_hello.translate);
    _ = txm_ra8app.add(b, step, cpu1_txm_hello.translate.name, built.bin, txm_ra8app.translate);
}

/// The `txm-touch-led-m33` step: the touch-to-LED demo module, built through C
/// and packed as a `.ra8app` with display and LED capabilities (RA8FW-1262).
pub fn addTxmTouchLedM33(b: *std.Build, step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "txm-touch-led-m33: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        return;
    };
    var gnu_tools = tools;
    gnu_tools.zigcc = null;
    const module_tc = cross_build.middlewareToolchain(gnu_tools, globals, arm_flags.globalDefines(globals.production_build));
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, null, cpu1_txm_hello.touch_led);
    _ = txm_ra8app.add(b, step, cpu1_txm_hello.touch_led.name, built.bin, txm_ra8app.touch_led);
}

/// The `txm-module-check` step: Zig built as module objects through the C
/// backend and gcc, and each linked probe held to the relocation check
/// (RA8FW-540). The toolchain is the one in `dir`, never PATH's; without it
/// the step fails, since a check that did not run has not passed.
pub fn addTxmModuleCheck(
    b: *std.Build,
    step: *std.Build.Step,
    globals: build_type.Globals,
    dir: []const u8,
) void {
    const gnu = txm_module_target.findGnu(b, dir) orelse {
        txm_module_check.addMissing(b, step, dir);
        return;
    };
    const tools: ArmTools = .{ .gcc = gnu.gcc, .objcopy = gnu.objcopy, .size = "", .ar = gnu.ar };
    const m85 = cross_build.middlewareToolchain(tools, globals, arm_flags.globalDefines(globals.production_build));
    txm_module_check.add(b, step, gnu, m85);
}

fn addCrossApp(
    b: *std.Build,
    arm_step: *std.Build.Step,
    tools: ArmTools,
    budget_checker: *std.Build.Step.Compile,
    app: CrossApp,
    globals: build_type.Globals,
) void {
    addCrossAppWithExtra(b, arm_step, tools, budget_checker, app, globals, null, true);
}

/// Cross-build `app` into `arm_step`, optionally folding an external
/// static archive (such as a Cargo-built Rust firmware client) into the
/// link group and omitting `<dir>/src/main.c` when that archive owns `main`.
pub fn addCrossAppWithExtra(
    b: *std.Build,
    arm_step: *std.Build.Step,
    tools: ArmTools,
    budget_checker: *std.Build.Step.Compile,
    app: CrossApp,
    globals: build_type.Globals,
    extra_archive: ?std.Build.LazyPath,
    include_c_main: bool,
) void {
    if (app.local.standalone_board_zig) {
        cross_image_zig.addStandaloneBoardZigApp(b, arm_step, tools, app);
        return;
    }
    const app_globals = build_type.globalsForTarget(b.allocator, globals, app.min_build_type, base());
    const global_defines = arm_flags.globalDefines(app_globals.production_build);

    const arm_target = b.resolveTargetQuery(cross_sources.zig_target_query);

    var archives: std.ArrayList(std.Build.LazyPath) = .empty;
    var names_core = false;
    var names_board = false;
    const board_lib = board_archive.nameFor(app.board);
    for (app.zig_libraries) |lib_name| {
        if (std.mem.eql(u8, lib_name, core_archive.lib_name)) names_core = true;
        if (std.mem.eql(u8, lib_name, board_lib)) names_board = true;
        const dependency = workspace.dependency(b, lib_name, .{
            .target = arm_target,
            .optimize = app_globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(lib_name).getEmittedBin()) catch @panic("OOM");
    }

    // The dedupe mirrors _ra8_app_link_zig_libraries(), which runs
    // list(REMOVE_DUPLICATES) for the same reason: an app free to name a
    // library the universal set already carries would otherwise link it twice.
    if (!names_core) {
        archives.append(b.allocator, core_archive.forTarget(
            b,
            arm_target,
            app_globals.configuration.zig_optimize,
        )) catch @panic("OOM");
    }
    archives.append(b.allocator, core_archive.archForTarget(
        b,
        arm_target,
        app_globals.configuration.zig_optimize,
    )) catch @panic("OOM");

    // Universal migrated archives: ra8_usb_pal, ra8_net_pal, fw_secure_app,
    // and ra8_hal. Each is linked unconditionally when present unless the app
    // already listed it explicitly in zig_libraries.
    for (universal_zig_libs) |uni_lib| {
        var already_named = false;
        for (app.zig_libraries) |lib_name| {
            if (std.mem.eql(u8, lib_name, uni_lib)) already_named = true;
        }
        if (!already_named and lib_archives.contributesArchive(b, uni_lib)) {
            const dependency = workspace.dependency(b, uni_lib, .{
                .target = arm_target,
                .optimize = app_globals.configuration.zig_optimize,
            });
            archives.append(b.allocator, dependency.artifact(uni_lib).getEmittedBin()) catch @panic("OOM");
        }
    }

    // Same dedupe as fw_core, for the same reason: a board named in LIBS
    // would otherwise be linked twice.
    if (!names_board and board_archive.has(b, app.board)) {
        archives.append(b.allocator, board_archive.forTarget(
            b,
            app.board,
            arm_target,
            app_globals.configuration.zig_optimize,
        )) catch @panic("OOM");
    }

    // The RA8 chip clock adapter, immediately behind the board archive whose
    // externs it resolves. ra8_board_ek_ra8d2's hal.zig declares
    // fw_clock_ra8_iface as a pub extern and clock_profile.zig calls it; the
    // only definition is libs/if_ra8_cgc/src/clock_ops_abi.zig. No app names
    // if_ra8_cgc in LIBS and none ever will -- it is an adapter the board
    // layer binds to, not a library an app chooses -- so the LIBS sweep below
    // cannot reach it and the symbol stayed undefined in every board image.
    // tests/cmake/zig_libraries.cmake:384 states the same coupling from the
    // CMake side: these ops are "linked beside fw_if_fs rather than standing
    // alone" precisely because they resolve at the final link.
    if (board_archive.hasChipClockAdapter(b)) {
        var names_adapter = false;
        for (app.zig_libraries) |lib_name| {
            if (std.mem.eql(u8, lib_name, board_archive.chip_clock_adapter)) names_adapter = true;
        }
        if (!names_adapter) {
            archives.append(b.allocator, board_archive.chipClockAdapterForTarget(
                b,
                arm_target,
                app_globals.configuration.zig_optimize,
            )) catch @panic("OOM");
        }
    }
    if (board_archive.hasChipGptAdapter(b)) {
        var names_gpt_adapter = false;
        for (app.zig_libraries) |lib_name| {
            if (std.mem.eql(u8, lib_name, board_archive.chip_gpt_adapter)) names_gpt_adapter = true;
        }
        if (!names_gpt_adapter) {
            archives.append(b.allocator, board_archive.chipGptAdapterForTarget(
                b,
                arm_target,
                app_globals.configuration.zig_optimize,
            )) catch @panic("OOM");
        }
    }

    if (interface_archive.has(b)) {
        var names_interface = false;
        for (app.zig_libraries) |lib_name| {
            if (std.mem.eql(u8, lib_name, interface_archive.name)) names_interface = true;
        }
        for (app.libraries) |lib_name| {
            if (std.mem.eql(u8, lib_name, interface_archive.name)) names_interface = true;
        }
        if (!names_interface) {
            archives.append(b.allocator, interface_archive.forTarget(
                b,
                arm_target,
                app_globals.configuration.zig_optimize,
            )) catch @panic("OOM");
        }
    }

    // app_table.zig's zig_libraries held the OUTPUT of that rule by hand, and
    // a hand-kept copy of a derived set cannot drift loudly: eleven of twelve
    // apps carried an empty list while six of the libraries the table names
    // qualify. zig_libraries stays as the explicit escape hatch and is unioned
    // with this; the board and fw_core are already linked above, so both are
    // skipped here rather than linked twice.
    //
    // What RA8_OFF_TARGET is to the C units, `-Doff-target=true` is to the
    // archive. Every library that has both backends picks them at comptime
    // from that option, and it defaults to OFF on a freestanding target. So an
    // OFF_TARGET_LIBS archive built with the defaults is the ON-target one:
    // fw_crypto then binds the vendored TF-PSA-Crypto, which this app
    // does not link, and crypto_aes_demo failed with ten undefined psa_*
    // symbols. Before a7193bf4 the same library was C, compiled into
    // this app under RA8_OFF_TARGET, i.e. on its software stand-ins; the
    // option keeps that. A library reached this way has to declare the option,
    // and the dependency call fails loudly if it does not.
    var seen_archives = std.StringHashMap(void).init(b.allocator);
    for (app.local.zig_archives) |entry| {
        const dependency = workspace.dependency(b, entry.dep, .{
            .target = arm_target,
            .optimize = app_globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(entry.artifact).getEmittedBin()) catch @panic("OOM");
    }
    arm_extra.appendLibraryArchives(
        b,
        &archives,
        &seen_archives,
        app.libraries,
        app.zig_libraries,
        arm_target,
        app_globals.configuration.zig_optimize,
        app_globals.production_build,
        board_lib,
        core_archive.lib_name,
    );
    for (app.off_target_libs) |library| {
        if (std.mem.eql(u8, library, board_lib)) continue;
        if (std.mem.eql(u8, library, core_archive.lib_name)) continue;
        var already = false;
        for (app.zig_libraries) |named| {
            if (std.mem.eql(u8, named, library)) already = true;
        }
        if (already) continue;
        if (!lib_archives.contributesArchive(b, library)) continue;
        const dependency = workspace.dependency(b, library, .{
            .target = arm_target,
            .optimize = app_globals.configuration.zig_optimize,
            .off_target = true,
        });
        archives.append(b.allocator, dependency.artifact(library).getEmittedBin()) catch @panic("OOM");
    }

    if (cross_sources.declaresLibrary(app, "fw_camera") and !cross_sources.declaresLibrary(app, "fw_jpeg")) {
        const dep = workspace.dependency(b, "fw_jpeg", .{ .target = arm_target, .optimize = app_globals.configuration.zig_optimize });
        archives.append(b.allocator, dep.artifact("fw_jpeg").getEmittedBin()) catch @panic("OOM");
    }
    if (cross_sources.declaresLibrary(app, "fw_camera") and
        !cross_sources.declaresLibrary(app, "ra8_io") and
        !cross_sources.declaresLibrary(app, "ra8_io_bus"))
    {
        const dep = workspace.dependency(b, "ra8_io", .{ .target = arm_target, .optimize = app_globals.configuration.zig_optimize });
        archives.append(b.allocator, dep.artifact("ra8_io").getEmittedBin()) catch @panic("OOM");
    }
    for (cross_sources.library_aliases) |alias| {
        const archive = alias.zig_archive orelse continue;
        if (!cross_sources.declaresLibrary(app, alias.name)) continue;
        var superseded = false;
        for (alias.superseded_by) |fuller| {
            if (cross_sources.declaresLibrary(app, fuller)) superseded = true;
        }
        if (superseded) continue;
        const dependency = workspace.dependency(b, archive, .{
            .target = arm_target,
            .optimize = app_globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(archive).getEmittedBin()) catch @panic("OOM");
    }

    // Everything the app names in USES. Each one is built as its own archive
    // AND changes how the app's own translation units are compiled: the
    // exported define and include directories below are not decoration, an
    // app compiled without them gets a different kernel configuration and no
    // diagnostic about it.
    // An M85 Module Manager app links threadx_m85_modules where threadx
    // would go (RA8FW-796); every other app resolves unchanged.
    const middlewares = middleware.resolve(b.allocator, app.uses);
    // Most hand the app an archive. USBX hands it its objects, every one of
    // which joins the link (middleware.Middleware.link_objects).
    var middleware_archives: std.ArrayList(std.Build.LazyPath) = .empty;
    var middleware_objects: std.ArrayList(std.Build.LazyPath) = .empty;
    for (middlewares) |mw| {
        const mw_toolchain = cross_build.middlewareToolchainForBoard(b.allocator, tools, app_globals, global_defines, app.board);
        if (mw.link_objects) {
            middleware_objects.appendSlice(b.allocator, middleware.addObjects(b, mw, mw_toolchain)) catch @panic("OOM");
        } else {
            middleware_archives.append(b.allocator, middleware.add(b, mw, mw_toolchain)) catch @panic("OOM");
        }
        for (mw.zig_libraries) |library| {
            var already = std.mem.eql(u8, library, board_lib) or
                std.mem.eql(u8, library, core_archive.lib_name) or
                cross_sources.declaresLibrary(app, library);
            for (universal_zig_libs) |uni_lib| {
                if (std.mem.eql(u8, uni_lib, library)) already = true;
            }
            for (app.zig_libraries) |named| {
                if (std.mem.eql(u8, named, library)) already = true;
            }
            if (already or !lib_archives.contributesArchive(b, library)) continue;
            const dependency = workspace.dependency(b, library, .{
                .target = arm_target,
                .optimize = app_globals.configuration.zig_optimize,
            });
            archives.append(b.allocator, dependency.artifact(library).getEmittedBin()) catch @panic("OOM");
        }
        for (mw.zig_archives) |entry| {
            const dependency = workspace.dependency(b, entry.dep, .{
                .target = arm_target,
                .optimize = app_globals.configuration.zig_optimize,
            });
            middleware_archives.append(b.allocator, dependency.artifact(entry.artifact).getEmittedBin()) catch @panic("OOM");
        }
    }
    const middleware_defines = middleware.appDefines(b.allocator, middlewares);
    const middleware_include_dirs = middleware.appIncludeDirs(b.allocator, middlewares);
    const middleware_system_dirs = middleware.appSystemIncludeDirs(b.allocator, middlewares);

    const local_archive: ?std.Build.LazyPath = if (app.local.vendored) |lib|
        app_local.add(b, lib, cross_build.appLocalToolchain(tools, app_globals, global_defines))
    else
        null;
    const local_defines = app_local.appDefines(b.allocator, app.local);
    const ns_memory_map_defines = ns_linker_script.memoryMapDefines(b);
    const local_system_dirs = app_local.appSystemIncludeDirs(app.local);

    var include_dirs: std.ArrayList([]const u8) = .empty;
    include_dirs.appendSlice(b.allocator, cross_sources.crossIncludeDirs(b, app)) catch @panic("OOM");
    include_dirs.appendSlice(b.allocator, middleware_include_dirs) catch @panic("OOM");

    var app_sources: std.ArrayList([]const u8) = .empty;
    app_sources.appendSlice(b.allocator, cross_sources.crossSourcesWithMain(b, app, include_c_main)) catch @panic("OOM");
    app_sources.appendSlice(b.allocator, middleware.appSources(b.allocator, middlewares)) catch @panic("OOM");
    app_local.appendExtraSources(b.allocator, app.local, &app_sources);

    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    // Bind `app.zig_main`, `vector_table.zig`, and `system_init.zig` into one
    // object via `vector_table.BindStartup` (no `export fn main` / `SystemInit`
    // linker seam). Remaining boot units (`nmi_exception`, `secure_exception`,
    // `trustzone_init`) stay standalone objects so strong handlers still beat
    // `vector_table`'s weak aliases.
    const boot_units = cross_sources.crossBootZigUnits(b, app);
    var vt_unit: ?[]const u8 = null;
    var sys_unit: ?[]const u8 = null;
    for (boot_units) |unit| {
        if (std.mem.endsWith(u8, unit, "/vector_table.zig")) {
            vt_unit = unit;
        } else if (std.mem.endsWith(u8, unit, "/system_init.zig")) {
            sys_unit = unit;
        }
    }
    const fused_boot = app.zig_main != null and vt_unit != null and sys_unit != null;
    if (app.zig_main) |root| {
        const main_obj = if (fused_boot)
            cross_image_zig.zigEntryWithBoot(b, app, root, vt_unit.?, sys_unit.?, arm_target, app_globals.configuration.zig_optimize)
        else
            cross_image_zig.zigMain(b, app, root, arm_target, app_globals.configuration.zig_optimize);
        objects.append(b.allocator, main_obj) catch @panic("OOM");
    }
    for (boot_units) |unit| {
        if (fused_boot and (std.mem.eql(u8, unit, vt_unit.?) or std.mem.eql(u8, unit, sys_unit.?))) continue;
        objects.append(b.allocator, cross_image_zig.zigBootObject(b, app, unit, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    if (cross_sources.nscOptionsForAppWithFullSurface(b.allocator, app, app_globals.full_nsc_surface)) |nsc_opts| {
        objects.append(b.allocator, cross_image_zig.zigNscObject(b, app, nsc_opts, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    var zig_app_defs: std.ArrayList([]const u8) = .empty;
    zig_app_defs.appendSlice(b.allocator, global_defines) catch @panic("OOM");
    if (app_globals.production_build) zig_app_defs.append(b.allocator, arm_flags.production_define) catch @panic("OOM");
    if (app.trust_zone) zig_app_defs.append(b.allocator, arm_flags.trust_zone.define) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, middleware_defines) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, local_defines) catch @panic("OOM");
    if (app.local.ns_memory_map) zig_app_defs.appendSlice(b.allocator, ns_memory_map_defines) catch @panic("OOM");

    for (app.local.zig_objects) |zig_rel| {
        objects.append(b.allocator, cross_image_zig.zigMain(b, app, zig_rel, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    for (app_sources.items) |source| {
        if (std.mem.endsWith(u8, source, ".zig")) {
            objects.append(b.allocator, app_zig_source.build(
                b,
                app.name,
                source,
                arm_target,
                app_globals.configuration.zig_optimize,
                tools.gcc,
                include_dirs.items,
                middleware_system_dirs,
                local_system_dirs,
                zig_app_defs.items,
            )) catch @panic("OOM");
            continue;
        }
        const is_asm = lld_toolchain.isAsmSource(source);
        const compile = if (tools.zigcc == null and tools.compiler_launcher != null)
            b.addSystemCommand(&.{ tools.compiler_launcher.?, tools.gcc })
        else
            lld_toolchain.startCompile(b, tools.zigcc, tools.gcc, lld_toolchain.cpuForFlags(device.cpuFlags(app.board)), false, is_asm);
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, device.cpuFlags(app.board));
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, device.compileFlags(app.board));
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, app_globals.config_flags);
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, &arm_dialect_flags);
        if (app_globals.production_build) compile.addArg(arm_flags.production_define);
        if (app.trust_zone) compile.addArg(arm_flags.trust_zone.define);
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, middleware_defines);
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, arm_extra.definesForLibraries(app.libraries));
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, local_defines);
        if (app.local.ns_memory_map) lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, ns_memory_map_defines);
        if (cross_sources.isOffTargetSource(app, source)) compile.addArg(cross_sources.off_target_define);
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, armWarningFlags(b.allocator, app));
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, &arm_target_dialect_flags);
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, app.local.compile_options);
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, app_local.suppressionsFor(app.local, source));
        lld_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, arm_extra.compileOptionsFor(source));
        if (app.trust_zone and !(tools.zigcc != null and is_asm)) compile.addArg(arm_flags.trust_zone.cmse);
        for (include_dirs.items) |include_dir| compile.addPrefixedDirectoryArg("-I", pkg_path.lazy(b, include_dir));
        for (middleware_system_dirs) |include_dir| {
            compile.addArg("-isystem");
            compile.addDirectoryArg(pkg_path.lazy(b, include_dir));
        }
        for (local_system_dirs) |include_dir| {
            compile.addArg("-isystem");
            compile.addDirectoryArg(pkg_path.lazy(b, include_dir));
        }
        compile.addArg("-c");
        compile.addFileArg(pkg_path.lazy(b, source));
        compile.addArg("-o");
        objects.append(b.allocator, compile.addOutputFileArg(b.fmt("{s}.o", .{std.fs.path.basename(source)}))) catch @panic("OOM");
    }
    if (app.local.baked_font) {
        objects.append(b.allocator, app_local.addLiterataLatin1Obj(b, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }

    const cpu1_blob: ?std.Build.LazyPath = if (app.cpu1) |image| cpu1_image.add(b, arm_step, .{
        .gcc = tools.gcc,
        .objcopy = tools.objcopy,
        .size = tools.size,
        .app = .{ .name = app.name, .dir = app.dir, .board = app.board },
        .image = image,
        .core_archive = core_archive.forCpu(
            b,
            &std.Target.arm.cpu.cortex_m33,
            app_globals.configuration.zig_optimize,
        ),
        .arch_archive = core_archive.archForCpu(
            b,
            &std.Target.arm.cpu.cortex_m33,
            app_globals.configuration.zig_optimize,
        ),
        .global_compile_flags = app_globals.c_flags,
        .global_link_flags = app_globals.link_flags,
        .zig_optimize = app_globals.configuration.zig_optimize,
        .middleware_archives = &.{},
        .extra_objects = txmModuleObjects(b, image.txm_module, tools, app_globals),
        .zig_archives = cpu1ZigArchives(b, image, app_globals),
        .zigcc = tools.zigcc,
    }) else null;

    // An app that does not link in a Debug configure under EITHER build system
    // still compiles every one of its translation units here; only the final
    // link is held back, with the reason printed rather than a red step.
    if (!app.links_in_debug and app_globals.configuration.build_type == .debug) {
        for (objects.items) |object| object.addStepDependencies(arm_step);
        if (local_archive) |archive| archive.addStepDependencies(arm_step);
        const notice = b.addSystemCommand(&.{
            "echo",
            b.fmt(
                "arm: {s} compiled ({d} TUs) but NOT linked -- it overflows MRAM in a Debug configure, and CMake's own standalone configure of it fails the same way",
                .{ app.name, objects.items.len },
            ),
        });
        arm_step.dependOn(&notice.step);
        return;
    }

    const link = lld_toolchain.startLink(b, tools.zigcc, tools.gcc);
    lld_toolchain.addLinkArgs(link, tools.zigcc, &arm_cpu_flags);
    lld_toolchain.addLinkArgs(link, tools.zigcc, device.linkFlags(app.board));
    lld_toolchain.addLinkArgs(link, tools.zigcc, app_globals.config_flags);
    lld_toolchain.addLinkArgs(link, tools.zigcc, &arm_link_flags);
    lld_toolchain.addLinkArgs(link, tools.zigcc, middleware.appLinkOptions(b.allocator, middlewares));
    if (app.trust_zone and tools.zigcc == null) link.addArg(arm_flags.trust_zone.cmse);
    const fragments = ld_fragments.directory(b, app);
    link.addPrefixedDirectoryArg("-L", fragments);
    if (ld_fragments.composes(b, app)) {
        link.addPrefixedFileArg("-T", fragments.path(b, ld_fragments.composed_name));
    } else {
        link.addPrefixedFileArg("-T", b.path(app.linker_script));
    }
    const map = link.addPrefixedOutputFileArg(lld_toolchain.mapPrefix(tools.zigcc), b.fmt("{s}.map", .{app.name}));
    const implib: ?std.Build.LazyPath = if (app.cmse_implib) |name| blk: {
        lld_toolchain.addLinkArgs(link, tools.zigcc, &.{arm_flags.trust_zone.implib_flag});
        break :blk link.addPrefixedOutputFileArg(lld_toolchain.outImplibPrefix(tools.zigcc), name);
    } else null;
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{app.name}));
    if (cpu1_blob) |blob| link.addFileArg(blob);
    // The M85 manager's own module blob, pinned by the app script's
    // `.txm_module` section the way the CPU1 image pins its own.
    for (txmModuleObjects(b, app.txm_module, tools, app_globals)) |blob| link.addFileArg(blob);
    // An image carrying a signed `.ra8app` (RA8FW-680) links it the same
    // way: objcopied into `.txm_module`, the image verifies and loads it.
    for (ra8appModuleObjects(b, arm_step, app.ra8app_module, tools, app_globals)) |blob| link.addFileArg(blob);
    for (ra8appModulesObjects(b, arm_step, app.ra8app_modules, tools, app_globals)) |blob| link.addFileArg(blob);
    for (objects.items) |object| link.addFileArg(object);
    for (middleware_objects.items) |object| link.addFileArg(object);
    if (cross_sources.declaresLibrary(app, "ra8_io") or
        cross_sources.declaresLibrary(app, "ra8_io_bus") or
        cross_sources.declaresLibrary(app, "fw_camera"))
    {
        lld_toolchain.addLinkArgs(link, tools.zigcc, &.{
            "-Wl,-u,ra8_io_i2c_bus_as_ops",
            "-Wl,-u,ra8_io_i2c_bus_bind_i3c",
            "-Wl,-u,ra8_io_i2c_bus_bind_riic",
        });
    }
    if (cross_sources.declaresLibrary(app, "ra8_io")) {
        lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,-u,ra8_io_stream_uart_init"});
    }
    lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,--start-group"});
    if (extra_archive) |archive| link.addFileArg(archive);
    for (middleware_archives.items) |archive| link.addFileArg(archive);
    for (archives.items) |archive| link.addFileArg(archive);
    lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,--end-group"});
    if (tools.zigcc != null) {
        lld_toolchain.addRuntimeLib(link, tools.zigcc, .cortex_m85);
    } else {
        link.addArg("-lgcc");
    }
    if (arm_extra.needsMathLib(app.libraries)) lld_toolchain.addLinkArgs(link, tools.zigcc, &.{"-lm"});
    if (local_archive) |archive| link.addFileArg(archive);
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
    if (app.ns == null) {
        arm_step.dependOn(&b.addInstallFileWithDir(hex, .{ .custom = "arm" }, b.fmt("{s}.hex", .{app.name})).step);
    }
    arm_step.dependOn(&b.addInstallFileWithDir(bin, .{ .custom = "arm" }, b.fmt("{s}.bin", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(map, .{ .custom = "arm" }, b.fmt("{s}.map", .{app.name})).step);
    if (implib) |object| {
        arm_step.dependOn(&b.addInstallFileWithDir(object, .{ .custom = "arm" }, app.cmse_implib.?).step);
    }

    // The second, SEPARATE executable of a two-project TrustZone build. It
    // consumes this link's own outputs: the import library binds its calls to
    // the .gnu.sgstubs veneers, and the Secure ELF is an input of the hex
    // merge. Both are declared outputs above rather than paths by convention.
    if (app.ns) |image| {
        var ctx = cross_build.nsContext(b, tools, app, image, app_globals, global_defines);
        ctx.core_archive = core_archive.forTarget(b, arm_target, app_globals.configuration.zig_optimize);
        ctx.arch_archive = core_archive.archForTarget(b, arm_target, app_globals.configuration.zig_optimize);
        // One archive per entry, in the app's call order. An entry marked in
        // `zig_libraries_ns_alias` builds with -Dperiph_ns_alias=true
        // (RA8FW-832), the NS image's HAL view at the IDAU alias; the option
        // is only passed to libraries that declare it, which today is ra8_hal
        // alone, so the other dependencies keep their default archives.
        ctx.library_archives = ns_image.resolveArchives(b, image, arm_target, app_globals.configuration.zig_optimize);
        var ns_mw_tc = cross_build.middlewareToolchain(tools, app_globals, global_defines);
        if (image.middleware_compile_options.len != 0) {
            var c_flags: std.ArrayList([]const u8) = .empty;
            c_flags.appendSlice(b.allocator, ns_mw_tc.c_flags) catch @panic("OOM");
            c_flags.appendSlice(b.allocator, image.middleware_compile_options) catch @panic("OOM");
            ns_mw_tc.c_flags = c_flags.items;
        }
        ctx.middleware_archive = if (image.uses.len != 0) middleware.add(b, ctx.middleware, ns_mw_tc) else null;
        ctx.implib = implib;
        ctx.secure_elf = elf;
        ctx.merge_tool = ns_image.mergeTool(b);
        ns_image.add(b, arm_step, ctx);
    }

    lld_toolchain.reportSize(b, tools.zigcc, tools.size, arm_step, elf);
}
