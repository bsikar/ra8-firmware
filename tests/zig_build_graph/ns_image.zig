//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The Non-Secure image of a two-project TrustZone build (part of RA8FW-339).
//!
//! The TrustZone secure build taught the graph the SECURE half of `tz_nsc_cgc_usb`: 192 TUs, the
//! `NSC_SRCS` veneer subset, `-mcmse`, and the CMSE import library the link
//! emits. That is one of the app's two images. The other one is a SEPARATE
//! executable the app's own CMakeLists declares with a raw `add_executable`,
//! linked against that import library at the Non-Secure addresses, and the two
//! are merged into one flashable hex.
//!
//! Five rules live here that no `ra8_add_app()` app can show, four of them
//! silent:
//!
//! 1. A raw `add_executable` target gets the toolchain's global flags and
//!    whatever its own CMakeLists asks for, in ITS declaration order. Here
//!    that order is the reverse of `ra8_add_app()`'s: `-fshort-enums`
//!    `-ffreestanding` land BEFORE the warning profile, not after it (the EXTRA_SRCS
//!    slice fixed the other direction). Compilers do not care; a compile-database
//!    row diffed against a real configure does.
//! 2. The middleware is a VARIANT, not the one the secure side uses:
//!    `cmake/threadx_ns.cmake` adds `RA8_THREADX_NON_SECURE`, which flips
//!    `port/threadx/inc/tx_user.h` from `TX_SINGLE_MODE_SECURE` to
//!    `TX_SINGLE_MODE_NON_SECURE`. Same 185 kernel sources, a different
//!    kernel, and not one diagnostic if the define goes missing.
//! 3. First-party TUs the secure side also compiles are recompiled NS-private
//!    (`ra8_scb.c`, the `ra8_usb*` driver; `ra8_log` is Zig now and arrives
//!    as ra8_core's archive, and the MSTP gate is Zig in ra8_hal's
//!    periph_ns_alias archive variant). A
//!    single shared copy links fine and faults INVTRAN across the S/NS
//!    boundary at run time.
//! 4. A second vendored tree (USBX) with suppressions measured per set: the
//!    172 core and 15 CDC-ACM TUs take `-Wno-discarded-qualifiers`
//!    `-Wno-cast-align`; the 8 first-party `ux_dcd_ra8_usb*.c` bridge TUs
//!    beside them keep the full `-Werror` bar. A directory-wide `-w` would
//!    quietly cover the bridge too.
//! 5. The link takes the Secure image's import library as an ordinary input
//!    and carries NO `-lgcc` at all, because the NS target names no link
//!    libraries but `threadx_ns`. That is why the archive carries the three
//!    `ra8_freestanding_*` shims: they are this image's libc.
//!
//! Every field below was measured from a real standalone configure's own
//! `compile_commands.json` and `build.ninja`, not read off the listfiles.

const std = @import("std");
const zigcc_toolchain = @import("zigcc_toolchain.zig");
const app_zig_source = @import("app_zig_source.zig");
const middleware_mod = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");
const app_local = @import("app_local.zig");
const ns_linker_script = @import("ns_linker_script.zig");

/// One vendored tree the NS image compiles into itself, as the app's own
/// `file(GLOB)` selects it.
pub const ZigArchive = app_local.ZigArchive;

pub const VendoredSet = struct {
    dir: []const u8,
    /// Basename prefix the glob selects. Empty means every `*.c` in the
    /// directory. `ux_device_class_cdc_acm_` is a prefix rather than the whole
    /// directory on purpose: the tree holds 225 class drivers and this image
    /// wants 15 of them.
    prefix: []const u8 = "",
    /// Basename prefixes the app's `list(FILTER ... EXCLUDE REGEX)` removes.
    /// The two device/host simulators are not built for hardware.
    excluded_prefixes: []const []const u8 = &.{},
    /// Warning suppressions this set alone carries, via
    /// `set_source_files_properties(... COMPILE_OPTIONS ...)`. They land LAST
    /// on the compile line, after the target's own options.
    suppressions: []const []const u8 = &.{},
};

