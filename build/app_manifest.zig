//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native `app.zon` manifest schema, ZON parser/serializer, tree discovery,
//! and merge with `app_table.zig` (RA8FW-1454, RA8FW-1455).

const std = @import("std");
const app_local = @import("app_local.zig");
const build_type = @import("build_type.zig");
const app_table = @import("app_table.zig");
const cpu1_image_mod = @import("cpu1_image.zig");
const ns_image_mod = @import("ns_image.zig");
const src_tree = @import("src_tree.zig");

pub const filename = "app.zon";
pub const roots = [_][]const u8{"examples"};
const max_manifest_bytes = 256 * 1024;

/// Declarative per-app manifest (`<app_dir>/app.zon`) covering every
/// `ra8_add_app()` keyword and `CrossApp` build attribute.
pub const Manifest = struct {
    name: []const u8,
    board: []const u8 = "ek_ra8d2",
    linker_script: ?[]const u8 = null,
    stack_bytes: u32 = 2200,
    description: []const u8 = "",
    uses: []const []const u8 = &.{},
    libs: []const []const u8 = &.{},
    zig_libraries: []const []const u8 = &.{},
    off_target_libs: []const []const u8 = &.{},
    threadx_heap: ?[]const u8 = null,
    mram_length: ?[]const u8 = null,
    boot_profile: ?[]const u8 = null,
    no_nsc: bool = false,
    nsc_srcs: []const []const u8 = &.{},
    extra_srcs: []const []const u8 = &.{},
    aux_srcs: []const []const u8 = &.{},
    sram_text: []const []const u8 = &.{},
    cpu1_image: bool = false,
    ns_inline_image: bool = false,
    links_in_debug: bool = true,
    trust_zone: bool = false,
    cache_mpu: bool = false,
    mpu_via_hal: bool = false,
    cache_via_hal: bool = false,
    cgc_before_tz: bool = false,
    ns_xip: bool = false,
    min_build_type: ?build_type.BuildType = null,
    cmse_implib: ?[]const u8 = null,
    zig_main: ?[]const u8 = null,
    zig_main_imports: []const app_table.ZigImport = &.{},
    txm_module: ?[]const u8 = null,
    txm_manager: bool = false,
    fwapp_module: ?[]const u8 = null,
    fwapp_modules: []const []const u8 = &.{},
    cpu1: ?cpu1_image_mod.Cpu1Image = null,
    ns: ?ns_image_mod.NsImage = null,
    local: app_local.AppLocal = .{},
};

pub const DiscoveredApp = struct {
    dir: []const u8,
    manifest_path: []const u8,
    raw_text: []const u8,
    manifest: Manifest,
    cross_app: app_table.CrossApp,
};

pub fn resolveBoardPath(allocator: std.mem.Allocator, board: []const u8) []const u8 {
    if (std.mem.startsWith(u8, board, "libs/")) return board;
    return std.fmt.allocPrint(allocator, "libs/boards/ra8_board_{s}", .{board}) catch @panic("OOM");
}

pub fn shortBoardName(board: []const u8) []const u8 {
    const prefix = "libs/boards/ra8_board_";
    if (std.mem.startsWith(u8, board, prefix)) return board[prefix.len..];
    return board;
}

pub fn toCrossApp(allocator: std.mem.Allocator, app_dir: []const u8, m: Manifest) app_table.CrossApp {
    const board_path = resolveBoardPath(allocator, m.board);
    const script = m.linker_script orelse
        (std.fmt.allocPrint(allocator, "{s}/ld/linker_script.ld", .{board_path}) catch @panic("OOM"));
    return .{
        .name = m.name,
        .dir = app_dir,
        .board = board_path,
        .linker_script = script,
        .libraries = m.libs,
        .zig_libraries = m.zig_libraries,
        .aux_srcs = m.aux_srcs,
        .cpu1 = m.cpu1,
        .txm_module = m.txm_module,
        .txm_manager = m.txm_manager,
        .fwapp_module = m.fwapp_module,
        .fwapp_modules = m.fwapp_modules,
        .stack_bytes = m.stack_bytes,
        .threadx_heap = m.threadx_heap,
        .cpu1_image = m.cpu1_image,
        .zig_main = m.zig_main,
        .zig_main_imports = m.zig_main_imports,
        .ns_inline_image = m.ns_inline_image,
        .sram_text = m.sram_text,
        .mram_length = m.mram_length,
        .extra_srcs = m.extra_srcs,
        .links_in_debug = m.links_in_debug,
        .boot_profile = m.boot_profile,
        .local = m.local,
        .uses = m.uses,
        .nsc_srcs = m.nsc_srcs,
        .no_nsc = m.no_nsc,
        .off_target_libs = m.off_target_libs,
        .ns = m.ns,
        .cmse_implib = m.cmse_implib,
        .trust_zone = m.trust_zone,
        .cache_mpu = m.cache_mpu,
        .mpu_via_hal = m.mpu_via_hal,
        .cache_via_hal = m.cache_via_hal,
        .cgc_before_tz = m.cgc_before_tz,
        .ns_xip = m.ns_xip,
        .min_build_type = m.min_build_type,
    };
}

