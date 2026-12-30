//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig app discovery, boot-unit resolution, NSC option selection, and
//! library-alias rules for Cortex-M cross-builds.

const std = @import("std");
const arm_flags = @import("arm_flags.zig");
const device = @import("device.zig");
const src_tree = @import("src_tree.zig");
const app_manifest = @import("app_manifest.zig");

pub const app_table = @import("app_table.zig");
pub const CrossApp = app_table.CrossApp;
pub const cross_apps = app_table.cross_apps;

pub fn allCrossApps(b: *std.Build) []const CrossApp {
    return app_manifest.mergeWithTable(b.allocator, &app_table.cross_apps, app_manifest.discover(b));
}

pub const LibraryAlias = struct {
    name: []const u8,
    superseded_by: []const []const u8,
    zig_archive: ?[]const u8,
};

pub const library_aliases = [_]LibraryAlias{
    .{
        .name = "ra8_io_bus",
        .superseded_by = &.{"ra8_io"},
        .zig_archive = "ra8_io",
    },
};

pub const zig_target_query = arm_flags.hardFloatQuery(&std.Target.arm.cpu.cortex_m85, null);
pub fn zigTargetQueryForBoard(board: []const u8) std.Target.Query {
    return device.zigTargetQuery(board);
}
pub const soc_boot_dir = "libs/hal/ra8_hal/src/boot";

pub const BootOptions = struct {
    trust_zone: bool = false,
    cache_mpu: bool = false,
    mpu_via_hal: bool = false,
    cache_via_hal: bool = false,
    cgc_before_tz: bool = false,
    ns_xip: bool = false,
    is_ra8p1: bool = false,
};

pub fn bootOptions(app: CrossApp) BootOptions {
    return .{
        .trust_zone = app.trust_zone,
        .cache_mpu = app.cache_mpu,
        .mpu_via_hal = app.mpu_via_hal,
        .cache_via_hal = app.cache_via_hal,
        .cgc_before_tz = app.cgc_before_tz,
        .ns_xip = app.ns_xip,
        .is_ra8p1 = std.mem.eql(u8, app.board, "libs/boards/ra8_board_ra8p1"),
    };
}

pub const NscOptions = struct {
    trust_zone: bool = false,
    app_uart_log: bool = false,
    has_ek_ra8d2_panel: bool = true,
    full_nsc_surface: bool = false,
    modules: []const []const u8 = &all_nsc_modules,
};

pub const all_nsc_modules = [_][]const u8{
    "cgc",       "comms", "drw", "dualcore", "eth",   "io",
    "key_vault", "log",   "lpm", "ota",      "panel", "periph_init",
    "wdt",       "xspi",
};

fn nscModuleName(src_name: []const u8) []const u8 {
    var name = src_name;
    if (std.mem.startsWith(u8, name, "ra8_nsc_")) name = name["ra8_nsc_".len..];
    if (std.mem.endsWith(u8, name, ".zig")) name = name[0 .. name.len - 4] else if (std.mem.endsWith(u8, name, ".c")) name = name[0 .. name.len - 2];
    return name;
}

pub fn nscOptionsForApp(allocator: std.mem.Allocator, app: CrossApp) ?NscOptions {
    return nscOptionsForAppWithFullSurface(allocator, app, false);
}

pub fn nscOptionsForAppWithFullSurface(
    allocator: std.mem.Allocator,
    app: CrossApp,
    full_nsc_surface: bool,
) ?NscOptions {
    if (app.no_nsc) return null;
    var uart_log = false;
    for (app.local.defines) |d| {
        if (std.mem.eql(u8, d, "-DRA8_APP_UART_LOG")) {
            uart_log = true;
            break;
        }
    }
    const use_all_modules = full_nsc_surface or app.nsc_srcs.len == 0;
    const modules: []const []const u8 = if (use_all_modules)
        &all_nsc_modules
    else blk: {
        const list = allocator.alloc([]const u8, app.nsc_srcs.len) catch @panic("OOM");
        for (app.nsc_srcs, 0..) |name, i| list[i] = nscModuleName(name);
        break :blk list;
    };
    return .{
        .trust_zone = app.trust_zone,
        .app_uart_log = uart_log,
        .has_ek_ra8d2_panel = std.mem.eql(u8, app.board, "libs/boards/ra8_board_ek_ra8d2"),
        .full_nsc_surface = full_nsc_surface,
        .modules = modules,
    };
}