/// The Non-Secure executable of a two-project TrustZone app.
pub const NsImage = struct {
    /// CMake's target name without the `.elf`, which is also the stem of every
    /// artifact it writes.
    name: []const u8,
    /// The app's own sources, spelled relative to the app directory exactly as
    /// `add_executable` spells them. These are the same three files the SECURE
    /// target lists in `AUX_SRCS` to keep OUT of its image: one file
    /// set, two images, and the only thing that decides which is which is
    /// these two lists agreeing.
    app_sources: []const []const u8,
    /// First-party TUs compiled FRESH into this image, repo-relative and named
    /// one by one. Never globbed: a glob of `libs/ra8_hal/src` would build a
    /// second 200-TU image.
    private_sources: []const []const u8,
    /// First-party Zig bridge sources built with `translate-c` over this
    /// image's own include and define set.
    zig_sources: []const []const u8 = &.{},
    vendored: []const VendoredSet,
    /// `target_compile_definitions(... PRIVATE ...)` on this target.
    defines: []const []const u8,
    /// Include directories relative to the APP directory, in call order.
    app_include_dirs: []const []const u8,
    /// Repo-relative include directories, in call order across the target's
    /// `target_include_directories` calls.
    include_dirs: []const []const u8,
    /// The target's own SYSTEM include directories (`-isystem`). The vendored
    /// USBX headers are not clean under the first-party profile, and `-isystem`
    /// is what keeps their diagnostics from failing the first-party TUs that
    /// include them.
    system_include_dirs: []const []const u8,
    /// The middleware this image links, by name. `threadx_ns`, not `threadx`.
    uses: []const u8,
    /// `ra8_target_enable_project_warnings(... STACK_USAGE_BYTES <n>)`: a raw
    /// target does not get the profile for free, and the app's CMakeLists says
    /// so in as many words. Without that call the NS image would compile with
    /// no `-Wall`/`-Werror` at all.
    stack_bytes: u32 = 2200,
    /// `XIP`: run the read-only half from OSPI flash instead of copying it to
    /// SRAM2. The one axis `ns_image.ld.in` substitutes on, so it is one bool
    /// here rather than a second script.
    xip: bool = false,
    /// `LINKER`: an app-relative script that OVERRIDES the generated one, for a
    /// layout the board template does not express.
    ///
    /// Null is the ordinary case and means the script is CONFIGURED from
    /// `ns_image.ld.in` (ns_linker_script.zig), which is what
    /// `ra8_add_ns_image.cmake:148-154` does when the caller names no `LINKER`.
    /// It is optional rather than a path because the generated script has no
    /// path in the source tree at all: CMake writes it into the app's binary
    /// directory, and this build has no such directory.
    linker_script: ?[]const u8 = null,
    /// Migrated libraries the target links as per-CPU Zig archives through
    /// `ra8_link_zig_library_for_cpu()`, in the app's call order, ra8_core
    /// excepted: that one always follows the kernel (see `Context`).
    ///
    /// A raw target gets no LIBS sweep, so a library whose C was retired into
    /// a Zig archive leaves the NS image with an undefined symbol unless the
    /// app names it here. `ra8_usb_device_compose` went that way when
    /// 3c676497 deleted `ra8_usb_compose.c` from this app's source list.
    zig_libraries: []const []const u8 = &.{},
    /// Parallel to `zig_libraries`: true where that entry links the
    /// NS-alias variant of its archive, built with -Dperiph_ns_alias=true
    /// (RA8FW-832). Optional, so the rows that name no variant stay
    /// untouched; when set, one flag per entry, in the same order.
    zig_libraries_ns_alias: []const bool = &.{},
    /// Link options the target adds ahead of the script. `-nostartfiles`
    /// because the Secure boot copies `.data` and `ns_reset_handler` zeroes
    /// `.bss`, so there is no C runtime startup to link.
    link_flags: []const []const u8,
    vendored_units: []const Unit = &.{},
    baked_font: bool = false,
    compile_options: []const []const u8 = &.{},
    middleware_compile_options: []const []const u8 = &.{},
    skip_hex_merge: bool = false,
    zig_archives: []const ZigArchive = &.{},
    link_libs: []const []const u8 = &.{},
};