pub fn parseZon(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    manifest_path: []const u8,
    text: []const u8,
) !Manifest {
    const source_z = try arena.allocSentinel(u8, text.len, 0);
    @memcpy(source_z, text);
    var diagnostics: std.zon.parse.Diagnostics = undefined;
    const parsed = std.zon.parse.fromSlice(Manifest, .{
        .gpa = gpa,
        .arena = arena,
        .source = source_z,
        .diagnostics = &diagnostics,
        .ignore_unknown_fields = true,
    }) catch |err| switch (err) {
        error.OutOfMemory => return err,
        error.ParseZon => {
            diagnostics.log(manifest_path);
            return err;
        },
    };
    if (parsed.name.len == 0) return error.ParseZon;
    return parsed;
}

pub fn renderZon(allocator: std.mem.Allocator, manifest: Manifest) ![]u8 {
    @setEvalBranchQuota(10000);
    var aw: std.Io.Writer.Allocating = .init(allocator);
    defer aw.deinit();
    try std.zon.stringify.serialize(manifest, .{
        .whitespace = true,
        .emit_default_optional_fields = false,
    }, &aw.writer);
    try aw.writer.writeByte('\n');
    return aw.toOwnedSlice();
}

pub fn discover(b: *std.Build) []const DiscoveredApp {
    var out: std.ArrayList(DiscoveredApp) = .empty;
    for (roots) |tree| {
        var dir = src_tree.openTree(b, tree) catch |err| std.debug.panic(
            "ra8: cannot read {s}/ for app.zon discovery: {s}",
            .{ tree, @errorName(err) },
        );
        defer dir.close(b.graph.io);
        var walker = dir.walk(b.allocator) catch @panic("OOM");
        defer walker.deinit();
        while (walker.next(b.graph.io) catch |err| std.debug.panic(
            "ra8: cannot walk {s}/ for app.zon discovery: {s}",
            .{ tree, @errorName(err) },
        )) |entry| {
            if (entry.kind != .file) continue;
            if (!std.mem.eql(u8, std.fs.path.basename(entry.path), filename)) continue;
            const rel_dir = std.fs.path.dirname(entry.path) orelse continue;
            const app_dir = b.fmt("{s}/{s}", .{ tree, rel_dir });
            const manifest_path = b.fmt("{s}/{s}", .{ app_dir, filename });
            const text = src_tree.readFile(b, manifest_path, max_manifest_bytes) catch |err| std.debug.panic(
                "ra8: cannot read {s}: {s}",
                .{ manifest_path, @errorName(err) },
            );
            const manifest = parseZon(b.allocator, b.allocator, manifest_path, text) catch |err| std.debug.panic(
                "ra8: invalid manifest {s}: {s}",
                .{ manifest_path, @errorName(err) },
            );
            var cross_app = toCrossApp(b.allocator, app_dir, manifest);
            if (cross_app.zig_main == null and
                src_tree.exists(b, b.fmt("{s}/src/main.zig", .{app_dir})) and
                !src_tree.exists(b, b.fmt("{s}/src/main.c", .{app_dir})))
            {
                cross_app.zig_main = "src/main.zig";
            }
            out.append(b.allocator, .{
                .dir = app_dir,
                .manifest_path = manifest_path,
                .raw_text = text,
                .manifest = manifest,
                .cross_app = cross_app,
            }) catch @panic("OOM");
        }
    }
    const items = out.toOwnedSlice(b.allocator) catch @panic("OOM");
    std.mem.sort(DiscoveredApp, items, {}, lessThanDiscovered);
    return items;
}

fn lessThanDiscovered(_: void, a: DiscoveredApp, b: DiscoveredApp) bool {
    return std.mem.order(u8, a.dir, b.dir) == .lt;
}

/// Merge hardcoded `table_apps` with `discovered` `app.zon` entries.
/// `app.zon` overrides any table entry sharing the same `dir` in place
/// (preserving legacy table indices `[0..9]`), and newly discovered apps are
/// appended in sorted directory order.
pub fn mergeWithTable(
    allocator: std.mem.Allocator,
    table_apps: []const app_table.CrossApp,
    discovered: []const DiscoveredApp,
) []const app_table.CrossApp {
    var out: std.ArrayList(app_table.CrossApp) = .empty;
    var used = allocator.alloc(bool, discovered.len) catch @panic("OOM");
    @memset(used, false);

    for (table_apps) |table_app| {
        var replaced = false;
        for (discovered, 0..) |disc, i| {
            if (std.mem.eql(u8, table_app.dir, disc.dir)) {
                out.append(allocator, disc.cross_app) catch @panic("OOM");
                used[i] = true;
                replaced = true;
                break;
            }
        }
        if (!replaced) out.append(allocator, table_app) catch @panic("OOM");
    }
    for (discovered, 0..) |disc, i| {
        if (!used[i]) out.append(allocator, disc.cross_app) catch @panic("OOM");
    }
    return out.toOwnedSlice(allocator) catch @panic("OOM");
}

