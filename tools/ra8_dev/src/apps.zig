//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/dev/ra8_apps.py: firmware application discovery, selection,
//! build-variant resolution, and matrix emission (CMake, app.zon, Rust).

const std = @import("std");
const fs_util = @import("fs_util.zig");

const min_list_column_width: usize = 40;
const default_build_variant = "default";
const ereader_ns_xip_variant = "ns-xip";
const app_settings_variant = "app-settings";
const ereader_rel_dir = "apps/board/stand_alone/ereader";
const ereader_ui_rel_dir = "examples/ek_ra8d2/hw_validated/hil/ereader_ui";

pub const AppRecord = struct {
    name: []const u8,
    group: []const u8,
    dir: []const u8,
    rel_dir: []const u8,
    desc: []const u8,
    toolchain: []const u8,
};

pub const BuildConfig = struct {
    id: []const u8,
    app: AppRecord,
    variant: []const u8,
    cmake_args: []const []const u8,
    build_suffix: []const u8,
};

fn trimAscii(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn parseQuotedField(text: []const u8, needle: []const u8) ?[]const u8 {
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, needle)) |idx| {
        var cur = idx + needle.len;
        while (cur < text.len and (text[cur] == ' ' or text[cur] == '\t' or text[cur] == '=' or text[cur] == '\n' or text[cur] == '\r')) : (cur += 1) {}
        if (cur < text.len and text[cur] == '"') {
            cur += 1;
            if (std.mem.indexOfScalarPos(u8, text, cur, '"')) |end| {
                return text[cur..end];
            }
        }
        pos = idx + needle.len;
    }
    return null;
}

pub fn parseDesc(alloc: std.mem.Allocator, io: std.Io, app_dir: []const u8) ![]const u8 {
    const cmake_path = try std.fs.path.join(alloc, &.{ app_dir, "CMakeLists.txt" });
    if (fs_util.readFileAlloc(alloc, io, cmake_path, 512 * 1024)) |cmake_text| {
        if (parseQuotedField(cmake_text, "DESCRIPTION")) |d| {
            return alloc.dupe(u8, trimAscii(d));
        }
    } else |_| {}

    const zon_path = try std.fs.path.join(alloc, &.{ app_dir, "app.zon" });
    if (fs_util.readFileAlloc(alloc, io, zon_path, 256 * 1024)) |zon_text| {
        if (parseQuotedField(zon_text, ".description")) |d| {
            return alloc.dupe(u8, trimAscii(d));
        }
    } else |_| {}

    const cargo_path = try std.fs.path.join(alloc, &.{ app_dir, "Cargo.toml" });
    if (fs_util.readFileAlloc(alloc, io, cargo_path, 256 * 1024)) |cargo_text| {
        if (parseQuotedField(cargo_text, "description")) |d| {
            return alloc.dupe(u8, trimAscii(d));
        }
    } else |_| {}

    const main_candidates = [_][]const u8{
        try std.fs.path.join(alloc, &.{ app_dir, "src", "main.c" }),
        try std.fs.path.join(alloc, &.{ app_dir, "src", "main.zig" }),
    };
    for (main_candidates) |main_path| {
        const main_text = fs_util.readFileAlloc(alloc, io, main_path, 512 * 1024) catch continue;
        if (std.mem.indexOf(u8, main_text, "@brief")) |idx| {
            const after = main_text[idx + "@brief".len ..];
            const end_nl = std.mem.indexOfScalar(u8, after, '\n') orelse after.len;
            const end_star = std.mem.indexOfScalar(u8, after[0..end_nl], '*') orelse end_nl;
            const d = trimAscii(after[0..end_star]);
            if (d.len > 0 and !std.mem.eql(u8, d, "Main entry point.")) {
                return alloc.dupe(u8, d);
            }
        }
    }
    return "";
}