/// The RoT header unit every NS image carries (a Zig object since RA8FW-639),
/// and the include directory the app sources read `ra8_tz_secure_boot.h` from.
///
/// `ra8_add_ns_image.cmake` adds both to the target it creates rather than
/// asking each caller for them: the record is a compiled object so that its
/// magic comes from the verifier's own constant (`regs.NsRot.magic`), instead
/// of `LONG()` words hand-copied into each script. Forgetting it is an
/// undefined `g_ra8_ns_rot_header` at link, which is loud but pointless, so the
/// graph adds it by construction too.
///
/// It sits outside `libs/ra8_tz_secure_boot/src` deliberately: `ra8_add_app()`
/// globs that directory into the four apps that name the library for their
/// SECURE image, and a `.ns_rot_header` section in a Secure ELF is an orphan
/// its script never places.
pub const rot_header_include_dir = "libs/ra8_tz_secure_boot/inc";

/// `-fshort-enums -ffreestanding`, in the order the NS target declares them
/// and in the position CMake puts them: before the warning profile, because
/// `target_compile_options()` runs before
/// `ra8_target_enable_project_warnings()` in the app's CMakeLists. The same
/// two flags sit AFTER the profile on every `ra8_add_app()` target, which is
/// the whole reason this is a separate list rather than a shared constant.
pub const target_dialect_flags = [_][]const u8{ "-fshort-enums", "-ffreestanding" };

/// One translation unit of the NS image and the suppressions its own set
/// carries.
pub const Unit = struct {
    path: []const u8,
    suppressions: []const []const u8 = &.{},
};

fn lessThanPath(_: void, a: Unit, b: Unit) bool {
    return std.mem.lessThan(u8, a.path, b.path);
}

fn isExcluded(set: VendoredSet, basename: []const u8) bool {
    for (set.excluded_prefixes) |prefix| {
        if (std.mem.startsWith(u8, basename, prefix)) return true;
    }
    return false;
}

/// True when the glob for `set` selects `basename`: the prefix matches and no
/// exclusion does. A pure predicate so both arms of both rules are assertable
/// without a 400-TU cross-build.
pub fn vendoredSelects(set: VendoredSet, basename: []const u8) bool {
    if (!std.mem.endsWith(u8, basename, ".c")) return false;
    if (set.prefix.len != 0 and !std.mem.startsWith(u8, basename, set.prefix)) return false;
    return !isExcluded(set, basename);
}

fn collectVendored(b: *std.Build, set: VendoredSet, out: *std.ArrayList(Unit)) void {
    var dir = pkg_path.openDir(b, set.dir) orelse return;
    defer dir.close(b.graph.io);

    const first = out.items.len;
    var it = dir.iterate();
    while (it.next(b.graph.io) catch |err| {
        std.debug.panic("ra8: cannot walk '{s}': {s}", .{ set.dir, @errorName(err) });
    }) |entry| {
        if (entry.kind != .file) continue;
        if (!vendoredSelects(set, entry.name)) continue;
        out.append(b.allocator, .{
            .path = b.fmt("{s}/{s}", .{ set.dir, b.dupe(entry.name) }),
            .suppressions = set.suppressions,
        }) catch @panic("OOM");
    }
    std.mem.sort(Unit, out.items[first..], {}, lessThanPath);
}

/// Every translation unit of the NS image, in CMake's own order: the app's own
/// sources from `add_executable`, then each vendored set as `target_sources`
/// appends it, then the named first-party recompiles.
pub fn units(b: *std.Build, app_dir: []const u8, image: NsImage) []const Unit {
    var out: std.ArrayList(Unit) = .empty;
    for (image.app_sources) |source| {
        out.append(b.allocator, .{ .path = b.pathJoin(&.{ app_dir, source }) }) catch @panic("OOM");
    }
    // The RoT header is a Zig object now (RA8FW-639): `add` links it right
    // after these, where CMake's `add_executable` names it.
    for (image.vendored) |set| collectVendored(b, set, &out);
    for (image.vendored_units) |u| out.append(b.allocator, u) catch @panic("OOM");
    for (image.private_sources) |source| out.append(b.allocator, .{ .path = source }) catch @panic("OOM");
    return out.items;
}

fn lessThanString(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.lessThan(u8, a, b);
}

