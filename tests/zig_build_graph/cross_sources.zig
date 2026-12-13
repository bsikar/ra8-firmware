//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Which translation units an example app compiles, and on what include path
//! (first proven on one app, then widened).
//!
//! Extracted from build.zig because the root build file is at the 1000-line
//! ceiling scripts/checks/check_file_size.py holds every Zig source to, and
//! this is the coherent piece: the SOURCE-SET rules ra8_add_app() applies, as
//! opposed to the flags, the tool discovery and the step wiring that stay
//! beside the rest of the graph.
//!
//! Every rule in here is one a directory listing cannot tell you, which is why
//! it is data with tests rather than a glob: board boot files resolve per app,
//! two board units are opt-in on a library the app must name, one library name
//! has no directory of its own at all, and one app-local source under `src/`
//! belongs to a second image and must be kept OUT of this one.

const std = @import("std");
const arm_flags = @import("arm_flags.zig");
const src_tree = @import("src_tree.zig");
const cpu1_image = @import("cpu1_image.zig");
const app_local_mod = @import("app_local.zig");
const ns_image_mod = @import("ns_image.zig");
const app_manifest = @import("app_manifest.zig");
const migrated_libs = @import("migrated_libs.zig");
const off_target_mod = @import("off_target.zig");
const vendored_arm = @import("vendored_arm.zig");

/// The app this slice cross-builds, spelled the way ra8_add_app() resolves it.
pub const app_table = @import("app_table.zig");

/// One example app the graph cross-builds. The type and the table of apps
/// live in app_table.zig; they are re-exported here so every call
/// site, including build.zig, still reads them beside the rules they take an
/// arm of.
pub const CrossApp = app_table.CrossApp;
pub const cross_apps = app_table.cross_apps;

pub fn allCrossApps(b: *std.Build) []const CrossApp {
    return app_manifest.mergeWithTable(b.allocator, &app_table.cross_apps, app_manifest.discover(b));
}

/// A name in `LIBS` with no `libs/<name>` directory of its own. `ra8_io_bus`
/// is the only one today: it is the narrow way to reach the ra8_io SPI/I2C bus
/// facades without the rest of the ra8_io fabric (no ra8_fs, no ra8_sdmmc_spi,
/// no stream layer). Since RA8FW-714 those facades are all Zig, so the alias
/// contributes no C translation units: cmake/ra8_app/sources.cmake puts
/// `libs/ra8_io/inc` on the include path and links the ra8_io Zig archive.
///
/// Encoded here for the same reason the board opt-in gate is: nothing on disk
/// says a library with no directory contributes an include path and an
/// archive, and getting it wrong is a link failure at the end of a 200-TU
/// cross-build rather than anything that names the rule.
pub const LibraryAlias = struct {
    name: []const u8,
    /// Skipped when the app also names one of these: the fuller library
    /// already compiles the same translation units.
    superseded_by: []const []const u8,
    include_dir: []const u8,
    /// The Zig archive the alias links, because the units it stands for are
    /// Zig now (RA8FW-709 onward; all of them since RA8FW-714). Null when none.
    zig_archive: ?[]const u8,
};

pub const library_aliases = [_]LibraryAlias{
    .{
        .name = "ra8_io_bus",
        .superseded_by = &.{"ra8_io"},
        .include_dir = "libs/ra8_io/inc",
        .zig_archive = "ra8_io",
    },
};

/// A translation unit a named library globs in that ra8_add_app() then drops
/// again unless the app ALSO names the library whose headers it reaches for.
/// `libs/ra8_io/src/ra8_io_blockdev_vsource.c` is the case today: a bare
/// `ra8_io` globs it in, but it includes ra8_vsource.h from ra8_mem, so
/// cmake/ra8_app/sources.cmake keeps it (and puts `libs/ra8_mem/inc` on the
/// include path) only for an app that declares `ra8_mem` as well.
///
/// Encoded for the same reason the board gate is: a directory-listing graph
/// compiles the unit for every `ra8_io` consumer, and it does not fail on the
/// missing header -- `libs/ra8_mem/inc` happens to be reachable through
/// nothing at all, so what you get is an extra object in an image CMake never
/// put it in. The stack-budget slice measured the drop arm on ra8_io_swap_demo (which names
/// `ra8_io` and not `ra8_mem`): 261 units against CMake's 260, this one
/// either-only. The KEEP arm is encoded from the listfile and is not yet
/// measured -- no app in the table names `ra8_mem`.
pub const LibrarySourceGate = struct {
    /// The gated unit, repo-relative.
    source: []const u8,
    /// The library the app must also name in `LIBS` to keep it.
    satisfied_by: []const u8,
    /// The include directory that same declaration adds.
    include_dir: []const u8,
};

pub const library_source_gates = [_]LibrarySourceGate{
    .{
        .source = "libs/ra8_io/src/ra8_io_blockdev_vsource.c",
        .satisfied_by = "ra8_mem",
        .include_dir = "libs/ra8_mem/inc",
    },
};

/// The OFF_TARGET_LIBS rule, aliased so call sites read the same as before the
/// extraction.
pub const off_target_define = off_target_mod.off_target_define;

/// True when `source` is one of this app's OFF_TARGET_LIBS units.
pub fn isOffTargetSource(app: CrossApp, source: []const u8) bool {
    return off_target_mod.isOffTargetSource(app.off_target_libs, source);
}