fn iterManifestDirs(
    alloc: std.mem.Allocator,
    io: std.Io,
    root: []const u8,
    manifest_name: []const u8,
    skip_dirs: []const []const u8,
    out_dirs: *std.ArrayList([]const u8),
) !void {
    var dir = std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var subdirs: std.ArrayList([]const u8) = .empty;
    var has_manifest = false;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .file and std.mem.eql(u8, entry.name, manifest_name)) {
            has_manifest = true;
        } else if (entry.kind == .directory) {
            var skip = false;
            for (skip_dirs) |s| {
                if (std.mem.eql(u8, entry.name, s)) {
                    skip = true;
                    break;
                }
            }
            if (!skip) try subdirs.append(alloc, try alloc.dupe(u8, entry.name));
        }
    }
    if (has_manifest) {
        try out_dirs.append(alloc, try fs_util.normalizeSlashes(alloc, root));
    }
    fs_util.sortStrings(subdirs.items);
    for (subdirs.items) |sub| {
        const joined = try std.fs.path.join(alloc, &.{ root, sub });
        try iterManifestDirs(alloc, io, joined, manifest_name, skip_dirs, out_dirs);
    }
}

fn relPathFrom(alloc: std.mem.Allocator, base: []const u8, full: []const u8) ![]const u8 {
    const b_norm = try fs_util.normalizeSlashes(alloc, base);
    const f_norm = try fs_util.normalizeSlashes(alloc, full);
    const b_trim = std.mem.trimEnd(u8, b_norm, "/");
    if (std.mem.startsWith(u8, f_norm, b_trim)) {
        const rest = f_norm[b_trim.len..];
        return alloc.dupe(u8, std.mem.trimStart(u8, rest, "/"));
    }
    return f_norm;
}

fn relativeGroup(alloc: std.mem.Allocator, app_dir: []const u8, root: []const u8) ![]const u8 {
    const rel = try relPathFrom(alloc, root, app_dir);
    return std.fs.path.dirname(rel) orelse "";
}

fn hasMainEntry(alloc: std.mem.Allocator, io: std.Io, app_dir: []const u8) !bool {
    const c_main = try std.fs.path.join(alloc, &.{ app_dir, "src", "main.c" });
    if (fs_util.fileExists(io, c_main)) return true;
    const z_main = try std.fs.path.join(alloc, &.{ app_dir, "src", "main.zig" });
    return fs_util.fileExists(io, z_main);
}

fn appendExampleApps(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    include_zig_arm: bool,
    records: *std.ArrayList(AppRecord),
) !void {
    const examples_dir = try std.fs.path.join(alloc, &.{ repo_root, "examples" });
    var dirs: std.ArrayList([]const u8) = .empty;
    var seen = std.StringHashMap(void).init(alloc);

    if (include_zig_arm) {
        var zon_dirs: std.ArrayList([]const u8) = .empty;
        try iterManifestDirs(alloc, io, examples_dir, "app.zon", &.{"build"}, &zon_dirs);
        for (zon_dirs.items) |d| {
            try seen.put(d, {});
            try dirs.append(alloc, d);
        }
    }
    var cmake_dirs: std.ArrayList([]const u8) = .empty;
    try iterManifestDirs(alloc, io, examples_dir, "CMakeLists.txt", &.{"build"}, &cmake_dirs);
    for (cmake_dirs.items) |d| {
        if (!seen.contains(d)) {
            try seen.put(d, {});
            try dirs.append(alloc, d);
        }
    }

    for (dirs.items) |app_dir| {
        if (!try hasMainEntry(alloc, io, app_dir)) continue;
        const group = try relativeGroup(alloc, app_dir, examples_dir);
        if (group.len == 0 or std.mem.startsWith(u8, group, "shared")) continue;
        const zon_path = try std.fs.path.join(alloc, &.{ app_dir, "app.zon" });
        const toolchain = if (include_zig_arm and fs_util.fileExists(io, zon_path))
            "zig-arm"
        else if (std.mem.eql(u8, group, "fpb_ra8e1") or std.mem.startsWith(u8, group, "fpb_ra8e1/"))
            "cmake/toolchain-ra8e1.cmake"
        else if (std.mem.eql(u8, group, "fpb_ra4t1") or std.mem.startsWith(u8, group, "fpb_ra4t1/"))
            "cmake/toolchain-ra4t1.cmake"
        else if (std.mem.indexOf(u8, group, "ra8p1") != null)
            "cmake/toolchain-ra8p1.cmake"
        else
            "cmake/toolchain-ra8d2.cmake";

        try records.append(alloc, .{
            .name = std.fs.path.basename(app_dir),
            .group = group,
            .dir = app_dir,
            .rel_dir = try relPathFrom(alloc, repo_root, app_dir),
            .desc = try parseDesc(alloc, io, app_dir),
            .toolchain = toolchain,
        });
    }
}

