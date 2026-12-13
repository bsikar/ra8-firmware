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

const app_local = @import("app_local.zig");
const arm_flags = @import("arm_flags.zig");
const app_zig_source = @import("app_zig_source.zig");
const build_type = @import("build_type.zig");
const cpu1_image = @import("cpu1_image.zig");
const cpu1_threadx = @import("cpu1_threadx.zig");
const cpu1_threadx_modules = @import("cpu1_threadx_modules.zig");
const cpu1_txm_lib = @import("cpu1_txm_lib.zig");
const cpu1_txm_hello = @import("cpu1_txm_hello.zig");
const txm_ra8app = @import("txm_ra8app.zig");
const txm_module_target = @import("txm_module_target.zig");
const txm_module_check = @import("txm_module_check.zig");
const m85_threadx_modules = @import("m85_threadx_modules.zig");
const m85_txm_manager = @import("m85_txm_manager.zig");
const core_archive = @import("core_archive.zig");
const board_archive = @import("board_archive.zig");
const interface_archive = @import("interface_archive.zig");
const migrated_libs = @import("migrated_libs.zig");
const vendored_arm = @import("vendored_arm.zig");
const cross_build = @import("cross_build.zig");
const cross_sources = @import("cross_sources.zig");
pub const mram_budget_check = @import("mram_budget_check.zig");
const device = @import("device.zig");
const ld_fragments = @import("ld_fragments.zig");
const middleware = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");