/// The `-D` flags this image's TUs really carry: the toolchain's
/// directory-scope defines, the target's own PRIVATE ones, and the middleware's
/// PUBLIC ones, deduplicated and SORTED.
///
/// Sorted because CMake's generator keeps a target's compile definitions in a
/// set, so it emits them in lexicographic order rather than declaration order.
/// Measured, not assumed: this target declares `RA8_TRUSTZONE_ENABLE`
/// `RA8_PERIPH_NS_ALIAS` `RA8_USB_POLLED_ONLY` in that order and the real
/// command line carries `-DRA8_PERIPH_NS_ALIAS -DRA8_TRUSTZONE_ENABLE
/// -DRA8_USB_POLLED_ONLY`. A graph that emitted declaration order would write
/// compile-database rows no consumer could diff against a real configure.
pub fn defines(
    allocator: std.mem.Allocator,
    image: NsImage,
    mw: middleware_mod.Middleware,
    global_defines: []const []const u8,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    out.appendSlice(allocator, global_defines) catch @panic("OOM");
    out.appendSlice(allocator, image.defines) catch @panic("OOM");
    out.appendSlice(allocator, mw.public_defines) catch @panic("OOM");
    std.mem.sort([]const u8, out.items, {}, lessThanString);

    var deduped: std.ArrayList([]const u8) = .empty;
    for (out.items) |define| {
        if (deduped.items.len != 0 and std.mem.eql(u8, deduped.items[deduped.items.len - 1], define)) continue;
        deduped.append(allocator, define) catch @panic("OOM");
    }
    return deduped.items;
}

/// The `-I` path in compiler order: the app's own directories, the
/// repo-relative ones the target names, then the middleware's PUBLIC ones,
/// which CMake appends last because they arrive through the link interface.
pub fn includeDirs(
    b: *std.Build,
    app_dir: []const u8,
    image: NsImage,
    mw: middleware_mod.Middleware,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    // First: ra8_add_ns_image.cmake:165 makes this call before it forwards the
    // caller's own INCLUDES.
    out.append(b.allocator, rot_header_include_dir) catch @panic("OOM");
    for (image.app_include_dirs) |dir_path| {
        out.append(b.allocator, b.pathJoin(&.{ app_dir, dir_path })) catch @panic("OOM");
    }
    out.appendSlice(b.allocator, image.include_dirs) catch @panic("OOM");
    out.appendSlice(b.allocator, mw.public_include_dirs) catch @panic("OOM");
    return out.items;
}

/// The `-isystem` path, after every `-I`: the target's own vendored headers
/// first, the middleware's PUBLIC SYSTEM ones last.
pub fn systemIncludeDirs(
    allocator: std.mem.Allocator,
    image: NsImage,
    mw: middleware_mod.Middleware,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    out.appendSlice(allocator, image.system_include_dirs) catch @panic("OOM");
    out.appendSlice(allocator, mw.public_system_include_dirs) catch @panic("OOM");
    return out.items;
}

/// The flag list one unit is given, in the order the compiler sees it: the
/// global C flags, this target's dialect options, the first-party warning
/// profile at this image's frame budget, then whatever suppressions the unit's
/// own vendored set carries.
pub fn compileFlagsForImage(
    allocator: std.mem.Allocator,
    global_flags: []const []const u8,
    warning_flags: []const []const u8,
    image: NsImage,
    unit: Unit,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    out.appendSlice(allocator, global_flags) catch @panic("OOM");
    out.appendSlice(allocator, &target_dialect_flags) catch @panic("OOM");
    out.appendSlice(allocator, warning_flags) catch @panic("OOM");
    out.appendSlice(allocator, image.compile_options) catch @panic("OOM");
    out.appendSlice(allocator, unit.suppressions) catch @panic("OOM");
    return out.items;
}

pub fn compileFlags(
    allocator: std.mem.Allocator,
    global_flags: []const []const u8,
    warning_flags: []const []const u8,
    unit: Unit,
) []const []const u8 {
    return compileFlagsForImage(allocator, global_flags, warning_flags, .{
        .name = "",
        .app_sources = &.{},
        .private_sources = &.{},
        .vendored = &.{},
        .defines = &.{},
        .app_include_dirs = &.{},
        .include_dirs = &.{},
        .system_include_dirs = &.{},
        .uses = "",
        .link_flags = &.{},
    }, unit);
}