fn appendRustApps(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    records: *std.ArrayList(AppRecord),
) !void {
    const examples_dir = try std.fs.path.join(alloc, &.{ repo_root, "examples" });
    var dirs: std.ArrayList([]const u8) = .empty;
    try iterManifestDirs(alloc, io, examples_dir, "Cargo.toml", &.{ "build", "target" }, &dirs);
    for (dirs.items) |app_dir| {
        const lib_rs = try std.fs.path.join(alloc, &.{ app_dir, "src", "lib.rs" });
        if (!fs_util.fileExists(io, lib_rs)) continue;
        const group = try relativeGroup(alloc, app_dir, examples_dir);
        if (group.len == 0 or std.mem.startsWith(u8, group, "shared")) continue;
        try records.append(alloc, .{
            .name = std.fs.path.basename(app_dir),
            .group = group,
            .dir = app_dir,
            .rel_dir = try relPathFrom(alloc, repo_root, app_dir),
            .desc = try parseDesc(alloc, io, app_dir),
            .toolchain = "zig-rust",
        });
    }
}

fn appendBoardApps(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    include_zig_arm: bool,
    records: *std.ArrayList(AppRecord),
) !void {
    const board_dir = try std.fs.path.join(alloc, &.{ repo_root, "apps/board/stand_alone" });
    var dirs: std.ArrayList([]const u8) = .empty;
    var seen = std.StringHashMap(void).init(alloc);
    if (include_zig_arm) {
        var zon_dirs: std.ArrayList([]const u8) = .empty;
        try iterManifestDirs(alloc, io, board_dir, "app.zon", &.{"build"}, &zon_dirs);
        for (zon_dirs.items) |d| {
            try seen.put(d, {});
            try dirs.append(alloc, d);
        }
    }
    var cmake_dirs: std.ArrayList([]const u8) = .empty;
    try iterManifestDirs(alloc, io, board_dir, "CMakeLists.txt", &.{"build"}, &cmake_dirs);
    for (cmake_dirs.items) |d| {
        if (!seen.contains(d)) {
            try seen.put(d, {});
            try dirs.append(alloc, d);
        }
    }
    for (dirs.items) |app_dir| {
        if (!try hasMainEntry(alloc, io, app_dir)) continue;
        const leaf = std.fs.path.basename(app_dir);
        const name = if (std.mem.eql(u8, leaf, "ereader")) "ra8d2-ereader" else leaf;
        const parsed = try parseDesc(alloc, io, app_dir);
        const desc = if (parsed.len > 0) parsed else "E-reader product firmware";
        const zon_path = try std.fs.path.join(alloc, &.{ app_dir, "app.zon" });
        const toolchain = if (include_zig_arm and fs_util.fileExists(io, zon_path))
            "zig-arm"
        else
            "cmake/toolchain-ra8d2.cmake";
        try records.append(alloc, .{
            .name = name,
            .group = "board/stand_alone",
            .dir = app_dir,
            .rel_dir = try relPathFrom(alloc, repo_root, app_dir),
            .desc = desc,
            .toolchain = toolchain,
        });
    }
}

fn sortAppRecords(items: []AppRecord) void {
    std.mem.sort(AppRecord, items, {}, struct {
        fn lessThan(_: void, a: AppRecord, b: AppRecord) bool {
            const g_ord = std.mem.order(u8, a.group, b.group);
            if (g_ord != .eq) return g_ord == .lt;
            return std.mem.order(u8, a.name, b.name) == .lt;
        }
    }.lessThan);
}

pub fn getApps(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]AppRecord {
    var records: std.ArrayList(AppRecord) = .empty;
    try appendExampleApps(alloc, io, repo_root, false, &records);
    try appendBoardApps(alloc, io, repo_root, false, &records);
    sortAppRecords(records.items);
    return records.items;
}

pub fn getAllApps(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]AppRecord {
    var records: std.ArrayList(AppRecord) = .empty;
    try appendExampleApps(alloc, io, repo_root, true, &records);
    try appendBoardApps(alloc, io, repo_root, true, &records);
    try appendRustApps(alloc, io, repo_root, &records);
    sortAppRecords(records.items);
    return records.items;
}

