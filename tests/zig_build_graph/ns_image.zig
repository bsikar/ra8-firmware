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
//!    as fw_core's archive, and the MSTP gate is Zig in ra8_hal's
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

const std = @import("std");
const workspace = @import("workspace/all.zig");
const lld_toolchain = @import("lld_toolchain.zig");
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
    suppressions: []const []const u8 = &.{},
};

/// The Non-Secure executable of a two-project TrustZone app.
pub const NsImage = struct {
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
    stack_bytes: u32 = 2200,
    /// `XIP`: run the read-only half from OSPI flash instead of copying it to
    /// SRAM2. The one axis `ns_image.ld.in` substitutes on, so it is one bool
    /// here rather than a second script.
    xip: bool = false,
    /// `LINKER`: an app-relative script that OVERRIDES the generated one, for a
    /// layout the board template does not express.
    linker_script: ?[]const u8 = null,
    /// Migrated libraries the target links as per-CPU Zig archives through
    /// `ra8_link_zig_library_for_cpu()`, in the app's call order, fw_core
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
pub const rot_header_include_dir = "libs/ra8_tz_secure_boot/inc";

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

pub fn units(b: *std.Build, app_dir: []const u8, image: NsImage) []const Unit {
    var out: std.ArrayList(Unit) = .empty;
    for (image.app_sources) |source| {
        out.append(b.allocator, .{ .path = b.pathJoin(&.{ app_dir, source }) }) catch @panic("OOM");
    }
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

pub fn includeDirs(
    b: *std.Build,
    app_dir: []const u8,
    image: NsImage,
    mw: middleware_mod.Middleware,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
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

    core_archive: ?std.Build.LazyPath = null,
    /// fw_arch_armv8m's archive, linked alongside fw_core.
    arch_archive: ?std.Build.LazyPath = null,
    library_archives: []const std.Build.LazyPath = &.{},
    /// The import library the Secure link emitted (`--out-implib`). An input
    /// of this link, which is why the Secure link declares it as an output
    /// rather than writing it somewhere by convention.
    implib: ?std.Build.LazyPath = null,
    /// The Secure ELF, needed by the hex merge rather than by the link.
    secure_elf: ?std.Build.LazyPath = null,
    global_defines: []const []const u8 = &.{},
    global_compile_flags: []const []const u8,
    warning_flags: []const []const u8,
    global_link_flags: []const []const u8,
    merge_tool: ?*std.Build.Step.Compile = null,
    /// The Arm target and optimize mode the RoT header's Zig object is built
    /// with. Optional for the compile database, which has no Zig rows.
    zig_target: ?std.Build.ResolvedTarget = null,
    zig_optimize: std.lang.OptimizeMode = .ReleaseSmall,
    zigcc: ?lld_toolchain.Config = null,
};

fn zigAppObject(b: *std.Build, ctx: Context, rel_path: []const u8) std.Build.LazyPath {
    const target = ctx.zig_target orelse @panic("ra8: the NS link needs the Arm Zig target");
    const module = b.createModule(.{
        .root_source_file = b.path(rel_path),
        .target = target,
        .optimize = ctx.zig_optimize,
        .unwind_tables = .none,
    });
    app_zig_source.addAppSiblingImports(b, module, rel_path, target, ctx.zig_optimize);
    module.addImport("fw_rtos", b.createModule(.{
        .root_source_file = pkg_path.lazy(b, "libs/fw_rtos/src/root.zig"),
        .target = target,
        .optimize = ctx.zig_optimize,
        .unwind_tables = .none,
    }));
    const stem = std.fs.path.stem(std.fs.path.basename(rel_path));
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ ctx.image.name, stem }),
        .root_module = module,
    });
    object.link_function_sections = true;
    object.link_data_sections = true;
    return object.getEmittedBin();
}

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
            .module = workspace.dependency(b, "ra8_tz_secure_boot", .{}).module("ns_rot_header"),
        }},
    });
    const object = b.addObject(.{
        .name = b.fmt("{s}_rot_header", .{ctx.image.name}),
        .root_module = module,
    });
    return object.getEmittedBin();
}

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
    return lld_toolchain.objcopyTo(b, ctx.zigcc, ctx.objcopy, format, remove_sections, elf, output_name);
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
        const is_asm = lld_toolchain.isAsmSource(unit.path);
        const compile = lld_toolchain.startCompile(b, ctx.zigcc, ctx.gcc, .cortex_m85, false, is_asm);
        lld_toolchain.addCompileArgs(b, compile, ctx.zigcc, is_asm, false, define_flags);
        lld_toolchain.addCompileArgs(b, compile, ctx.zigcc, is_asm, false, compileFlagsForImage(b.allocator, ctx.global_compile_flags, ctx.warning_flags, image, unit));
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
        const zig_target = ctx.zig_target orelse @panic("ra8: the NS link needs the Arm Zig target");
        objects.append(b.allocator, app_local.addLiterataLatin1Obj(b, zig_target, ctx.zig_optimize)) catch @panic("OOM");
    }

    const link = lld_toolchain.startLink(b, ctx.zigcc, ctx.gcc);
    lld_toolchain.addLinkArgs(link, ctx.zigcc, ctx.global_link_flags);
    lld_toolchain.addLinkArgs(link, ctx.zigcc, image.link_flags);
    link.addPrefixedFileArg("-T", linkerScript(b, ctx.app_dir, image));
    const map = link.addPrefixedOutputFileArg(lld_toolchain.mapPrefix(ctx.zigcc), b.fmt("{s}.map", .{image.name}));
    if (ctx.implib) |imp| link.addFileArg(imp);
    if (image.uses.len != 0) lld_toolchain.addLinkArgs(link, ctx.zigcc, middleware_mod.appLinkOptions(b.allocator, &.{ctx.middleware}));
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{image.name}));
    for (objects.items) |object| link.addFileArg(object);
    lld_toolchain.addLinkArgs(link, ctx.zigcc, &.{"-Wl,--start-group"});
    if (ctx.middleware_archive) |mw_arc| link.addFileArg(mw_arc);
    const expected_libs = if (image.zig_archives.len != 0) image.zig_archives.len else image.zig_libraries.len;
    if (ctx.library_archives.len != expected_libs) {
        @panic("ra8: the NS link needs one archive per zig_libraries/zig_archives entry");
    }
    if (image.zig_libraries_ns_alias.len > 0 and image.zig_libraries_ns_alias.len != image.zig_libraries.len) {
        @panic("ra8: the ns-alias marker needs one flag per zig_libraries entry");
    }
    for (ctx.library_archives) |archive| link.addFileArg(archive);
    link.addFileArg(ctx.core_archive orelse @panic("ra8: the NS link needs fw_core's archive"));
    if (ctx.arch_archive) |arch| link.addFileArg(arch);
    lld_toolchain.addLinkArgs(link, ctx.zigcc, &.{"-Wl,--end-group"});
    lld_toolchain.addRuntimeLib(link, ctx.zigcc, .cortex_m85);
    lld_toolchain.addLinkArgs(link, ctx.zigcc, image.link_libs);
    const elf = lld_toolchain.finalizeElf(b, ctx.zigcc, raw_elf, b.fmt("{s}.elf", .{image.name}));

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

    lld_toolchain.reportSize(b, ctx.zigcc, ctx.size, arm_step, elf);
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
                workspace.dependency(b, entry.dep, .{ .target = arm_target, .optimize = optimize, .periph_ns_alias = true })
            else
                workspace.dependency(b, entry.dep, .{ .target = arm_target, .optimize = optimize });
            out[i] = dep.artifact(entry.artifact).getEmittedBin();
        }
        return out;
    }
    const out = b.allocator.alloc(std.Build.LazyPath, image.zig_libraries.len) catch @panic("OOM");
    for (image.zig_libraries, 0..) |library, index| {
        const ns_alias = index < image.zig_libraries_ns_alias.len and image.zig_libraries_ns_alias[index];
        const dep = if (ns_alias)
            workspace.dependency(b, library, .{ .target = arm_target, .optimize = optimize, .periph_ns_alias = true })
        else
            workspace.dependency(b, library, .{ .target = arm_target, .optimize = optimize });
        out[index] = dep.artifact(library).getEmittedBin();
    }
    return out;
}
