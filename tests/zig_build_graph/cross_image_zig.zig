//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig compilation unit builders for ARM firmware images (`main.zig`, board boot
//! units, TrustZone NSC veneers).

const std = @import("std");
const app_table = @import("app_table.zig");
const cross_sources = @import("cross_sources.zig");
const CrossApp = app_table.CrossApp;

/// The app's Zig main as one relocatable M85 object. Unwind tables off, as
/// in ra8_core's archive: an .ARM.exidx entry names __aeabi_unwind_cpp_pr0,
/// which the app's link does not resolve.
pub fn zigMain(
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
    if (std.mem.endsWith(u8, root, "font_fixture.zig")) {
        module.addAnonymousImport("ahem_ttf", .{ .root_source_file = b.path("tests/fixtures/ahem.ttf") });
    }
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(root) }),
        .root_module = module,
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
    options.addOption([]const []const u8, "modules", nsc_opts.modules);
    module.addOptions("nsc_options", options);
    const object = b.addObject(.{
        .name = b.fmt("{s}_ra8_nsc", .{app.name}),
        .root_module = module,
    });
    return object.getEmittedBin();
}