pub fn appId(alloc: std.mem.Allocator, app: AppRecord) ![]const u8 {
    const group_colons = try fs_util.replaceAllAlloc(alloc, app.group, "/", "::");
    return std.fmt.allocPrint(alloc, "{s}::{s}", .{ group_colons, app.name });
}

pub fn buildConfigs(alloc: std.mem.Allocator, app: AppRecord) ![]BuildConfig {
    const base_id = try appId(alloc, app);
    var out: std.ArrayList(BuildConfig) = .empty;
    try out.append(alloc, .{
        .id = base_id,
        .app = app,
        .variant = default_build_variant,
        .cmake_args = &.{},
        .build_suffix = "build",
    });
    if (std.mem.eql(u8, app.rel_dir, ereader_rel_dir)) {
        try out.append(alloc, .{
            .id = try std.fmt.allocPrint(alloc, "{s}@{s}", .{ base_id, ereader_ns_xip_variant }),
            .app = app,
            .variant = ereader_ns_xip_variant,
            .cmake_args = &.{"-DRA8_EREADER_NS_XIP=ON"},
            .build_suffix = "build-ns-xip",
        });
    }
    if (std.mem.eql(u8, app.rel_dir, ereader_ui_rel_dir)) {
        try out.append(alloc, .{
            .id = try std.fmt.allocPrint(alloc, "{s}@{s}", .{ base_id, app_settings_variant }),
            .app = app,
            .variant = app_settings_variant,
            .cmake_args = &.{"-DRA8_APP_SETTINGS=ON"},
            .build_suffix = "build-app-settings",
        });
    }
    return out.items;
}

pub fn getAllBuildConfigs(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]BuildConfig {
    const apps = try getApps(alloc, io, repo_root);
    var out: std.ArrayList(BuildConfig) = .empty;
    for (apps) |app| {
        const cfgs = try buildConfigs(alloc, app);
        try out.appendSlice(alloc, cfgs);
    }
    std.mem.sort(BuildConfig, out.items, {}, struct {
        fn lessThan(_: void, a: BuildConfig, b: BuildConfig) bool {
            return std.mem.order(u8, a.id, b.id) == .lt;
        }
    }.lessThan);
    return out.items;
}

pub fn findApp(alloc: std.mem.Allocator, apps: []const AppRecord, selector: []const u8) !?AppRecord {
    const query = try fs_util.replaceAllAlloc(alloc, selector, "/", "::");
    var exact_matches: std.ArrayList(AppRecord) = .empty;
    for (apps) |app| {
        const id = try appId(alloc, app);
        if (std.mem.eql(u8, id, query)) try exact_matches.append(alloc, app);
    }
    if (exact_matches.items.len == 1) return exact_matches.items[0];
    if (exact_matches.items.len > 1) return null;

    if (std.mem.eql(u8, query, "ereader")) {
        for (apps) |app| {
            if (std.mem.eql(u8, app.name, "ra8d2-ereader")) return app;
        }
    }

    var short_matches: std.ArrayList(AppRecord) = .empty;
    for (apps) |app| {
        if (std.mem.eql(u8, app.name, query)) try short_matches.append(alloc, app);
    }
    if (short_matches.items.len == 1) return short_matches.items[0];
    if (short_matches.items.len > 1) return null;

    const suffix = try std.fmt.allocPrint(alloc, "::{s}", .{query});
    var suffix_matches: std.ArrayList(AppRecord) = .empty;
    for (apps) |app| {
        const id = try appId(alloc, app);
        if (std.mem.endsWith(u8, id, suffix)) try suffix_matches.append(alloc, app);
    }
    if (suffix_matches.items.len == 1) return suffix_matches.items[0];
    return null;
}

pub fn findBuildConfig(alloc: std.mem.Allocator, apps: []const AppRecord, selector: []const u8) !?BuildConfig {
    var app_sel = selector;
    var variant: []const u8 = default_build_variant;
    if (std.mem.lastIndexOfScalar(u8, selector, '@')) |at| {
        app_sel = selector[0..at];
        variant = selector[at + 1 ..];
    }
    const app = (try findApp(alloc, apps, app_sel)) orelse return null;
    const cfgs = try buildConfigs(alloc, app);
    for (cfgs) |cfg| {
        if (std.mem.eql(u8, cfg.variant, variant)) return cfg;
    }
    return null;
}