fn strListEql(a: []const []const u8, b_list: []const []const u8) bool {
    if (a.len != b_list.len) return false;
    for (a, b_list) |x, y| {
        if (!std.mem.eql(u8, x, y)) return false;
    }
    return true;
}

fn optStrEql(a: ?[]const u8, b_opt: ?[]const u8) bool {
    if (a == null and b_opt == null) return true;
    if (a != null and b_opt != null) return std.mem.eql(u8, a.?, b_opt.?);
    return false;
}

/// Compare the `ra8_add_app()` fields of a checked-in `app.zon` manifest
/// against the reference manifest parsed from `CMakeLists.txt`. Returns a
/// field name on drift, or null when aligned.
pub fn findDriftField(checked_in: Manifest, cmake_ref: Manifest) ?[]const u8 {
    if (!std.mem.eql(u8, checked_in.name, cmake_ref.name)) return "name";
    if (!std.mem.eql(u8, shortBoardName(checked_in.board), shortBoardName(cmake_ref.board))) return "board";
    if (checked_in.stack_bytes != cmake_ref.stack_bytes) return "stack_bytes";
    if (!strListEql(checked_in.uses, cmake_ref.uses)) return "uses";
    if (!strListEql(checked_in.libs, cmake_ref.libs)) return "libs";
    if (!strListEql(checked_in.off_target_libs, cmake_ref.off_target_libs)) return "off_target_libs";
    if (!optStrEql(checked_in.threadx_heap, cmake_ref.threadx_heap)) return "threadx_heap";
    if (!optStrEql(checked_in.mram_length, cmake_ref.mram_length)) return "mram_length";
    if (!optStrEql(checked_in.boot_profile, cmake_ref.boot_profile)) return "boot_profile";
    if (checked_in.no_nsc != cmake_ref.no_nsc) return "no_nsc";
    if (!strListEql(checked_in.nsc_srcs, cmake_ref.nsc_srcs)) return "nsc_srcs";
    if (!strListEql(checked_in.extra_srcs, cmake_ref.extra_srcs)) return "extra_srcs";
    if (!strListEql(checked_in.aux_srcs, cmake_ref.aux_srcs)) return "aux_srcs";
    if (!strListEql(checked_in.sram_text, cmake_ref.sram_text)) return "sram_text";
    if (checked_in.cpu1_image != cmake_ref.cpu1_image) return "cpu1_image";
    if (checked_in.ns_inline_image != cmake_ref.ns_inline_image) return "ns_inline_image";
    return null;
}

/// Expose all checked-in `app.zon` files as a `@embedFile`-backed module
/// (`@import("app_zon_index").entries`) so unit tests see every manifest on disk.
pub fn addIndexModule(b: *std.Build, test_mod: *std.Build.Module) void {
    const discovered = discover(b);
    const wf = b.addWriteFiles();
    var src: std.ArrayList(u8) = .empty;
    src.appendSlice(b.allocator, "pub const Entry = struct { dir: []const u8, path: []const u8, zon: []const u8 };\n") catch @panic("OOM");
    src.appendSlice(b.allocator, "pub const entries = [_]Entry{\n") catch @panic("OOM");
    for (discovered, 0..) |disc, i| {
        const copy_name = b.fmt("manifests/{d}.zon", .{i});
        _ = wf.addCopyFile(b.path(disc.manifest_path), copy_name);
        src.print(b.allocator, "    .{{ .dir = \"{s}\", .path = \"{s}\", .zon = @embedFile(\"{s}\") }},\n", .{
            disc.dir,
            disc.manifest_path,
            copy_name,
        }) catch @panic("OOM");
    }
    src.appendSlice(b.allocator, "};\n") catch @panic("OOM");
    const index_mod = b.createModule(.{
        .root_source_file = wf.add("index.zig", src.items),
        .target = b.graph.host,
    });
    test_mod.addImport("app_zon_index", index_mod);
}

pub fn addTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    graph_test_mod: *std.Build.Module,
) void {
    addIndexModule(b, graph_test_mod);
    const mod = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/app_manifest.zig"),
        .target = b.graph.host,
    });
    mod.addImport("build_graph", graph_test_mod.import_table.get("build_graph").?);
    mod.addImport("app_zon_index", graph_test_mod.import_table.get("app_zon_index").?);
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
}