/// True when `source` is a library unit whose companion library the app does
/// not declare.
pub fn isGatedOutLibrarySource(app: CrossApp, source: []const u8) bool {
    for (library_source_gates) |gate| {
        if (!std.mem.eql(u8, gate.source, source)) continue;
        return !declaresLibrary(app, gate.satisfied_by);
    }
    return false;
}

/// Board translation units that are opt-in rather than universal, and the
/// library an app must name in `LIBS` to get them. The rule lives in
/// cmake/ra8_app/sources.cmake, NOT in the board directory: the board glob
/// compiles every BSP unit into every app, and these two are then filtered
/// back out because they reach outside the unconditional include set
/// (`..._console_stream.c` hands back an `ra8_io_stream_t` and needs the full
/// `ra8_io`; `..._touch.c` binds GT911 through the ra8_io I2C facade, so
/// either `ra8_io` or `ra8_io_bus` will do).
///
/// Encoded here because a directory listing cannot tell you about it: globbing
/// the board's src/ and stopping there compiles `..._console_stream.c` into an
/// app that never opted in, and it fails on a missing ra8_io_stream.h rather
/// than on anything that names the gate.
pub const BoardOptIn = struct {
    suffix: []const u8,
    satisfied_by: []const []const u8,
};

pub const board_opt_in_sources = [_]BoardOptIn{
    .{ .suffix = "_console_stream.c", .satisfied_by = &.{"ra8_io"} },
    .{ .suffix = "_touch.c", .satisfied_by = &.{ "ra8_io", "ra8_io_bus" } },
};

// ===========================================================================
// The app table
// ===========================================================================

/// The universal first-party source set ra8_add_app() globs into every app,
/// plus the board layer this app selects. Each entry is globbed for `*.c`
/// non-recursively, exactly as the CMake `file(GLOB ...)` calls do.
pub const cross_source_dirs = [_][]const u8{
    "libs/ra8_core/src",
    "libs/ra8_hal/src",
    "libs/ra8_nsc/src",
    "libs/ra8_net_pal/src",
    "libs/ra8_usb_pal/src",
    "libs/ra8_secure_app/src",
    // The board layer's own src/ is NOT listed here: it is `<app.board>/src`,
    // appended per app by crossSources() below. Every app cross-built before
    // the RA8P1 board landed is an ek_ra8d2 app, so the directory sat in this list looking like
    // a constant; `ra8_add_app(BOARD ra8p1)` resolves it to a different layer
    // entirely, and a hard-coded entry would compile the RA8D2 BSP into an
    // RA8P1 image and omit the RA8P1 one.
};

/// The one directory in cross_source_dirs an app can narrow. Named so the
/// glob loop and the NSC_SRCS rule cannot drift apart about which directory
/// the subset applies to.
pub const nsc_source_dir = "libs/ra8_nsc/src";

/// Whether one `libs/ra8_nsc/src` unit is compiled into this app, as the
/// three arms of a single decision: `NO_NSC` compiles none of them, `NSC_SRCS`
/// compiles exactly the named subset, and an app that says neither compiles
/// the whole directory. Pure, so test-zig asserts all three directly instead
/// of only through a 192-unit cross-build.
///
/// Takes a repo-relative path and answers only about that directory; any
/// other path is not this rule's business and comes back true.
pub fn nscIsCompiled(app: CrossApp, relpath: []const u8) bool {
    if (!std.mem.startsWith(u8, relpath, nsc_source_dir ++ "/")) return true;
    if (app.no_nsc) return false;
    if (app.nsc_srcs.len == 0) return true;
    const name = std.fs.path.basename(relpath);
    for (app.nsc_srcs) |named| {
        if (std.mem.eql(u8, named, name)) return true;
    }
    return false;
}

/// Whether `relpath` is an NSC translation unit this app does NOT compile.
/// Pure, so both arms assert directly in test-zig instead of only through a
/// 192-TU cross-build: an app that names no NSC_SRCS compiles all ten, and an
/// app that names a subset compiles exactly that subset.
pub fn isGatedOutNscSource(app: CrossApp, relpath: []const u8) bool {
    if (app.nsc_srcs.len == 0) return false;
    if (!std.mem.startsWith(u8, relpath, nsc_source_dir ++ "/")) return false;
    const name = std.fs.path.basename(relpath);
    for (app.nsc_srcs) |named| {
        if (std.mem.eql(u8, named, name)) return false;
    }
    return true;
}

/// Boot translation units resolved per app: the app's own copy under `src/`
/// when it has one, otherwise the board layer's copy under `src/boot/`. This
/// is the per-app override rule in ra8_add_app(), and it is why
/// `libs/ra8_board_ek_ra8d2/src/boot` is NOT in cross_source_dirs above -- a
/// blind glob of that directory would link the board's vector table into an
/// app that ships its own.
const cross_boot_sources = [_][]const u8{
    "vector_table.c",
    "system_init.c",
    "secure_exception.c",
    "nmi_exception.c",
    "trustzone_init.c",
};

/// True when `basename` is one of the boot units resolved per app above. The
/// app-local glob below has to skip them, because the resolver already picked
/// the app copy or the board copy and adding the app copy a second time is a
/// duplicate object in the link.
fn isBootSource(basename: []const u8) bool {
    for (cross_boot_sources) |boot| {
        if (std.mem.eql(u8, boot, basename)) return true;
    }
    return false;
}