/// Everything the NS link and its post-build need that the graph owns
/// elsewhere: the cross tools, the app it belongs to, the middleware archive
/// it links, and the Secure half's ELF and import library.
pub const Context = struct {
    gcc: []const u8,
    objcopy: []const u8,
    size: []const u8,
    app_name: []const u8,
    app_dir: []const u8,
    image: NsImage,
    middleware: middleware_mod.Middleware,
    /// The three link inputs only the `arm` step has. They are optional
    /// because `zig build compile-db` builds the same Context to describe this
    /// image's compile commands, and a database row has no link.
    middleware_archive: ?std.Build.LazyPath = null,

    /// ra8_core's archive, which follows the kernel's on the link line.
    /// cmake/threadx_ns.cmake:93 links it onto threadx_ns as INTERFACE rather
    /// than PRIVATE, because an archive is not linked into a static library,
    /// it is linked into the image that consumes one. Every consumer already
    /// names threadx_ns, so propagating it puts ra8_core immediately AFTER the
    /// kernel, which is the order ld needs: the undefined memcpy comes out of
    /// libthreadx_ns.a and is satisfied by an archive that follows it.
    core_archive: ?std.Build.LazyPath = null,
    /// ra8_arch's archive, linked alongside ra8_core.
    arch_archive: ?std.Build.LazyPath = null,
    /// One archive per `NsImage.zig_libraries` entry, same order. They sit
    /// between the kernel and ra8_core on the link line, as the app's
    /// CMakeLists orders its calls, because they reference ra8_core (the
    /// logger, the freestanding mem* shims) and ld reads archives once.
    library_archives: []const std.Build.LazyPath = &.{},
    /// The import library the Secure link emitted (`--out-implib`). An input
    /// of this link, which is why the Secure link declares it as an output
    /// rather than writing it somewhere by convention.
    implib: ?std.Build.LazyPath = null,
    /// The Secure ELF, needed by the hex merge rather than by the link.
    secure_elf: ?std.Build.LazyPath = null,
    /// The defines cmake/toolchain-ra8d2.cmake adds at DIRECTORY scope, which
    /// reach this raw target as surely as they reach an ra8_add_app() one.
    global_defines: []const []const u8 = &.{},
    global_compile_flags: []const []const u8,
    warning_flags: []const []const u8,
    global_link_flags: []const []const u8,
    /// The repo's own ihex merger, the host tool CMake's POST_BUILD runs
    /// (`ra8_add_ns_image.cmake:203-211`). Optional for the same reason as the
    /// archives: a compile database has no merge.
    merge_tool: ?*std.Build.Step.Compile = null,
    /// The Arm target and optimize mode the RoT header's Zig object is built
    /// with. Optional for the compile database, which has no Zig rows.
    zig_target: ?std.Build.ResolvedTarget = null,
    zig_optimize: std.lang.OptimizeMode = .ReleaseSmall,
    zigcc: ?zigcc_toolchain.Config = null,
};

fn zigAppObject(b: *std.Build, ctx: Context, rel_path: []const u8) std.Build.LazyPath {
    const target = ctx.zig_target orelse @panic("ra8: the NS link needs the Arm Zig target");
    const module = b.createModule(.{
        .root_source_file = b.path(rel_path),
        .target = target,
        .optimize = ctx.zig_optimize,
        .unwind_tables = .none,
    });
    const stem = std.fs.path.stem(std.fs.path.basename(rel_path));
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ ctx.image.name, stem }),
        .root_module = module,
    });
    return object.getEmittedBin();
}

/// The `.ns_rot_header` record as a Zig object, built the way CMake's
/// `ra8_ns_rot_header_object()` builds it.
fn rotHeaderObject(b: *std.Build, ctx: Context) std.Build.LazyPath {
    const target = ctx.zig_target orelse @panic("ra8: the NS link needs the Arm Zig target");
    const shim = b.addWriteFiles().add("ns_rot_header_shim.zig",
        \\comptime {
        \\    _ = @import("ns_rot_header");
        \\}
        \\
    );
    const module = b.createModule(.{
        .root_source_file = shim,
        .target = target,
        .optimize = ctx.zig_optimize,
        .unwind_tables = .none,
        .imports = &.{.{
            .name = "ns_rot_header",
            .module = b.dependency("ra8_tz_secure_boot", .{}).module("ns_rot_header"),
        }},
    });
    const object = b.addObject(.{
        .name = b.fmt("{s}_rot_header", .{ctx.image.name}),
        .root_module = module,
    });
    return object.getEmittedBin();
}