const boot_unit_stems = [_][]const u8{
    "vector_table",
    "system_init",
    "secure_exception",
    "nmi_exception",
    "trustzone_init",
};

fn trimBootExt(boot: []const u8) []const u8 {
    if (std.mem.endsWith(u8, boot, ".zig")) return boot[0 .. boot.len - 4];
    if (std.mem.endsWith(u8, boot, ".c")) return boot[0 .. boot.len - 2];
    return boot;
}

pub fn appBootZigPath(allocator: std.mem.Allocator, app: CrossApp, boot: []const u8) []const u8 {
    return std.fmt.allocPrint(allocator, "{s}/src/{s}.zig", .{ app.dir, trimBootExt(boot) }) catch @panic("OOM");
}

pub fn profileBootZigPath(allocator: std.mem.Allocator, app: CrossApp, boot: []const u8) ?[]const u8 {
    const profile = app.boot_profile orelse return null;
    return std.fmt.allocPrint(allocator, "{s}/src/boot/{s}/{s}.zig", .{ app.board, profile, trimBootExt(boot) }) catch @panic("OOM");
}

pub fn bootZigPath(allocator: std.mem.Allocator, app: CrossApp, boot: []const u8) []const u8 {
    return std.fmt.allocPrint(allocator, "{s}/src/boot/{s}.zig", .{ app.board, trimBootExt(boot) }) catch @panic("OOM");
}

pub fn socBootZigPath(allocator: std.mem.Allocator, boot: []const u8) []const u8 {
    return std.fmt.allocPrint(allocator, "{s}/{s}.zig", .{ soc_boot_dir, trimBootExt(boot) }) catch @panic("OOM");
}

pub fn crossBootZigUnits(b: *std.Build, app: CrossApp) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (boot_unit_stems) |stem| {
        const app_p = appBootZigPath(b.allocator, app, stem);
        if (src_tree.exists(b, app_p)) {
            out.append(b.allocator, app_p) catch @panic("OOM");
            continue;
        }
        if (profileBootZigPath(b.allocator, app, stem)) |prof_p| {
            if (src_tree.exists(b, prof_p)) {
                out.append(b.allocator, prof_p) catch @panic("OOM");
                continue;
            }
        }
        const board_p = bootZigPath(b.allocator, app, stem);
        if (src_tree.exists(b, board_p)) {
            out.append(b.allocator, board_p) catch @panic("OOM");
            continue;
        }
        const soc_p = socBootZigPath(b.allocator, stem);
        if (src_tree.exists(b, soc_p)) {
            out.append(b.allocator, soc_p) catch @panic("OOM");
        }
    }
    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}

pub fn declaresLibrary(app: CrossApp, library: []const u8) bool {
    for (app.libraries) |named| if (std.mem.eql(u8, named, library)) return true;
    return false;
}

pub fn isAuxSource(app: CrossApp, relative_path: []const u8) bool {
    for (app.aux_srcs) |aux| if (std.mem.eql(u8, aux, relative_path)) return true;
    return false;
}

pub fn crossSources(b: *std.Build, app: CrossApp) []const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    for (app.extra_srcs) |src| {
        if (std.mem.endsWith(u8, src, ".zig")) out.append(b.allocator, src) catch @panic("OOM");
    }
    return out.toOwnedSlice(b.allocator) catch @panic("OOM");
}