/// True when `relative_path` (relative to the app directory) is named in this
/// app's `AUX_SRCS`.
///
/// AUX_SRCS is the rule with the least presence on disk of any in this file:
/// the file sits under the app's own `src/`, looks exactly like every other
/// app-local helper, and compiles cleanly -- into the WRONG IMAGE. A dual-core
/// app keeps its Cortex-M33 entry point beside its M85 one (`src/cpu1_main.c`),
/// names it in AUX_SRCS, and ra8_add_app() then drops it from the primary
/// image's source list; a second executable elsewhere in the app's CMakeLists
/// compiles it for the M33. A graph that globs `<app>/src/*.c` and stops there
/// links two `main`-shaped entry points and two copies of the shared state into
/// the M85 image.
pub fn isAuxSource(app: CrossApp, relative_path: []const u8) bool {
    for (app.aux_srcs) |aux| {
        if (std.mem.eql(u8, aux, relative_path)) return true;
    }
    return false;
}

/// Whether a source the app-local glob turned up is compiled into this image
/// BY THAT GLOB. Three are not, each for its own reason, and the reasons are
/// why this is a function with tests rather than an inline condition:
///
///   main.c          already added, as the first object in the link.
///   a boot unit     already placed by the per-app boot resolver, which chose
///                   between this copy and the board's; taking it again is a
///                   duplicate object.
///   an AUX_SRCS     belongs to another image entirely (see isAuxSource).
///
/// `relative_path` is spelled relative to the app directory ("src/main.c"),
/// the way AUX_SRCS spells it in the app's CMakeLists.
pub fn appLocalIsCompiled(app: CrossApp, relative_path: []const u8) bool {
    const basename = std.fs.path.basename(relative_path);
    if (std.mem.eql(u8, basename, "main.c")) return false;
    if (isBootSource(basename)) return false;
    if (isAuxSource(app, relative_path)) return false;
    return true;
}

/// App-local override path for one Zig boot unit (`<app>/src/<stem>.zig`).
pub fn appBootZigPath(allocator: std.mem.Allocator, app: CrossApp, boot: []const u8) []const u8 {
    const stem = boot[0 .. boot.len - ".c".len];
    return std.fmt.allocPrint(allocator, "{s}/src/{s}.zig", .{ app.dir, stem }) catch @panic("OOM");
}

/// Shared RA8 Cortex-M85 SoC boot directory, used as the fourth and final
/// rung after app-local `src/`, board `src/boot/<profile>/`, and board
/// `src/boot/` overrides.
pub const soc_boot_dir = "soc/ra8/boot";

/// Which copy of one C boot unit this app links when no Zig unit wins: its own
/// when it ships one, otherwise the board override or the shared SoC default.
/// Pure so every arm can be asserted directly; the caller probes the filesystem.
pub fn bootSourcePath(
    allocator: std.mem.Allocator,
    app: CrossApp,
    boot: []const u8,
    app_has_copy: bool,
) []const u8 {
    return if (app_has_copy)
        std.fmt.allocPrint(allocator, "{s}/src/{s}", .{ app.dir, boot }) catch @panic("OOM")
    else
        std.fmt.allocPrint(allocator, "{s}/{s}", .{ soc_boot_dir, boot }) catch @panic("OOM");
}

/// Board-level override path for one C boot unit (`<board>/src/boot/<boot>`).
pub fn boardBootSourcePath(allocator: std.mem.Allocator, app: CrossApp, boot: []const u8) []const u8 {
    return std.fmt.allocPrint(allocator, "{s}/src/boot/{s}", .{ app.board, boot }) catch @panic("OOM");
}

/// Where one boot unit comes from: a C translation unit compiled at the app's
/// bar, or a boot unit written in Zig and built as its OWN object. Never a
/// static archive member: the vector table defines the handlers as weak aliases
/// of Default_Handler, so a handler has to arrive as a strong definition in an
/// object of its own, and an app-local C copy still has to be able to replace it.
pub const BootUnit = union(enum) {
    c: []const u8,
    zig: []const u8,
};

/// What a Zig boot unit learns about the app it is linked into, as
/// `@import("boot_options")`. CMake's `_ra8_app_zig_boot_object` writes the
/// same fields from the app's `RA8_TRUSTZONE_ENABLE` and per-app
/// `RA8_APP_BOOT_*` gates.
pub const BootOptions = struct {
    trust_zone: bool,
    cache_mpu: bool,
    mpu_via_hal: bool,
    cache_via_hal: bool,
    cgc_before_tz: bool,
    ns_xip: bool,
};

pub fn bootOptions(app: CrossApp) BootOptions {
    return .{
        .trust_zone = app.trust_zone,
        .cache_mpu = app.cache_mpu,
        .mpu_via_hal = app.mpu_via_hal,
        .cache_via_hal = app.cache_via_hal,
        .cgc_before_tz = app.cgc_before_tz,
        .ns_xip = app.ns_xip,
    };
}

pub const NscOptions = struct {
    trust_zone: bool,
    app_uart_log: bool,
    has_ek_ra8d2_panel: bool,
    modules: []const []const u8,
};

pub const all_nsc_modules = [_][]const u8{
    "cgc",
    "comms",
    "drw",
    "dualcore",
    "eth",
    "io",
    "key_vault",
    "log",
    "lpm",
    "ota",
    "panel",
    "periph_init",
    "wdt",
    "xspi",
};