/// `tools/merge_ihex` built for the machine running the build. The merge_ihex port moved the
/// merger from `scripts/gen/merge_ihex.py` into that Zig tool, and CMake runs
/// it as `$<TARGET_FILE:ra8_zig::merge_ihex> <secure.hex> <ns.hex> <out.hex>`.
/// Built from source here rather than through a package dependency: the tool
/// has no build options and imports only its own files.
pub fn mergeTool(b: *std.Build) *std.Build.Step.Compile {
    return b.addExecutable(.{
        .name = "merge_ihex",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/merge_ihex/src/main.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
}

fn objcopyTo(
    b: *std.Build,
    ctx: Context,
    format: []const u8,
    remove_sections: []const []const u8,
    elf: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    return zigcc_toolchain.objcopyTo(b, ctx.zigcc, ctx.objcopy, format, remove_sections, elf, output_name);
}

/// The script this image links with: the app's own override when it names one,
/// otherwise the board template configured for its layout.
pub fn linkerScript(b: *std.Build, app_dir: []const u8, image: NsImage) std.Build.LazyPath {
    if (image.linker_script) |named| {
        return b.path(b.pathJoin(&.{ app_dir, named }));
    }
    const layout: ns_linker_script.Layout = if (image.xip) .xip else .sram_run;
    return ns_linker_script.path(b, image.name, layout);
}

/// Compile, link and merge the Non-Secure image, and install what CMake's own
/// build writes: the NS ELF, bin and map, the two intermediate hex files, and
/// the merged hex that overwrites the app's.
pub fn add(b: *std.Build, arm_step: *std.Build.Step, ctx: Context) void {
    const image = ctx.image;
    const include_dirs = includeDirs(b, ctx.app_dir, image, ctx.middleware);
    const system_dirs = systemIncludeDirs(b.allocator, image, ctx.middleware);
    const define_flags = defines(b.allocator, image, ctx.middleware, ctx.global_defines);

    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    for (units(b, ctx.app_dir, image)) |unit| {
        if (std.mem.endsWith(u8, unit.path, ".zig")) {
            objects.append(b.allocator, zigAppObject(b, ctx, unit.path)) catch @panic("OOM");
            continue;
        }
        const is_asm = zigcc_toolchain.isAsmSource(unit.path);
        const compile = zigcc_toolchain.startCompile(b, ctx.zigcc, ctx.gcc, .cortex_m85, false, is_asm);
        zigcc_toolchain.addCompileArgs(b, compile, ctx.zigcc, is_asm, false, define_flags);
        zigcc_toolchain.addCompileArgs(b, compile, ctx.zigcc, is_asm, false, compileFlagsForImage(b.allocator, ctx.global_compile_flags, ctx.warning_flags, image, unit));
        for (include_dirs) |dir_path| compile.addPrefixedDirectoryArg("-I", pkg_path.lazy(b, dir_path));
        for (system_dirs) |dir_path| {
            compile.addArg("-isystem");
            compile.addDirectoryArg(pkg_path.lazy(b, dir_path));
        }
        compile.addArg("-c");
        compile.addFileArg(pkg_path.lazy(b, unit.path));
        compile.addArg("-o");
        const object_name = b.fmt("{s}.o", .{std.fs.path.basename(unit.path)});
        objects.append(b.allocator, compile.addOutputFileArg(object_name)) catch @panic("OOM");
    }
    objects.insert(b.allocator, image.app_sources.len, rotHeaderObject(b, ctx)) catch @panic("OOM");
    for (image.zig_sources) |source| {
        const zig_target = ctx.zig_target orelse @panic("ra8: the NS link needs the Arm Zig target");
        objects.append(b.allocator, app_zig_source.build(
            b,
            image.name,
            source,
            zig_target,
            ctx.zig_optimize,
            ctx.gcc,
            include_dirs,
            ctx.middleware.public_system_include_dirs,
            system_dirs,
            define_flags,
        )) catch @panic("OOM");
    }
    if (image.baked_font) {
        const baked_c = app_local.addLiterataLatin1C(b);
        const compile = b.addSystemCommand(&.{ctx.gcc});
        compile.addArgs(define_flags);
        compile.addArgs(compileFlagsForImage(b.allocator, ctx.global_compile_flags, ctx.warning_flags, image, .{ .path = "ra8_font_literata_latin1.c" }));
        for (include_dirs) |dir_path| compile.addPrefixedDirectoryArg("-I", pkg_path.lazy(b, dir_path));
        for (system_dirs) |dir_path| {
            compile.addArg("-isystem");
            compile.addDirectoryArg(pkg_path.lazy(b, dir_path));
        }
        compile.addArg("-c");
        compile.addFileArg(baked_c);
        compile.addArg("-o");
        objects.append(b.allocator, compile.addOutputFileArg("ra8_font_literata_latin1.c.o")) catch @panic("OOM");
    }

    const link = zigcc_toolchain.startLink(b, ctx.zigcc, ctx.gcc);
    zigcc_toolchain.addLinkArgs(link, ctx.zigcc, ctx.global_link_flags);
    zigcc_toolchain.addLinkArgs(link, ctx.zigcc, image.link_flags);
    link.addPrefixedFileArg("-T", linkerScript(b, ctx.app_dir, image));
    const map = link.addPrefixedOutputFileArg(zigcc_toolchain.mapPrefix(ctx.zigcc), b.fmt("{s}.map", .{image.name}));
    // The import library sits here, as a positional input between the map and
    // the middleware's --undefined options: CMake carries it in LINK_FLAGS,
    // not in LINK_LIBRARIES.
    if (ctx.implib) |imp| link.addFileArg(imp);
    if (image.uses.len != 0) zigcc_toolchain.addLinkArgs(link, ctx.zigcc, middleware_mod.appLinkOptions(b.allocator, &.{ctx.middleware}));
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{image.name}));
    for (objects.items) |object| link.addFileArg(object);
    // The archives last and NO -lgcc: this target names threadx_ns as its only
    // link library, and ra8_core rides in behind it as that library's
    // INTERFACE dependency. Between them they are the whole of this image's
    // libc. Until the port the freestanding primitives were three ra8_core C
    // files compiled into the kernel archive itself; they are Zig now and
    // cmake/threadx_ns.cmake stopped naming them in the same change.
    zigcc_toolchain.addLinkArgs(link, ctx.zigcc, &.{"-Wl,--start-group"});
    if (ctx.middleware_archive) |mw_arc| link.addFileArg(mw_arc);
    const expected_libs = if (image.zig_archives.len != 0) image.zig_archives.len else image.zig_libraries.len;
    if (ctx.library_archives.len != expected_libs) {
        @panic("ra8: the NS link needs one archive per zig_libraries/zig_archives entry");
    }
    if (image.zig_libraries_ns_alias.len > 0 and image.zig_libraries_ns_alias.len != image.zig_libraries.len) {
        @panic("ra8: the ns-alias marker needs one flag per zig_libraries entry");
    }
    for (ctx.library_archives) |archive| link.addFileArg(archive);
    link.addFileArg(ctx.core_archive orelse @panic("ra8: the NS link needs ra8_core's archive"));
    if (ctx.arch_archive) |arch| link.addFileArg(arch);
    zigcc_toolchain.addLinkArgs(link, ctx.zigcc, &.{"-Wl,--end-group"});
    zigcc_toolchain.addRuntimeLib(link, ctx.zigcc, .cortex_m85);
    zigcc_toolchain.addLinkArgs(link, ctx.zigcc, image.link_libs);
    const elf = zigcc_toolchain.finalizeElf(b, ctx.zigcc, raw_elf, b.fmt("{s}.elf", .{image.name}));

    const bin = objcopyTo(b, ctx, "binary", &.{}, elf, b.fmt("{s}.bin", .{image.name}));
    const ns_hex = objcopyTo(b, ctx, "ihex", &.{}, elf, b.fmt("{s}.hex", .{image.name}));
    const base_installs = [_]struct { path: std.Build.LazyPath, name: []const u8 }{
        .{ .path = elf, .name = b.fmt("{s}.elf", .{image.name}) },
        .{ .path = bin, .name = b.fmt("{s}.bin", .{image.name}) },
        .{ .path = map, .name = b.fmt("{s}.map", .{image.name}) },
        .{ .path = ns_hex, .name = b.fmt("{s}.hex", .{image.name}) },
    };
    for (base_installs) |entry| {
        arm_step.dependOn(&b.addInstallFileWithDir(entry.path, .{ .custom = "arm" }, entry.name).step);
    }
    if (!image.skip_hex_merge) {
        const secure_hex = objcopyTo(
            b,
            ctx,
            "ihex",
            &.{"--remove-section=.option_setting*"},
            ctx.secure_elf orelse @panic("ra8: the hex merge needs the secure ELF"),
            b.fmt("{s}_secure.hex", .{ctx.app_name}),
        );
        const merge = b.addRunArtifact(ctx.merge_tool orelse @panic("ra8: the hex merge needs the merge_ihex tool"));
        merge.addFileArg(secure_hex);
        merge.addFileArg(ns_hex);
        const merged = merge.addOutputFileArg(b.fmt("{s}.hex", .{ctx.app_name}));
        arm_step.dependOn(&b.addInstallFileWithDir(secure_hex, .{ .custom = "arm" }, b.fmt("{s}_secure.hex", .{ctx.app_name})).step);
        arm_step.dependOn(&b.addInstallFileWithDir(merged, .{ .custom = "arm" }, b.fmt("{s}.hex", .{ctx.app_name})).step);
    }

    zigcc_toolchain.reportSize(b, ctx.zigcc, ctx.size, arm_step, elf);
}

