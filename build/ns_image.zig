//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-Secure image builder for two-image TrustZone builds (linked against the
//! Secure CMSE import library and merged into `<app>.hex` via `merge_ihex`).

const std = @import("std");
const workspace = @import("workspace/all.zig");
const app_local = @import("app_local.zig");
const app_zig_source = @import("app_zig_source.zig");
const cross_image_zig = @import("cross_image_zig.zig");
const lld_toolchain = @import("lld_toolchain.zig");
const middleware_mod = @import("middleware.zig");
const ns_linker_script = @import("ns_linker_script.zig");

pub const NsImage = struct {
    name: []const u8,
    app_sources: []const []const u8 = &.{},
    zig_sources: []const []const u8 = &.{},
    defines: []const []const u8 = &.{},
    uses: []const u8 = "",
    link_flags: []const []const u8 = &.{},
    link_libs: []const []const u8 = &.{"-lgcc"},
    zig_libraries: []const []const u8 = &.{},
    zig_libraries_ns_alias: []const bool = &.{},
    zig_archives: []const app_local.ZigArchive = &.{},
    linker_script: ?[]const u8 = null,
    xip: bool = false,
    skip_hex_merge: bool = false,
};

pub const Context = struct {
    gcc: []const u8,
    objcopy: []const u8,
    size: []const u8,
    app_name: []const u8,
    app_dir: []const u8,
    image: NsImage,
    middleware: middleware_mod.Middleware,
    middleware_archive: ?std.Build.LazyPath = null,
    core_archive: ?std.Build.LazyPath = null,
    arch_archive: ?std.Build.LazyPath = null,
    library_archives: []const std.Build.LazyPath = &.{},
    implib: ?std.Build.LazyPath = null,
    secure_elf: ?std.Build.LazyPath = null,
    global_defines: []const []const u8 = &.{},
    global_link_flags: []const []const u8,
    merge_tool: ?*std.Build.Step.Compile = null,
    zig_target: ?std.Build.ResolvedTarget = null,
    zig_optimize: std.lang.OptimizeMode = .ReleaseSmall,
    zigcc: ?lld_toolchain.Config = null,
};

pub fn defines(
    allocator: std.mem.Allocator,
    image: NsImage,
    mw: middleware_mod.Middleware,
    global_defines: []const []const u8,
) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (global_defines) |d| appendUnique(allocator, &out, d);
    for (image.defines) |d| appendUnique(allocator, &out, d);
    if (image.uses.len != 0) {
        for (mw.public_defines) |d| appendUnique(allocator, &out, d);
    }
    std.mem.sort([]const u8, out.items, {}, lessThanString);
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

fn appendUnique(allocator: std.mem.Allocator, out: *std.ArrayList([]const u8), item: []const u8) void {
    for (out.items) |existing| if (std.mem.eql(u8, existing, item)) return;
    out.append(allocator, item) catch @panic("OOM");
}

fn lessThanString(_: void, a: []const u8, b: []const u8) bool {
    return std.mem.order(u8, a, b) == .lt;
}

fn hasDefineFlag(flags: []const []const u8, name: []const u8) bool {
    for (flags) |flag| {
        if (!std.mem.startsWith(u8, flag, "-D")) continue;
        const body = flag[2..];
        const eq = std.mem.indexOfScalar(u8, body, '=');
        const key = if (eq) |i| body[0..i] else body;
        if (std.mem.eql(u8, key, name)) return true;
    }
    return false;
}