fn nscModuleName(src_name: []const u8) []const u8 {
    var stem = std.fs.path.basename(src_name);
    if (std.mem.endsWith(u8, stem, ".c")) stem = stem[0 .. stem.len - 2] else if (std.mem.endsWith(u8, stem, ".zig")) stem = stem[0 .. stem.len - 4];
    if (std.mem.startsWith(u8, stem, "ra8_nsc_")) stem = stem["ra8_nsc_".len..];
    return stem;
}

/// Options passed to `libs/ra8_nsc/src/root.zig` when compiling the app's
/// Zig NSC object (`null` when `NO_NSC` disables the NSC veneers).
pub fn nscOptionsForApp(allocator: std.mem.Allocator, app: CrossApp) ?NscOptions {
    if (app.no_nsc) return null;
    var app_uart_log = false;
    for (app.local.defines) |def| {
        if (std.mem.eql(u8, def, "-DRA8_APP_UART_LOG")) {
            app_uart_log = true;
            break;
        }
    }
    const modules: []const []const u8 = if (app.nsc_srcs.len == 0)
        &all_nsc_modules
    else blk: {
        const list = allocator.alloc([]const u8, app.nsc_srcs.len) catch @panic("OOM");
        for (app.nsc_srcs, 0..) |name, i| list[i] = nscModuleName(name);
        break :blk list;
    };
    return .{
        .trust_zone = app.trust_zone,
        .app_uart_log = app_uart_log,
        .has_ek_ra8d2_panel = std.mem.eql(u8, app.board, "libs/ra8_board_ek_ra8d2"),
        .modules = modules,
    };
}

/// Board-level override path for one Zig boot unit (`<board>/src/boot/<stem>.zig`).
pub fn bootZigPath(allocator: std.mem.Allocator, app: CrossApp, boot: []const u8) []const u8 {
    const stem = boot[0 .. boot.len - ".c".len];
    return std.fmt.allocPrint(allocator, "{s}/src/boot/{s}.zig", .{ app.board, stem }) catch @panic("OOM");
}

/// Shared SoC default path for one Zig boot unit (`soc/ra8/boot/<stem>.zig`).
pub fn socBootZigPath(allocator: std.mem.Allocator, boot: []const u8) []const u8 {
    const stem = boot[0 .. boot.len - ".c".len];
    return std.fmt.allocPrint(allocator, "{s}/{s}.zig", .{ soc_boot_dir, stem }) catch @panic("OOM");
}

/// Pure resolver matching `ra8_add_app()`'s non-profile rungs: app `src/` copy,
/// then board `src/boot/` (`.zig`, then `.c`), then shared SoC `soc/ra8/boot/`
/// (`.zig`, then `.c`).
pub fn resolveBootUnitWithBoard(
    allocator: std.mem.Allocator,
    app: CrossApp,
    boot: []const u8,
    app_has_copy: bool,
    board_has_zig: bool,
    board_has_c: bool,
    soc_has_zig: bool,
) BootUnit {
    if (app_has_copy) return .{ .c = bootSourcePath(allocator, app, boot, true) };
    if (board_has_zig) return .{ .zig = bootZigPath(allocator, app, boot) };
    if (board_has_c) return .{ .c = boardBootSourcePath(allocator, app, boot) };
    if (soc_has_zig) return .{ .zig = socBootZigPath(allocator, boot) };
    return .{ .c = bootSourcePath(allocator, app, boot, false) };
}

/// Shorthand for the default-fallback case (no board override): app C copy,
/// else shared SoC Zig unit, else shared SoC C unit.
pub fn resolveBootUnit(
    allocator: std.mem.Allocator,
    app: CrossApp,
    boot: []const u8,
    app_has_copy: bool,
    has_zig: bool,
) BootUnit {
    return resolveBootUnitWithBoard(allocator, app, boot, app_has_copy, false, false, has_zig);
}

fn bootPathExists(b: *std.Build, path: []const u8) bool {
    return src_tree.exists(b, path);
}

fn resolveBoot(b: *std.Build, app: CrossApp, boot: []const u8) BootUnit {
    const app_zig = appBootZigPath(b.allocator, app, boot);
    if (bootPathExists(b, app_zig)) return .{ .zig = app_zig };
    const app_has_copy = bootPathExists(b, b.fmt("{s}/src/{s}", .{ app.dir, boot }));
    if (!app_has_copy) if (profileBootUnit(b, app, boot)) |unit| return unit;
    const board_has_zig = bootPathExists(b, bootZigPath(b.allocator, app, boot));
    const board_has_c = bootPathExists(b, boardBootSourcePath(b.allocator, app, boot));
    const soc_has_zig = bootPathExists(b, socBootZigPath(b.allocator, boot));
    return resolveBootUnitWithBoard(b.allocator, app, boot, app_has_copy, board_has_zig, board_has_c, soc_has_zig);
}

/// The board boot units this app links as standalone Zig objects.
pub fn crossBootZigUnits(b: *std.Build, app: CrossApp) []const []const u8 {
    var units: std.ArrayList([]const u8) = .empty;
    for (cross_boot_sources) |boot| {
        switch (resolveBoot(b, app, boot)) {
            .zig => |path| units.append(b.allocator, path) catch @panic("OOM"),
            .c => {},
        }
    }
    return units.items;
}