/// The NS image's rows for `zig build compile-db`. Their own rows, not a
/// repeat of the app's: a different define set, a different include path, a
/// warning profile that arrives from a different call, and per-set
/// suppressions the Secure half does not have.
pub fn appendCompileDbEntries(
    b: *std.Build,
    comptime Entry: type,
    out: *std.ArrayList(Entry),
    ctx: Context,
) void {
    const image = ctx.image;
    const include_dirs = includeDirs(b, ctx.app_dir, image, ctx.middleware);
    const system_dirs = systemIncludeDirs(b.allocator, image, ctx.middleware);
    const define_flags = defines(b.allocator, image, ctx.middleware, ctx.global_defines);
    for (units(b, ctx.app_dir, image)) |unit| {
        if (std.mem.endsWith(u8, unit.path, ".zig")) continue;
        var flags: std.ArrayList([]const u8) = .empty;
        flags.appendSlice(b.allocator, define_flags) catch @panic("OOM");
        flags.appendSlice(b.allocator, compileFlags(b.allocator, ctx.global_compile_flags, ctx.warning_flags, unit)) catch @panic("OOM");
        out.append(b.allocator, .{
            .file = unit.path,
            .driver = ctx.gcc,
            .flags = flags.items,
            .include_dirs = include_dirs,
            .system_include_dirs = system_dirs,
            .object = b.fmt("arm/{s}/{s}.o", .{ image.name, std.fs.path.basename(unit.path) }),
        }) catch @panic("OOM");
    }
}