/// Universal libraries whose migrated Zig units ride beside the universal C
/// glob for every app, matching cmake/ra8_app/sources.cmake.
const universal_zig_libs = [_][]const u8{
    "ra8_usb_pal",
    "ra8_net_pal",
    "ra8_secure_app",
    "ra8_hal",
};
const ns_image = @import("ns_image.zig");
const ns_linker_script = @import("ns_linker_script.zig");
pub const zigcc_toolchain = @import("zigcc_toolchain.zig");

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
    toolchain: zigcc_toolchain.Toolchain,
    opt_override: zigcc_toolchain.OptOverride,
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
    toolchain: zigcc_toolchain.Toolchain,
    opt_override: zigcc_toolchain.OptOverride,
) void {
    const tools = cross_build.findToolsWithOptionsAndToolchain(b, use_ccache, mcdc, toolchain, opt_override) orelse {
        const notice = b.addSystemCommand(&.{
            "echo",
            "arm: skipped -- no arm-none-eabi-gcc/objcopy/size on PATH (run `just setup` for the pinned Arm GNU Toolchain)",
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

/// The `threadx-m33` step: the CPU1 ThreadX kernel archive (RA8FW-396), built
/// from the same middleware toolchain the M85 kernel gets, retargeted to CPU1.
pub fn addThreadxM33(b: *std.Build, step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "threadx-m33: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        return;
    };
    cpu1_threadx.add(b, step, cross_build.middlewareToolchain(tools, globals, arm_flags.globalDefines(globals.production_build)));
}

pub fn addThreadxM33Modules(b: *std.Build, step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "threadx-m33-modules: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        return;
    };
    cpu1_threadx_modules.add(b, step, cross_build.middlewareToolchain(tools, globals, arm_flags.globalDefines(globals.production_build)));
}

/// The `txm-m33` step: the library a CPU1 module links (RA8FW-413).
pub fn addTxmM33(b: *std.Build, step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "txm-m33: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        return;
    };
    cpu1_txm_lib.add(b, step, cross_build.middlewareToolchain(tools, globals, arm_flags.globalDefines(globals.production_build)));
}

/// The packed module a CPU1 image names, else nothing (RA8FW-431, RA8FW-458).
/// `image.zig_libraries`, each built for the M33 the way ra8_core's CPU1
/// archive is (RA8FW-572).
fn cpu1ZigArchives(b: *std.Build, image: cpu1_image.Cpu1Image, globals: build_type.Globals) []const std.Build.LazyPath {
    const target = b.resolveTargetQuery(cpu1_image.zig_target_query);
    var archives: std.ArrayList(std.Build.LazyPath) = .empty;
    for (image.zig_libraries) |lib_name| {
        const dependency = b.dependency(lib_name, .{
            .target = target,
            .optimize = globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(lib_name).getEmittedBin()) catch @panic("OOM");
    }
    for (image.zig_archives) |entry| {
        const dependency = b.dependency(entry.dep, .{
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
    const built = cpu1_txm_hello.image(b, module_tc, tools.objcopy, module);
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_txm_hello.pack(b, tools.objcopy, module, built.bin)}) catch @panic("OOM");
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
    const built = cpu1_txm_hello.image(b, module_tc, tools.objcopy, module);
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
    return b.allocator.dupe(std.Build.LazyPath, &.{cpu1_txm_hello.pack(b, tools.objcopy, module, ra8app)}) catch @panic("OOM");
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
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, cpu1_txm_hello.hello_world);
    txm_ra8app.addCheck(b, test_step, txm_ra8app.add(b, step, cpu1_txm_hello.hello_world.name, built.bin, txm_ra8app.hello));
    const fault = cpu1_txm_hello.image(b, module_tc, tools.objcopy, cpu1_txm_hello.fault);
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
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, cpu1_txm_hello.tour);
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
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, cpu1_txm_hello.translate);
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
    const built = cpu1_txm_hello.add(b, step, module_tc, tools.objcopy, cpu1_txm_hello.touch_led);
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

/// The `threadx-m85-modules` step: the M85 Module Manager archive (RA8FW-426).
pub fn addThreadxM85Modules(b: *std.Build, step: *std.Build.Step, globals: build_type.Globals) void {
    const tools = findArmTools(b) orelse {
        const notice = b.addSystemCommand(&.{ "echo", "threadx-m85-modules: skipped -- no arm-none-eabi toolchain on PATH" });
        step.dependOn(&notice.step);
        return;
    };
    m85_threadx_modules.add(b, step, cross_build.middlewareToolchain(tools, globals, arm_flags.globalDefines(globals.production_build)));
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
    const app_globals = build_type.globalsForTarget(b.allocator, globals, app.min_build_type, base());
    const global_defines = arm_flags.globalDefines(app_globals.production_build);

    // The target zig_libs.cmake derives from the toolchain's own -mcpu and
    // -mfloat-abi (cortex-m85 + hard float -> thumb-freestanding-eabihf,
    // cortex_m85), spelled here as a query instead of a string so the graph
    // itself type-checks it.
    const arm_target = b.resolveTargetQuery(cross_sources.zig_target_query);

    // At the optimisation THIS configuration asks for, not a fixed Debug:
    // zig_libs.cmake maps a Debug configure onto a Debug archive and every
    // other configure onto ReleaseSmall, so an archive built at one of the two
    // and kept there is not the artifact CMake links in the other. The hook
    // was written when the graph only had Debug (the build-type slice gave it the other two)
    // and nothing failed in between, because an archive at the wrong
    // optimisation links perfectly well.
    var archives: std.ArrayList(std.Build.LazyPath) = .empty;
    var names_core = false;
    var names_board = false;
    const board_lib = board_archive.nameFor(app.board);
    for (app.zig_libraries) |lib_name| {
        if (std.mem.eql(u8, lib_name, core_archive.lib_name)) names_core = true;
        if (std.mem.eql(u8, lib_name, board_lib)) names_board = true;
        const dependency = b.dependency(lib_name, .{
            .target = arm_target,
            .optimize = app_globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(lib_name).getEmittedBin()) catch @panic("OOM");
    }

    // ra8_core, which is not optional and is not in the table above.
    // cmake/ra8_app/sources.cmake registers it unconditionally and names the
    // reason in its own guard string: "links ra8_core into every app". Since
    // the freestanding-primitives port, libs/ra8_core/src holds no .c at
    // all, so this archive is the only
    // place an image gets memcpy / memset / str* / abs, which the compiler
    // emits calls to from ordinary struct assignment, along with the log
    // backend, the timebase and the fault block.
    //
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

    // Universal migrated archives: ra8_usb_pal, ra8_net_pal, ra8_secure_app,
    // and ra8_hal. Each is linked unconditionally when present unless the app
    // already listed it explicitly in zig_libraries.
    for (universal_zig_libs) |uni_lib| {
        var already_named = false;
        for (app.zig_libraries) |lib_name| {
            if (std.mem.eql(u8, lib_name, uni_lib)) already_named = true;
        }
        if (!already_named and migrated_libs.contributesArchive(b, uni_lib)) {
            const dependency = b.dependency(uni_lib, .{
                .target = arm_target,
                .optimize = app_globals.configuration.zig_optimize,
            });
            archives.append(b.allocator, dependency.artifact(uni_lib).getEmittedBin()) catch @panic("OOM");
        }
    }

    // The selected board's own archive, on the same unconditional footing.
    // cmake/ra8_app/sources.cmake:276 registers it as soon as the board layer
    // has a build.zig, deliberately NOT gated on the board being fully
    // ported: a partly-ported board links the archive beside its remaining C
    // objects, and gating on the absence of board .c "silently dropped the
    // ported half of such a board out of the link" (RA8FW-365). This graph globs
    // the board's src/*.c but linked no archive, so every board symbol
    // already moved to Zig -- ra8_board_uart_console_write, the four
    // ra8_board_led_* entries, ra8_board_clock and the rest of the board ABI
    // -- was undefined at link with no .c definition left to satisfy it.
    //
    // Same dedupe as ra8_core, for the same reason: a board named in LIBS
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

    // The portable interface archive, on the same unconditional footing and
    // for the same reason. `fw_clock_bind` and `fw_clock_rate_for` are called
    // from around twenty-five example main.c files; both are defined in
    // `libs/if`, which no cross app names in LIBS, so the sweep below cannot
    // reach it. Before RA8FW-362 the definitions were in
    // `libs/if/src/fw_if_clock.c`, which nothing in the tree compiles --
    // library_sources.cmake:60 records the RA8_IF_SOURCES glob being removed
    // when libs/if was declared fully migrated -- so the symbols had no
    // definition anywhere and every image calling them linked short.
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

    // Every OTHER library the app names in LIBS that contributes an archive,
    // decided by cmake/ra8_app/sources.cmake's rule rather than by a copy of
    // its output: build.zig present. See migrated_libs.zig for why a surviving
    // primary src/<lib>.c does not keep the archive out.
    //
    // app_table.zig's zig_libraries held the OUTPUT of that rule by hand, and
    // a hand-kept copy of a derived set cannot drift loudly: eleven of twelve
    // apps carried an empty list while six of the libraries the table names
    // qualify. zig_libraries stays as the explicit escape hatch and is unioned
    // with this; the board and ra8_core are already linked above, so both are
    // skipped here rather than linked twice.
    //
    // Both lists, because sources.cmake runs the SAME rule over LIBS (:371)
    // and over OFF_TARGET_LIBS (:437), as two copies of one block. An
    // off-target library's units are compiled into the app like any other,
    // just with RA8_OFF_TARGET defined on those units alone, and its archive
    // is registered identically. crypto_aes_demo is the case in the table: it
    // reaches ra8_psa_crypto through OFF_TARGET_LIBS, not LIBS, so a LIBS-only
    // sweep leaves exactly that app's archive out.
    //
    // What RA8_OFF_TARGET is to the C units, `-Doff-target=true` is to the
    // archive. Every library that has both backends picks them at comptime
    // from that option, and it defaults to OFF on a freestanding target. So an
    // OFF_TARGET_LIBS archive built with the defaults is the ON-target one:
    // ra8_psa_crypto then binds the vendored TF-PSA-Crypto, which this app
    // does not link, and crypto_aes_demo failed with ten undefined psa_*
    // symbols. Before a7193bf4 the same library was C, compiled into
    // this app under RA8_OFF_TARGET, i.e. on its software stand-ins; the
    // option keeps that. A library reached this way has to declare the option,
    // and the dependency call fails loudly if it does not.
    var seen_archives = std.StringHashMap(void).init(b.allocator);
    for (app.local.zig_archives) |entry| {
        const dependency = b.dependency(entry.dep, .{
            .target = arm_target,
            .optimize = app_globals.configuration.zig_optimize,
        });
        archives.append(b.allocator, dependency.artifact(entry.artifact).getEmittedBin()) catch @panic("OOM");
    }
    vendored_arm.appendLibraryArchives(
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
        if (!migrated_libs.contributesArchive(b, library)) continue;
        const dependency = b.dependency(library, .{
            .target = arm_target,
            .optimize = app_globals.configuration.zig_optimize,
            .@"off-target" = true,
        });
        archives.append(b.allocator, dependency.artifact(library).getEmittedBin()) catch @panic("OOM");
    }

    if (cross_sources.declaresLibrary(app, "ra8_camera") and !cross_sources.declaresLibrary(app, "ra8_jpeg")) {
        const dep = b.dependency("ra8_jpeg", .{ .target = arm_target, .optimize = app_globals.configuration.zig_optimize });
        archives.append(b.allocator, dep.artifact("ra8_jpeg").getEmittedBin()) catch @panic("OOM");
    }
    // A LIBS alias with no directory of its own (ra8_io_bus) still links the
    // Zig archive of the library it borrows from, as sources.cmake does,
    // unless the app names that library and so links it above (RA8FW-709).
    for (cross_sources.library_aliases) |alias| {
        const archive = alias.zig_archive orelse continue;
        if (!cross_sources.declaresLibrary(app, alias.name)) continue;
        var superseded = false;
        for (alias.superseded_by) |fuller| {
            if (cross_sources.declaresLibrary(app, fuller)) superseded = true;
        }
        if (superseded) continue;
        const dependency = b.dependency(archive, .{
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
    const middlewares = m85_txm_manager.kernelFor(
        b.allocator,
        middleware.resolve(b.allocator, app.uses),
        app.txm_module != null or app.txm_manager or app.ra8app_module != null or app.ra8app_modules.len != 0,
    );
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
            if (already or !migrated_libs.contributesArchive(b, library)) continue;
            const dependency = b.dependency(library, .{
                .target = arm_target,
                .optimize = app_globals.configuration.zig_optimize,
            });
            archives.append(b.allocator, dependency.artifact(library).getEmittedBin()) catch @panic("OOM");
        }
    }
    const middleware_defines = middleware.appDefines(b.allocator, middlewares);
    const middleware_include_dirs = middleware.appIncludeDirs(b.allocator, middlewares);
    const middleware_system_dirs = middleware.appSystemIncludeDirs(b.allocator, middlewares);

    // A vendored static library the app's OWN CMakeLists declares, plus the
    // defines and -isystem directories it exports onto the app's translation
    // units. Silent when missed, see app_local.zig.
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

    // The middleware's port sources (port/usbx/src) are the app's own TUs as
    // far as CMake is concerned, compiled at the app's -Werror bar.
    var app_sources: std.ArrayList([]const u8) = .empty;
    app_sources.appendSlice(b.allocator, cross_sources.crossSourcesWithMain(b, app, include_c_main)) catch @panic("OOM");
    app_sources.appendSlice(b.allocator, middleware.appSources(b.allocator, middlewares)) catch @panic("OOM");
    app_local.appendExtraSources(b.allocator, app.local, &app_sources);

    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    // A Zig main goes first, where main.c would (RA8FW-408).
    if (app.zig_main) |root| {
        objects.append(b.allocator, zigMain(b, app, root, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    // Board boot units written in Zig, each its own object where the C one
    // would sit (RA8FW-616): a strong handler has to beat the vector table's
    // weak alias, which an archive member cannot.
    for (cross_sources.crossBootZigUnits(b, app)) |unit| {
        objects.append(b.allocator, zigBootObject(b, app, unit, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    if (cross_sources.nscOptionsForApp(b.allocator, app)) |nsc_opts| {
        objects.append(b.allocator, zigNscObject(b, app, nsc_opts, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    var zig_app_defs: std.ArrayList([]const u8) = .empty;
    zig_app_defs.appendSlice(b.allocator, global_defines) catch @panic("OOM");
    if (app_globals.production_build) zig_app_defs.append(b.allocator, arm_flags.production_define) catch @panic("OOM");
    if (app.trust_zone) zig_app_defs.append(b.allocator, arm_flags.trust_zone.define) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, middleware_defines) catch @panic("OOM");
    zig_app_defs.appendSlice(b.allocator, local_defines) catch @panic("OOM");
    if (app.local.ns_memory_map) zig_app_defs.appendSlice(b.allocator, ns_memory_map_defines) catch @panic("OOM");

    for (app.local.zig_objects) |zig_rel| {
        objects.append(b.allocator, zigMain(b, app, zig_rel, arm_target, app_globals.configuration.zig_optimize)) catch @panic("OOM");
    }
    const baked_font_c: ?std.Build.LazyPath = if (app.local.baked_font) app_local.addLiterataLatin1C(b) else null;
    const total_units = app_sources.items.len + @as(usize, if (baked_font_c != null) 1 else 0);
    for (0..total_units) |idx| {
        const is_baked = idx == app_sources.items.len;
        const source = if (is_baked) "ra8_font_literata_latin1.c" else app_sources.items[idx];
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
        const is_asm = zigcc_toolchain.isAsmSource(source);
        const compile = if (tools.zigcc == null and tools.compiler_launcher != null)
            b.addSystemCommand(&.{ tools.compiler_launcher.?, tools.gcc })
        else
            zigcc_toolchain.startCompile(b, tools.zigcc, tools.gcc, zigcc_toolchain.cpuForFlags(device.cpuFlags(app.board)), false, is_asm);
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, device.cpuFlags(app.board));
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, device.compileFlags(app.board));
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, app_globals.config_flags);
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, &arm_dialect_flags);
        if (app_globals.production_build) compile.addArg(arm_flags.production_define);
        if (app.trust_zone) compile.addArg(arm_flags.trust_zone.define);
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, middleware_defines);
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, vendored_arm.definesForLibraries(app.libraries));
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, local_defines);
        if (app.local.ns_memory_map) zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, ns_memory_map_defines);
        if (!is_baked and cross_sources.isOffTargetSource(app, source)) compile.addArg(cross_sources.off_target_define);
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, armWarningFlags(b.allocator, app));
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, &arm_target_dialect_flags);
        zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, app.local.compile_options);
        if (!is_baked) {
            zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, app_local.suppressionsFor(app.local, source));
            zigcc_toolchain.addCompileArgs(b, compile, tools.zigcc, is_asm, false, vendored_arm.compileOptionsFor(source));
        }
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
        if (is_baked) compile.addFileArg(baked_font_c.?) else compile.addFileArg(pkg_path.lazy(b, source));
        compile.addArg("-o");
        objects.append(b.allocator, compile.addOutputFileArg(b.fmt("{s}.o", .{std.fs.path.basename(source)}))) catch @panic("OOM");
    }

    // A dual-core app's second image is built first and linked in as an
    // ordinary object: CMake adds the packed blob to the M85 target's sources,
    // ahead of its own, and the app linker script pins the section.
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
        .middleware_archives = cpu1_threadx.archives(
            b,
            image.uses,
            cross_build.middlewareToolchain(tools, app_globals, global_defines),
        ),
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

    const link = zigcc_toolchain.startLink(b, tools.zigcc, tools.gcc);
    zigcc_toolchain.addLinkArgs(link, tools.zigcc, &arm_cpu_flags);
    zigcc_toolchain.addLinkArgs(link, tools.zigcc, device.linkFlags(app.board));
    zigcc_toolchain.addLinkArgs(link, tools.zigcc, app_globals.config_flags);
    zigcc_toolchain.addLinkArgs(link, tools.zigcc, &arm_link_flags);
    zigcc_toolchain.addLinkArgs(link, tools.zigcc, middleware.appLinkOptions(b.allocator, middlewares));
    if (app.trust_zone and tools.zigcc == null) link.addArg(arm_flags.trust_zone.cmse);
    // Both board memory maps INCLUDE ra8_app_pre_memory.ld and
    // ra8_app_pre_text.ld by bare name, and ra8_add_app() generates both into
    // the directory the link runs in. There is no such directory here, so the
    // pair is written into a generated one and that goes on the search path.
    // Ahead of -T, because ld resolves an INCLUDE as it reads the script.
    const fragments = ld_fragments.directory(b, app);
    link.addPrefixedDirectoryArg("-L", fragments);
    // THREADX_HEAP / CPU1_IMAGE do not inject through those two INCLUDE
    // points: ra8_add_app() writes a third script that INCLUDEs the board map
    // and appends to it, and -T takes that one (sources.cmake:1235-1238).
    if (ld_fragments.composes(b, app)) {
        link.addPrefixedFileArg("-T", fragments.path(b, ld_fragments.composed_name));
    } else {
        link.addPrefixedFileArg("-T", b.path(app.linker_script));
    }
    const map = link.addPrefixedOutputFileArg(zigcc_toolchain.mapPrefix(tools.zigcc), b.fmt("{s}.map", .{app.name}));
    const implib: ?std.Build.LazyPath = if (app.cmse_implib) |name| blk: {
        zigcc_toolchain.addLinkArgs(link, tools.zigcc, &.{arm_flags.trust_zone.implib_flag});
        break :blk link.addPrefixedOutputFileArg(zigcc_toolchain.outImplibPrefix(tools.zigcc), name);
    } else null;
    link.addArg("-o");
    const elf = link.addOutputFileArg(b.fmt("{s}.elf", .{app.name}));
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
    // Archives after the objects that reference them, then libgcc last, the
    // order CMake's link line uses.
    // One group, so ld rescans: a Zig ABI unit lives only in its library's
    // archive, and a board archive later on the line can be the first to
    // need it (RA8FW-560: io_expander -> ra8_mpc_set_open_drain). When its C
    // predecessor was an app object this never came up. A rescan only
    // resolves what is still undefined, so links that already closed pull
    // the same members as before.
    zigcc_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,--start-group"});
    if (extra_archive) |archive| link.addFileArg(archive);
    for (middleware_archives.items) |archive| link.addFileArg(archive);
    for (archives.items) |archive| link.addFileArg(archive);
    zigcc_toolchain.addLinkArgs(link, tools.zigcc, &.{"-Wl,--end-group"});
    if (tools.zigcc != null) {
        zigcc_toolchain.addRuntimeLib(link, tools.zigcc, .cortex_m85);
    } else {
        link.addArg("-lgcc");
    }
    if (vendored_arm.needsMathLib(app.libraries)) zigcc_toolchain.addLinkArgs(link, tools.zigcc, &.{"-lm"});
    // After -lgcc, which is where CMake puts it: target_link_libraries() in
    // the app's own CMakeLists appends to a list that already holds -lgcc, and
    // a static archive resolved on either side of libgcc can pull a different
    // set of members.
    if (local_archive) |archive| link.addFileArg(archive);

    const hex = objcopyTo(b, tools.objcopy, "ihex", elf, b.fmt("{s}.hex", .{app.name}));
    const bin = objcopyTo(b, tools.objcopy, "binary", elf, b.fmt("{s}.bin", .{app.name}));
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
    // Only when this app has no Non-Secure half. When it does, the hex a flash
    // flow wants is the MERGED one, and CMake's own POST_BUILD writes it over
    // the app's hex; ns_image.add installs that trio instead, so the two never
    // race for the same output path.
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

    // The size report CMake prints as a post-build command.
    const report_size = b.addSystemCommand(&.{tools.size});
    report_size.addFileArg(elf);
    arm_step.dependOn(&report_size.step);
}