/// The middle rung of the boot resolver: the board's `src/boot/<profile>/`
/// copy of one boot unit, or null when the app names no `BOOT_PROFILE`. A
/// profile directory holds only the units it overrides, so the caller probes
/// the returned path and falls through to the board default when it is absent.
pub fn profileBootPath(allocator: std.mem.Allocator, app: CrossApp, boot: []const u8) ?[]const u8 {
    const profile = app.boot_profile orelse return null;
    return std.fmt.allocPrint(allocator, "{s}/src/boot/{s}/{s}", .{ app.board, profile, boot }) catch @panic("OOM");
}

/// The profile rung as cmake/ra8_app/sources.cmake walks it: the profile's C
/// copy, else its Zig spelling (RA8FW-659), else null so the board default
/// applies.
fn profileBootUnit(b: *std.Build, app: CrossApp, boot: []const u8) ?BootUnit {
    const c_path = profileBootPath(b.allocator, app, boot) orelse return null;
    if (bootPathExists(b, c_path)) return .{ .c = c_path };
    const stem = c_path[0 .. c_path.len - ".c".len];
    const zig_path = b.fmt("{s}.zig", .{stem});
    if (bootPathExists(b, zig_path)) return .{ .zig = zig_path };
    return null;
}

/// Include path, in the order ra8_add_app() adds it. Order is preserved
/// because a header shadowed by an earlier directory resolves differently, and
/// a parity claim that only holds for one ordering is not a parity claim.
pub const cross_include_dirs = [_][]const u8{
    "arch/armv8m/inc",
    "arch",
    "libs/ra8_core/inc",
    "soc/ra8/inc",
    "soc/ra8/boot/inc",
    "libs/ra8_hal/inc",
    "libs/ra8_net_pal/inc",
    "libs/ra8_usb_pal/inc",
    // RA8FW-318: ra8_nsc.h includes ra8_io_netif.h, and the NSC sources
    // compile into every app that does not name NO_NSC. The seam rides the
    // universal include set (its archive stays out: the veneers reference it
    // weakly), so the directory goes on the path ahead of ra8_nsc.
    "libs/ra8_io/inc",
    // ra8_mpu/inc is NOT on this list: no universal source spells ra8_mpu.h.
    // cmake/ra8_add_app.cmake reaches it only through a LIBS row (the LIBS
    // loop appends libs/<name>/inc to _ra8_lib_inc), so the Zig graph does
    // the same via .libraries. tz_nsc_cgc_usb is the only app in the table
    // whose boot unit spells the header; the RA8P1 board's boot unit opens
    // its own only under RA8_BOOT_MPU_VIA_HAL, which no app defines.
    "libs/ra8_nsc/inc",
    "libs/ra8_secure_app/inc",
    // The neutral fw_if_* port contracts. The board umbrella publishes the
    // board's clock profile, which is written against fw_if_clock.h, so every
    // app that speaks board coordinates needs this on the path.
    // cmake/ra8_add_app.cmake spells it here, after ra8_secure_app and ahead
    // of the board directory, and the order is load-bearing: a board header
    // shadows a same-named one from this set.
    "libs/if/inc",
    // `<app.board>/inc` closes this list, appended per app by
    // crossIncludeDirs() below rather than spelled here: see the note on
    // cross_source_dirs. It is LAST of the universal set and ahead of every
    // library directory, so a board header shadows a library's same-named one.
};

/// The include directories the Zig universal list carries without a CMake
/// counterpart. Each one is a named seam, not an accident: `libs/ra8_io/inc`
/// exists because ra8_nsc.h includes ra8_io_netif.h and the NSC sources
/// compile into every app that does not name NO_NSC, while CMake reaches the
/// same header through ra8_shared_lib_includes() on the NSC units' compile
/// surface (RA8FW-318). A new seam joins this list only with its own comment.
pub const universal_include_exceptions = [_][]const u8{"libs/ra8_io/inc"};

/// The one mismatch includeParityDrift() can find. `dropped`: a directory
/// cmake/ra8_add_app.cmake's universal block spells that the Zig list lost,
/// or no longer spells at the position CMake's order implies. `smuggled`: a
/// `libs/` directory only the Zig list carries, exception list
/// notwithstanding.
pub const IncludeParityDrift = struct {
    dropped: ?[]const u8 = null,
    smuggled: ?[]const u8 = null,
};

/// The literal `libs/<name>/inc` entries inside ra8_add_app()'s universal
/// target_include_directories block, in the order the block spells them.
/// The app-owned directories, the board directory and the two variables
/// (`${_ra8_lib_inc}`, `${_ra8_extra_inc}`) are not literal and so do not
/// appear; the Zig graph mirrors those with its own mechanisms.
pub fn cmakeUniversalIncludeEntries(source: []const u8, allocator: std.mem.Allocator) error{OutOfMemory}![]const []const u8 {
    const block_start = std.mem.indexOf(u8, source, "target_include_directories(\n    ${_ra8_elf}") orelse
        @panic("ra8: ra8_add_app() lost its universal target_include_directories block (RA8FW-1255)");
    const block_end = std.mem.indexOfPos(u8, source, block_start, "\n  )") orelse
        @panic("ra8: ra8_add_app()'s universal target_include_directories block never closes (RA8FW-1255)");
    const block = source[block_start..block_end];

    var entries: std.ArrayList([]const u8) = .empty;
    const marker = "${RA8_REPO_ROOT}/libs/";
    var rest = block;
    while (std.mem.indexOf(u8, rest, marker)) |at| {
        rest = rest[at + marker.len ..];
        const slash = std.mem.indexOfScalar(u8, rest, '/') orelse break;
        const name = rest[0..slash];
        if (!std.mem.startsWith(u8, rest[slash..], "/inc")) continue;
        const entry = std.fmt.allocPrint(allocator, "libs/{s}/inc", .{name}) catch return error.OutOfMemory;
        var duplicate = false;
        for (entries.items) |previous| {
            if (std.mem.eql(u8, previous, entry)) {
                duplicate = true;
                break;
            }
        }
        if (!duplicate) entries.append(allocator, entry) catch return error.OutOfMemory;
    }
    return entries.items;
}