fn zigAppObject(b: *std.Build, ctx: Context, rel_path: []const u8, define_flags: []const []const u8) std.Build.LazyPath {
    const target = ctx.zig_target orelse @panic("ra8: the NS link needs the Arm Zig target");
    const module = b.createModule(.{
        .root_source_file = b.path(rel_path),
        .target = target,
        .optimize = ctx.zig_optimize,
        .unwind_tables = .none,
    });
    const polled_only = hasDefineFlag(define_flags, "RA8_USB_POLLED_ONLY");
    const ns_alias = hasDefineFlag(define_flags, "RA8_PERIPH_NS_ALIAS");
    const log_info = hasDefineFlag(define_flags, "RA8_LOG_INFO");
    const dep_args: workspace.Options = .{ .target = target, .optimize = ctx.zig_optimize };
    const ns_dep_args: workspace.Options = .{
        .target = target,
        .optimize = ctx.zig_optimize,
        .periph_ns_alias = if (ns_alias) true else null,
    };
    const core_dep = workspace.dependency(b, "fw_core", dep_args);
    const arch_dep = workspace.dependency(b, "fw_arch_armv8m", dep_args);
    const rtos_dep = workspace.dependency(b, "fw_rtos", dep_args);
    const hal_dep = workspace.dependency(b, "ra8_hal", ns_dep_args);
    const usb_pal_dep = workspace.dependency(b, "ra8_usb_pal", ns_dep_args);
    const usb_dep = workspace.dependency(b, "ra8_usb_core", ns_dep_args);
    module.addImport("fw_core", core_dep.module("fw_core"));
    module.addImport("fw_arch_armv8m", arch_dep.module("fw_arch_armv8m"));
    module.addImport("fw_rtos", rtos_dep.module("fw_rtos"));
    module.addImport("rtos_runtime", rtos_dep.module("rtos_runtime"));
    module.addImport("ra8_hal", hal_dep.module("ra8_hal"));
    module.addImport("ra8_regs", hal_dep.module("ra8_regs"));
    module.addImport("ra8_usb_pal", usb_pal_dep.module("ra8_usb_pal"));
    module.addImport("ra8_usb_core", usb_dep.module("ra8_usb_core"));
    module.addImport("usb_types", usb_dep.module("usb_types"));
    module.addImport("ra8_usb_core_runtime", usb_dep.module("ra8_usb_core_runtime"));
    if (polled_only or ns_alias or log_info) {
        const dcd_opts = b.addOptions();
        dcd_opts.addOption([]const u8, "pkg_id", "ns_ux_dcd");
        dcd_opts.addOption(bool, "polled_only", polled_only);
        dcd_opts.addOption(bool, "ns_alias", ns_alias);
        dcd_opts.addOption(bool, "log_info", log_info);
        const dcd_mod = b.createModule(.{
            .root_source_file = b.path("libs/drivers/ra8_usb_core/src/ux_dcd_ra8_usb.zig"),
            .target = target,
            .optimize = ctx.zig_optimize,
            .unwind_tables = .none,
            .imports = &.{
                .{ .name = "fw_core", .module = core_dep.module("fw_core") },
                .{ .name = "fw_rtos", .module = rtos_dep.module("fw_rtos") },
                .{ .name = "ra8_hal", .module = hal_dep.module("ra8_hal") },
                .{ .name = "ra8_regs", .module = hal_dep.module("ra8_regs") },
                .{ .name = "ra8_usb_pal", .module = usb_pal_dep.module("ra8_usb_pal") },
                .{ .name = "usb_types", .module = usb_dep.module("usb_types") },
                .{ .name = "ra8_usb_core_runtime", .module = usb_dep.module("ra8_usb_core_runtime") },
                .{ .name = "usb_dcd_options", .module = dcd_opts.createModule() },
            },
        });
        module.addImport("ux_dcd_ra8_usb", dcd_mod);
    } else {
        module.addImport("ux_dcd_ra8_usb", usb_dep.module("ux_dcd_ra8_usb"));
    }
    // Fold freestanding compiler-rt builtins (and rtos_runtime when the NS image uses ThreadX/fw_rtos).
    const uses_rtos = std.mem.indexOf(u8, ctx.image.uses, "fw_rtos") != null;
    const wrapper_src = b.addWriteFiles().add(
        b.fmt("{s}_ns_entry.zig", .{ctx.image.name}),
        if (uses_rtos)
            \\const ns_app = @import("ns_app");
            \\const freestanding = @import("freestanding");
            \\const rtos_rt = @import("rtos_runtime");
            \\comptime {
            \\    _ = ns_app;
            \\    _ = freestanding;
            \\    _ = rtos_rt;
            \\}
            \\
        else
            \\const ns_app = @import("ns_app");
            \\const freestanding = @import("freestanding");
            \\comptime {
            \\    _ = ns_app;
            \\    _ = freestanding;
            \\}
            \\
        ,
    );
    const wrap_mod = b.createModule(.{
        .root_source_file = wrapper_src,
        .target = target,
        .optimize = ctx.zig_optimize,
        .unwind_tables = .none,
        .imports = &.{
            .{ .name = "ns_app", .module = module },
            .{ .name = "freestanding", .module = core_dep.module("freestanding") },
        },
    });
    if (uses_rtos) wrap_mod.addImport("rtos_runtime", rtos_dep.module("rtos_runtime"));
    const stem = std.fs.path.stem(std.fs.path.basename(rel_path));
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ ctx.image.name, stem }),
        .root_module = wrap_mod,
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
    return b.addObject(.{
        .name = b.fmt("{s}_rot_header", .{ctx.image.name}),
        .root_module = module,
    }).getEmittedBin();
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