fn printCategorySummary(alloc: std.mem.Allocator, apps: []const AppRecord, stdout: *std.Io.Writer) !void {
    var counts = std.StringHashMap(usize).init(alloc);
    for (apps) |app| {
        const entry = try counts.getOrPut(app.group);
        entry.value_ptr.* = if (entry.found_existing) entry.value_ptr.* + 1 else 1;
    }
    try stdout.print("FIRMWARE APPS ({d} discovered)\n\n", .{apps.len});
    try stdout.writeAll("USAGE:\n");
    try stdout.writeAll("  just search <keyword>                Search apps by keyword or name\n");
    try stdout.print("  just apps::example::list             List all {d} firmware apps\n\n", .{apps.len});
    try stdout.writeAll("CATEGORY FILTERS:\n");
    const categories = [_]struct { cmd: []const u8, desc: []const u8, group: []const u8 }{
        .{ .cmd = "just apps::filter::hil", .desc = "Automated HIL hardware tests", .group = "ek_ra8d2/hw_validated/hil" },
        .{ .cmd = "just apps::filter::manual", .desc = "Interactive board demos & LCD screens", .group = "ek_ra8d2/hw_validated/manual" },
        .{ .cmd = "just apps::filter::c6", .desc = "ESP32-C6 wireless co-processor demos", .group = "ek_ra8d2/hw_validated/c6" },
        .{ .cmd = "just apps::filter::stand_alone", .desc = "Standalone E-Reader product firmware", .group = "board/stand_alone" },
        .{ .cmd = "just apps::filter::ra8p1", .desc = "RA8P1 Cortex-M85 + NPU foundation apps", .group = "ra8p1_foundation" },
        .{ .cmd = "just apps::filter::pending", .desc = "Hardware validation pending queue", .group = "ek_ra8d2/hw_pending" },
        .{ .cmd = "just apps::filter::pending_c6", .desc = "ESP32-C6 bring-up pending queue", .group = "ek_ra8d2/hw_pending/c6" },
        .{ .cmd = "just apps::filter::pending_manual", .desc = "Manual validation pending queue", .group = "ek_ra8d2/hw_pending/manual" },
        .{ .cmd = "just apps::filter::revalidation", .desc = "HIL revalidation queue", .group = "ek_ra8d2/hil_needs_revalidation" },
        .{ .cmd = "just apps::filter::unsupported", .desc = "Unsupported legacy apps", .group = "_unsupported" },
    };
    for (categories) |cat| {
        const n = counts.get(cat.group) orelse 0;
        const unit = if (n == 1) "app" else "apps";
        try stdout.print("  {s}", .{cat.cmd});
        if (cat.cmd.len < 35) try stdout.splatByteAll(' ', 35 - cat.cmd.len);
        try stdout.print(" {s} ({d} {s})\n", .{ cat.desc, n, unit });
    }
}