/// Whether the Zig universal include list and CMake's still agree: every
/// CMake-spelled directory must appear on the Zig path in CMake's order, and
/// every `libs/` entry on the Zig path must be CMake's or a named exception.
pub fn includeParityDrift(cm_entries: []const []const u8) ?IncludeParityDrift {
    var cursor: usize = 0;
    for (cm_entries) |entry| {
        var found = false;
        var i = cursor;
        while (i < cross_include_dirs.len) : (i += 1) {
            if (std.mem.eql(u8, cross_include_dirs[i], entry)) {
                found = true;
                cursor = i + 1;
                break;
            }
        }
        if (!found) return .{ .dropped = entry };
    }

    for (cross_include_dirs) |entry| {
        if (!std.mem.startsWith(u8, entry, "libs/")) continue;
        for (universal_include_exceptions) |exception| {
            if (std.mem.eql(u8, entry, exception)) break;
        } else {
            var in_cmake = false;
            for (cm_entries) |cm_entry| {
                if (std.mem.eql(u8, cm_entry, entry)) {
                    in_cmake = true;
                    break;
                }
            }
            if (!in_cmake) return .{ .smuggled = entry };
        }
    }
    return null;
}

var universal_include_parity_ran = false;

/// One configure-time check that the Zig universal include list and
/// cmake/ra8_add_app.cmake's still agree (RA8FW-1255). Wired into
/// crossIncludeDirs() so every consumer of the list reads a path this check
/// has run for; the flag makes the per-app calls free, and the read is
/// dependency-tracked, so editing the CMake block re-runs it.
pub fn assertUniversalIncludeParity(b: *std.Build) void {
    if (universal_include_parity_ran) return;
    universal_include_parity_ran = true;
    const source = src_tree.readFile(b, "cmake/ra8_add_app.cmake", 256 * 1024) catch
        @panic("ra8: cannot read cmake/ra8_add_app.cmake to check include-path parity (RA8FW-1255)");
    const entries = cmakeUniversalIncludeEntries(source, b.allocator) catch @panic("OOM");
    if (includeParityDrift(entries)) |drift| {
        if (drift.dropped) |dir| std.debug.panic(
            "ra8: cmake/ra8_add_app.cmake's universal include path spells {s}, which the Zig cross_include_dirs list does not spell in CMake's order anymore (RA8FW-1255)",
            .{dir},
        );
        if (drift.smuggled) |dir| std.debug.panic(
            "ra8: the Zig cross_include_dirs list spells {s}, which cmake/ra8_add_app.cmake's universal block does not and universal_include_exceptions does not cover (RA8FW-1255)",
            .{dir},
        );
    }
}

/// The chip adapter include directories every board app gets, in the order
/// cmake/ra8_app/board_adapters.cmake appends them: the board's clock profile
/// includes fw_if_clock_ra8.h and its GPT profile includes fw_if_pwm_ra8.h and
/// fw_if_timer_ra8.h.
pub const board_adapter_include_dirs = [_][]const u8{
    "libs/if_ra8_cgc/inc",
    "libs/if_ra8_gpt/inc",
};

/// Collect `*.c` from one directory, sorted, so the link order is stable
/// across machines and two builds of the same tree produce the same ELF.
pub fn collectCSources(b: *std.Build, dir_path: []const u8, out: *std.ArrayList([]const u8)) void {
    var dir = src_tree.openDir(b, dir_path) catch |err| {
        std.debug.panic("ra8: cannot read source directory '{s}': {s}", .{ dir_path, @errorName(err) });
    };
    defer dir.close(b.graph.io);

    var names: std.ArrayList([]const u8) = .empty;
    var it = dir.iterate();
    while (it.next(b.graph.io) catch |err| {
        std.debug.panic("ra8: cannot walk '{s}': {s}", .{ dir_path, @errorName(err) });
    }) |entry| {
        if (entry.kind != .file) continue;
        if (!std.mem.endsWith(u8, entry.name, ".c")) continue;
        names.append(b.allocator, b.dupe(entry.name)) catch @panic("OOM");
    }
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lessThan(_: void, a: []const u8, c: []const u8) bool {
            return std.mem.lessThan(u8, a, c);
        }
    }.lessThan);
    for (names.items) |name| {
        out.append(b.allocator, b.fmt("{s}/{s}", .{ dir_path, name })) catch @panic("OOM");
    }
}

/// True when `app` names `library` in its `LIBS`.
pub fn declaresLibrary(app: CrossApp, library: []const u8) bool {
    for (app.libraries) |declared| {
        if (std.mem.eql(u8, declared, library)) return true;
    }
    return false;
}