pub fn resolveArchives(
    b: *std.Build,
    image: NsImage,
    arm_target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) []const std.Build.LazyPath {
    if (image.zig_archives.len != 0) {
        const out = b.allocator.alloc(std.Build.LazyPath, image.zig_archives.len) catch @panic("OOM");
        for (image.zig_archives, 0..) |entry, i| {
            const dep = if (entry.periph_ns_alias)
                b.dependency(entry.dep, .{ .target = arm_target, .optimize = optimize, .periph_ns_alias = true })
            else
                b.dependency(entry.dep, .{ .target = arm_target, .optimize = optimize });
            out[i] = dep.artifact(entry.artifact).getEmittedBin();
        }
        return out;
    }
    const out = b.allocator.alloc(std.Build.LazyPath, image.zig_libraries.len) catch @panic("OOM");
    for (image.zig_libraries, 0..) |library, index| {
        const ns_alias = index < image.zig_libraries_ns_alias.len and image.zig_libraries_ns_alias[index];
        const dep = if (ns_alias)
            b.dependency(library, .{ .target = arm_target, .optimize = optimize, .periph_ns_alias = true })
        else
            b.dependency(library, .{ .target = arm_target, .optimize = optimize });
        out[index] = dep.artifact(library).getEmittedBin();
    }
    return out;
}