pub fn linkerScript(b: *std.Build, app_dir: []const u8, image: NsImage) std.Build.LazyPath {
    if (image.linker_script) |named| return b.path(b.pathJoin(&.{ app_dir, named }));
    return ns_linker_script.path(b, image.name, if (image.xip) .xip else .sram_run);
}

pub fn add(b: *std.Build, arm_step: *std.Build.Step, ctx: Context) void {
    const image = ctx.image;
    const define_flags = defines(b.allocator, image, ctx.middleware, ctx.global_defines);
    const zig_target = ctx.zig_target orelse @panic("ra8: the NS link needs the Arm Zig target");

    var objects: std.ArrayList(std.Build.LazyPath) = .empty;
    for (image.app_sources) |rel| {
        const full = b.pathJoin(&.{ ctx.app_dir, rel });
        objects.append(b.allocator, zigAppObject(b, ctx, full, define_flags)) catch @panic("OOM");
    }
    objects.append(b.allocator, rotHeaderObject(b, ctx)) catch @panic("OOM");
    for (image.zig_sources) |source| {
        objects.append(b.allocator, app_zig_source.build(
            b,
            image.name,
            source,
            zig_target,
            ctx.zig_optimize,
            define_flags,
        )) catch @panic("OOM");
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

    lld_toolchain.addRuntimeLib(link, ctx.zigcc, .cortex_m85);
    lld_toolchain.addLinkArgs(link, ctx.zigcc, image.link_libs);
    const elf = lld_toolchain.finalizeElf(b, ctx.zigcc, raw_elf, b.fmt("{s}.elf", .{image.name}));

    const bin = lld_toolchain.objcopyTo(b, ctx.zigcc, ctx.objcopy, "binary", &.{}, elf, b.fmt("{s}.bin", .{image.name}));
    const ns_hex = lld_toolchain.objcopyTo(b, ctx.zigcc, ctx.objcopy, "ihex", &.{}, elf, b.fmt("{s}.hex", .{image.name}));
    inline for (.{ .{ elf, "elf" }, .{ bin, "bin" }, .{ map, "map" }, .{ ns_hex, "hex" } }) |entry| {
        arm_step.dependOn(&b.addInstallFileWithDir(entry[0], .{ .custom = "arm" }, b.fmt("{s}.{s}", .{ image.name, entry[1] })).step);
    }
    if (!image.skip_hex_merge) {
        const secure_hex = lld_toolchain.objcopyTo(
            b,
            ctx.zigcc,
            ctx.objcopy,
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

pub fn resolveArchives(
    b: *std.Build,
    image: NsImage,
    arm_target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) []const std.Build.LazyPath {
    if (image.zig_archives.len != 0) {
        const out = b.allocator.alloc(std.Build.LazyPath, image.zig_archives.len) catch @panic("OOM");
        for (image.zig_archives, 0..) |entry, i| {
            const dep = workspace.dependency(b, entry.dep, .{
                .target = arm_target,
                .optimize = optimize,
                .periph_ns_alias = if (entry.periph_ns_alias) true else null,
            });
            out[i] = dep.artifact(entry.artifact).getEmittedBin();
        }
        return out;
    }
    const out = b.allocator.alloc(std.Build.LazyPath, image.zig_libraries.len) catch @panic("OOM");
    for (image.zig_libraries, 0..) |library, index| {
        const ns_alias = index < image.zig_libraries_ns_alias.len and image.zig_libraries_ns_alias[index];
        const dep = workspace.dependency(b, library, .{
            .target = arm_target,
            .optimize = optimize,
            .periph_ns_alias = if (ns_alias) true else null,
        });
        out[index] = dep.artifact(library).getEmittedBin();
    }
    return out;
}