/// The target an app's Zig code is built for: cortex-m85 with single-precision
/// hard float (`fp_armv8d16sp`), matching zig_libs.cmake and GCC's `-mfpu=fpv5-sp-d16`.
pub const zig_target_query = arm_flags.hardFloatQuery(&std.Target.arm.cpu.cortex_m85, null);

/// False for an app whose main is a Zig root (`zig_main`): it has no
/// `src/main.c`, and listing one would fail the compile on a missing file.
pub fn hasCMain(app: CrossApp) bool {
    return app.zig_main == null;
}

/// True when `app` compiles `<dir>/src/main.c` under `include_c_main`.
pub fn includesCMain(app: CrossApp, include_c_main: bool) bool {
    return include_c_main and hasCMain(app);
}

/// Every C translation unit in the app's link, in ra8_add_app()'s own order:
/// the app's main.c, the resolved boot files, the globbed universal set, then
/// whatever the app's `LIBS` add on top.
pub fn crossSources(b: *std.Build, app: CrossApp) []const []const u8 {
    return crossSourcesWithMain(b, app, hasCMain(app));
}

/// Same as `crossSources`, allowing archive-supplied `main` clients (such as
/// Rust firmware crates) to omit `<dir>/src/main.c` while keeping every
/// universal, boot, board, and Zig library TU.
pub fn crossSourcesWithMain(b: *std.Build, app: CrossApp, include_c_main: bool) []const []const u8 {
    var sources: std.ArrayList([]const u8) = .empty;

    if (includesCMain(app, include_c_main)) sources.append(b.allocator, b.fmt("{s}/src/main.c", .{app.dir})) catch @panic("OOM");

    for (cross_boot_sources) |boot| {
        switch (resolveBoot(b, app, boot)) {
            .c => |path| sources.append(b.allocator, path) catch @panic("OOM"),
            // Built as its own object in cross_image.zig, not a C unit.
            .zig => {},
        }
    }

    // Everything else the app keeps under `src/`: ra8_add_app() globs that
    // directory and compiles what is left after main.c (added above), the boot
    // units the resolver just placed, and the app's AUX_SRCS are taken out of
    // it. Globbing without those three subtractions is not a smaller parity
    // claim, it is a different image.
    var app_local: std.ArrayList([]const u8) = .empty;
    collectCSources(b, b.fmt("{s}/src", .{app.dir}), &app_local);
    for (app_local.items) |source| {
        if (!appLocalIsCompiled(app, source[app.dir.len + 1 ..])) continue;
        sources.append(b.allocator, source) catch @panic("OOM");
    }

    // EXTRA_SRCS, appended in the order the app names them and BEFORE the
    // library globs, which is the order cmake/ra8_app/sources.cmake builds the
    // list in and therefore the order the objects reach the linker.
    for (app.extra_srcs) |source| sources.append(b.allocator, source) catch @panic("OOM");

    for (cross_source_dirs) |dir_path| {
        // NO_NSC drops the whole libs/ra8_nsc/src glob, ahead of NSC_SRCS and
        // for the same reason: cmake/ra8_app/sources.cmake decides that one
        // directory three ways, and neither the glob nor the subset is what
        // an app naming NO_NSC gets. Its include directory stays on the path
        // regardless -- see CrossApp.no_nsc, and nscIsCompiled below for both
        // decisions as one predicate.
        if (std.mem.eql(u8, dir_path, nsc_source_dir) and app.no_nsc) continue;
        // NSC_SRCS replaces the glob of libs/ra8_nsc/src with exactly the
        // files the app named, in the order it named them. See
        // CrossApp.nsc_srcs: this is a subtraction no listing shows, and the
        // build succeeds either way.
        if (std.mem.eql(u8, dir_path, nsc_source_dir) and app.nsc_srcs.len > 0) {
            // libs/ra8_nsc/src migrated to Zig (`zigNscObject`); skip the
            // legacy C path list when NSC_SRCS narrows the module set.
            continue;
        }
        collectCSources(b, dir_path, &sources);
    }
    // The board layer this app selected, last of the universal set and
    // resolved per app rather than hard-coded.
    collectCSources(b, b.fmt("{s}/src", .{app.board}), &sources);

    // Named libraries. A library with a directory of its own contributes
    // `libs/<name>/src/*.c`; a board named in LIBS contributes the same set the
    // universal glob already took, minus src/boot (the per-app override above
    // decides those), so it lands as duplicates and is deduplicated below.
    for (app.libraries) |library| {
        if (std.mem.eql(u8, library, "unarch")) continue;
        if (migrated_libs.pathFor(b, library)) |lib_path| {
            const library_dir = b.fmt("{s}/src", .{lib_path});
            if (src_tree.exists(b, library_dir)) collectCSources(b, library_dir, &sources);
        }
    }
    sources.appendSlice(b.allocator, vendored_arm.extraSources(b, app.libraries)) catch @panic("OOM");

    // OFF_TARGET_LIBS, last of the whole list and at their own preprocessor
    // view. See off_target.zig.
    off_target_mod.appendSources(b, app.off_target_libs, &sources, collectCSources);

    // Drop the opt-in board units this app did not opt into (see
    // board_opt_in_sources), then the duplicates a named board produces.
    var kept: std.ArrayList([]const u8) = .empty;
    var seen = std.StringHashMap(void).init(b.allocator);
    for (sources.items) |source| {
        if (isGatedOutBoardSource(app, source)) continue;
        if (isGatedOutLibrarySource(app, source)) continue;
        if (seen.contains(source)) continue;
        seen.put(source, {}) catch @panic("OOM");
        kept.append(b.allocator, source) catch @panic("OOM");
    }
    return kept.items;
}