/// The app's Zig main as one relocatable M85 object. Unwind tables off, as
/// in ra8_core's archive: an .ARM.exidx entry names __aeabi_unwind_cpp_pr0,
/// which the app's link does not resolve.
fn zigMain(
    b: *std.Build,
    app: CrossApp,
    root: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = b.path(b.pathJoin(&.{ app.dir, root })),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    // Generated Zig and library package modules sit outside the app's src/,
    // so they arrive by name.
    for (app.zig_main_imports) |import| {
        const imp_mod = if (import.dep) |dep_name|
            b.dependency(dep_name, .{}).module(import.module.?)
        else
            b.createModule(.{
                .root_source_file = b.path(import.path.?),
                .target = target,
                .optimize = optimize,
                .unwind_tables = .none,
            });
        module.addImport(import.name, imp_mod);
    }
    const object = b.addObject(.{
        .name = b.fmt("{s}_main", .{app.name}),
        .root_module = module,
    });
    return object.getEmittedBin();
}

fn zigBootObject(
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
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(unit) }),
        .root_module = module,
    });
    return object.getEmittedBin();
}

fn zigNscObject(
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
    options.addOption([]const []const u8, "modules", nsc_opts.modules);
    module.addOptions("nsc_options", options);
    const object = b.addObject(.{
        .name = b.fmt("{s}_ra8_nsc", .{app.name}),
        .root_module = module,
    });
    return object.getEmittedBin();
}

fn objcopyTo(
    b: *std.Build,
    objcopy_path: []const u8,
    format: []const u8,
    elf: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    const run = b.addSystemCommand(&.{ objcopy_path, "-O", format });
    run.addFileArg(elf);
    return run.addOutputFileArg(output_name);
}