fn filterApps(alloc: std.mem.Allocator, apps: []const AppRecord, query: ?[]const u8, group: ?[]const u8) ![]AppRecord {
    if (query) |q| {
        if (q.len > 0) {
            const norm = try fs_util.replaceAllAlloc(alloc, q, "/", "::");
            const norm_slashes = try fs_util.replaceAllAlloc(alloc, norm, "::", "/");
            var out: std.ArrayList(AppRecord) = .empty;
            for (apps) |app| {
                const id = try appId(alloc, app);
                if (fs_util.containsAsciiIgnoreCase(id, norm) or
                    fs_util.containsAsciiIgnoreCase(app.group, norm_slashes) or
                    fs_util.containsAsciiIgnoreCase(app.desc, norm) or
                    fs_util.containsAsciiIgnoreCase(app.name, norm))
                {
                    try out.append(alloc, app);
                }
            }
            return out.items;
        }
    }
    if (group) |g| {
        if (g.len > 0) {
            const group_slashes = try fs_util.replaceAllAlloc(alloc, g, "::", "/");
            var out: std.ArrayList(AppRecord) = .empty;
            for (apps) |app| {
                const group_colons = try fs_util.replaceAllAlloc(alloc, app.group, "/", "::");
                if (fs_util.containsAsciiIgnoreCase(app.group, group_slashes) or
                    fs_util.containsAsciiIgnoreCase(group_colons, g))
                {
                    try out.append(alloc, app);
                }
            }
            return out.items;
        }
    }
    return @constCast(apps);
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--selftest")) {
            return try runSelftest(alloc, io, stdout, stderr);
        }
    }
    if (args.len == 0) {
        try stdout.writeAll("usage: ra8_dev apps <list|dir|toolchain|name|id|build-dir|cmake-args|matrix|--selftest>\n");
        try stdout.flush();
        return 0;
    }

    const cmd = args[0];
    const rest = args[1..];
    if (std.mem.eql(u8, cmd, "list")) {
        var all_flag = false;
        var group: ?[]const u8 = null;
        var filter_arg: ?[]const u8 = null;
        var query: ?[]const u8 = null;
        var i: usize = 0;
        while (i < rest.len) : (i += 1) {
            const a = rest[i];
            if (std.mem.eql(u8, a, "--all") or std.mem.eql(u8, a, "-a")) {
                all_flag = true;
            } else if ((std.mem.eql(u8, a, "--group") or std.mem.eql(u8, a, "-g")) and i + 1 < rest.len) {
                i += 1;
                group = rest[i];
            } else if ((std.mem.eql(u8, a, "--filter") or std.mem.eql(u8, a, "-f")) and i + 1 < rest.len) {
                i += 1;
                filter_arg = rest[i];
            } else if (!std.mem.startsWith(u8, a, "-")) {
                query = a;
            }
        }
        const effective_query = std.mem.trim(u8, query orelse filter_arg orelse "", " \t\r\n");
        var q_slice: ?[]const u8 = if (effective_query.len > 0) effective_query else null;
        if (q_slice) |q| {
            if (std.ascii.eqlIgnoreCase(q, "all")) {
                all_flag = true;
                q_slice = null;
            }
        }
        const all_apps = try getAllApps(alloc, io, repo_root);
        const matched = try filterApps(alloc, all_apps, q_slice, group);
        if (!all_flag and q_slice == null and group == null) {
            try printCategorySummary(alloc, matched, stdout);
            try stdout.flush();
            return 0;
        }
        try stdout.print(
            "== FIRMWARE APPS ({d}) -- build: just apps::build <app> | flash: just apps::hardware::flash <app> | run: just apps::emulator::run <app>\n\n",
            .{matched.len},
        );
        var max_len: usize = 0;
        var ids: std.ArrayList([]const u8) = .empty;
        for (matched) |app| {
            const id = try appId(alloc, app);
            if (id.len > max_len) max_len = id.len;
            try ids.append(alloc, id);
        }
        const col_w = @max(max_len + 2, min_list_column_width);
        for (matched, 0..) |app, idx| {
            const id = ids.items[idx];
            try stdout.print("  {s}", .{id});
            if (id.len < col_w) try stdout.splatByteAll(' ', col_w - id.len);
            try stdout.print(" {s}\n", .{app.desc});
        }
        try stdout.flush();
        return 0;
    }

    if (std.mem.eql(u8, cmd, "matrix")) {
        var nul_sep = false;
        for (rest) |a| {
            if (std.mem.eql(u8, a, "--nul")) nul_sep = true;
        }
        const cfgs = try getAllBuildConfigs(alloc, io, repo_root);
        const sep: u8 = if (nul_sep) 0 else '\n';
        for (cfgs) |cfg| {
            try stdout.writeAll(cfg.id);
            try stdout.writeByte(sep);
        }
        try stdout.flush();
        return 0;
    }

    if (rest.len < 1) {
        try stderr.print("Error: {s} requires <app>\n", .{cmd});
        try stderr.flush();
        return 2;
    }
    const selector = rest[0];
    const all_apps = try getAllApps(alloc, io, repo_root);
    const cfg = (try findBuildConfig(alloc, all_apps, selector)) orelse {
        try stderr.print("Error: app '{s}' not found or is ambiguous\n", .{selector});
        try stderr.flush();
        return 1;
    };

    if (std.mem.eql(u8, cmd, "dir")) {
        try stdout.print("{s}\n", .{cfg.app.rel_dir});
    } else if (std.mem.eql(u8, cmd, "toolchain")) {
        try stdout.print("{s}\n", .{cfg.app.toolchain});
    } else if (std.mem.eql(u8, cmd, "name")) {
        try stdout.print("{s}\n", .{cfg.app.name});
    } else if (std.mem.eql(u8, cmd, "id")) {
        try stdout.print("{s}\n", .{cfg.id});
    } else if (std.mem.eql(u8, cmd, "build-dir")) {
        try stdout.print("{s}/{s}\n", .{ cfg.app.rel_dir, cfg.build_suffix });
    } else if (std.mem.eql(u8, cmd, "cmake-args")) {
        for (cfg.cmake_args) |arg| {
            try stdout.writeAll(arg);
            try stdout.writeByte(0);
        }
    } else {
        try stderr.print("Error: unknown apps subcommand '{s}'\n", .{cmd});
        try stderr.flush();
        return 2;
    }
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const tmp_base = "/tmp/ra8-dev-apps-selftest";
    _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};
    defer _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};

    const c_app = try std.fs.path.join(alloc, &.{ tmp_base, "examples/tier/alpha" });
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ c_app, "CMakeLists.txt" }), "set(RA8_APP_NAME alpha)\nset(DESCRIPTION \"Alpha app\")\n");
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ c_app, "src/main.c" }), "void main(void) {}\n");

    const z_app = try std.fs.path.join(alloc, &.{ tmp_base, "examples/tier/gamma_zig" });
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ z_app, "app.zon" }), ".{\n  .name = \"gamma_zig\",\n  .description = \"Gamma Zig app\",\n}\n");
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ z_app, "src/main.zig" }), "pub fn main() void {}\n");

    const r_app = try std.fs.path.join(alloc, &.{ tmp_base, "examples/tier/beta_rs" });
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ r_app, "Cargo.toml" }), "[package]\nname = \"beta_rs\"\ndescription = \"Beta Rust\"\n");
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ r_app, "src/lib.rs" }), "#![no_std]\n");

    const ghost = try std.fs.path.join(alloc, &.{ tmp_base, "examples/tier/alpha/build/ghost" });
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ ghost, "CMakeLists.txt" }), "set(DESCRIPTION \"Ghost\")\n");
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ ghost, "src/main.c" }), "void main(void) {}\n");

    const bd = try std.fs.path.join(alloc, &.{ tmp_base, "apps/board/stand_alone/ereader" });
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ bd, "CMakeLists.txt" }), "set(DESCRIPTION \"Reader\")\n");
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ bd, "src/main.c" }), "void main(void) {}\n");

    const ui = try std.fs.path.join(alloc, &.{ tmp_base, "examples/ek_ra8d2/hw_validated/hil/ereader_ui" });
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ ui, "CMakeLists.txt" }), "set(DESCRIPTION \"UI\")\n");
    try fs_util.writeFile(io, try std.fs.path.join(alloc, &.{ ui, "src/main.c" }), "void main(void) {}\n");

    const all_apps = try getAllApps(alloc, io, tmp_base);
    if (all_apps.len != 5) {
        try stderr.print("FAIL apps selftest: expected 5 apps, got {d}\n", .{all_apps.len});
        try stderr.flush();
        return 1;
    }
    const g_cfg = try findBuildConfig(alloc, all_apps, "tier::gamma_zig");
    if (g_cfg == null or !std.mem.eql(u8, g_cfg.?.app.toolchain, "zig-arm")) {
        try stderr.writeAll("FAIL apps selftest: app.zon app did not resolve with zig-arm\n");
        try stderr.flush();
        return 1;
    }
    const r_cfg = try findBuildConfig(alloc, all_apps, "tier/beta_rs");
    if (r_cfg == null or !std.mem.eql(u8, r_cfg.?.app.toolchain, "zig-rust")) {
        try stderr.writeAll("FAIL apps selftest: Rust app did not resolve with zig-rust\n");
        try stderr.flush();
        return 1;
    }
    const er_cfg = try findBuildConfig(alloc, all_apps, "ereader@ns-xip");
    if (er_cfg == null or !std.mem.eql(u8, er_cfg.?.build_suffix, "build-ns-xip")) {
        try stderr.writeAll("FAIL apps selftest: ereader@ns-xip failed\n");
        try stderr.flush();
        return 1;
    }
    const missing = try findBuildConfig(alloc, all_apps, "does_not_exist");
    if (missing != null) {
        try stderr.writeAll("FAIL apps selftest: nonexistent selector matched\n");
        try stderr.flush();
        return 1;
    }
    try stdout.writeAll("ra8_dev apps --selftest: PASS (discovery, variants, pruning, fail-closed selectors)\n");
    try stdout.flush();
    return 0;
}