/// The app's include path, in the order ra8_add_app() adds it: the app's own
/// directories, the universal first-party set, then one directory per named
/// library that has headers.
pub fn crossIncludeDirs(b: *std.Build, app: CrossApp) []const []const u8 {
    assertUniversalIncludeParity(b);
    var dirs: std.ArrayList([]const u8) = .empty;
    // CMake adds `<app>/inc` UNCONDITIONALLY, and it is FIRST, ahead of the
    // app's own src/ and every library: an app-local header shadows a
    // same-named one further down the path. cpu1_pingpong is the app that
    // ships one (inc/shared_pingpong.h, the dual-core mailbox contract).
    //
    // It is emitted for an app that ships no inc/ too, which is a real
    // difference and not a formality: this list is also what
    // `zig build compile-db` writes, and a database row whose include path is
    // one directory short of the compiler's is a row clang-tidy resolves
    // differently than the build did. The stack-budget slice measured it on ra8_io_swap_demo,
    // which ships no inc/; the step spells an absent directory as a plain -I
    // string, because only an existing directory can be declared as a step
    // input.
    dirs.append(b.allocator, b.fmt("{s}/inc", .{app.dir})) catch @panic("OOM");
    dirs.append(b.allocator, b.fmt("{s}/src", .{app.dir})) catch @panic("OOM");
    dirs.appendSlice(b.allocator, &cross_include_dirs) catch @panic("OOM");
    dirs.append(b.allocator, b.fmt("{s}/inc", .{app.board})) catch @panic("OOM");

    // The chip adapters' headers ride with the board, ahead of every named
    // library, where cmake/ra8_app/sources.cmake puts them through
    // _ra8_app_board_adapter_includes(). No app names an adapter in LIBS.
    for (board_adapter_include_dirs) |adapter_inc| {
        const exists = src_tree.exists(b, adapter_inc);
        if (exists) dirs.append(b.allocator, adapter_inc) catch @panic("OOM");
    }

    for (app.libraries) |library| {
        if (migrated_libs.pathFor(b, library)) |lib_path| {
            const library_inc = b.fmt("{s}/inc", .{lib_path});
            if (src_tree.exists(b, library_inc)) dirs.append(b.allocator, library_inc) catch @panic("OOM");
        }
    }
    dirs.appendSlice(b.allocator, vendored_arm.extraIncludeDirs(b, app.libraries)) catch @panic("OOM");
    // The include directory a gated library unit's companion brings with it,
    // added where cmake/ra8_app/sources.cmake adds it: after the per-library
    // directories, before the alias one.
    for (library_source_gates) |gate| {
        if (declaresLibrary(app, gate.satisfied_by)) {
            dirs.append(b.allocator, gate.include_dir) catch @panic("OOM");
        }
    }
    for (library_aliases) |alias| {
        if (!declaresLibrary(app, alias.name)) continue;
        var superseded = false;
        for (alias.superseded_by) |fuller| {
            if (declaresLibrary(app, fuller)) superseded = true;
        }
        if (!superseded) dirs.append(b.allocator, alias.include_dir) catch @panic("OOM");
    }

    // Every OFF_TARGET_LIBS entry's `inc`, which lands on EVERY unit in the
    // app and not only on the library's own. See off_target.zig.
    off_target_mod.appendIncludeDirs(b, app.off_target_libs, &dirs);

    // One directory per EXTRA_SRCS entry, deduplicated, added LAST of
    // everything ra8_add_app() puts on the path (cmake/ra8_add_app.cmake
    // spells `${_ra8_extra_inc}` after `${_ra8_lib_inc}` in the same
    // target_include_directories call).
    for (app.extra_srcs) |source| {
        dirs.append(b.allocator, std.fs.path.dirname(source) orelse ".") catch @panic("OOM");
    }
    // Then whatever the app's own CMakeLists adds, which lands after
    // ra8_add_app() has already run.
    dirs.appendSlice(b.allocator, app.local.include_dirs) catch @panic("OOM");
    if (app.local.baked_font) dirs.append(b.allocator, "libs/ra8_fonts") catch @panic("OOM");

    var kept: std.ArrayList([]const u8) = .empty;
    var seen = std.StringHashMap(void).init(b.allocator);
    for (dirs.items) |dir_path| {
        if (seen.contains(dir_path)) continue;
        seen.put(dir_path, {}) catch @panic("OOM");
        kept.append(b.allocator, dir_path) catch @panic("OOM");
    }
    return kept.items;
}

/// True when `source` is a board unit whose companion library is absent from
/// the app's declared `LIBS`.
pub fn isGatedOutBoardSource(app: CrossApp, source: []const u8) bool {
    if (!std.mem.startsWith(u8, source, app.board)) return false;
    for (board_opt_in_sources) |gate| {
        if (!std.mem.endsWith(u8, source, gate.suffix)) continue;
        for (gate.satisfied_by) |required| {
            if (declaresLibrary(app, required)) return false;
        }
        return true;
    }
    return false;
}
