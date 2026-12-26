//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/ci/main_build_partition.py: compute and verify the
//! disjoint main CI build partition across `ek-ra8d2-matrix`,
//! `ek-ra8d2-extra`, `fpb-matrix`, and `build-cross-remainder`.

const std = @import("std");
const ci_config = @import("ci_config.zig");
const fs_util = @import("fs_util.zig");

const fpb_boards = [_][]const u8{ "fpb-ra8e1", "fpb-ra4t1" };

pub const AppEntry = struct {
    name: []const u8,
    group: []const u8,
    rel_dir: []const u8,
    id: []const u8,
};

pub const BuildPartition = struct {
    ek_ra8d2_matrix: [][]const u8,
    ek_ra8d2_extra: [][]const u8,
    fpb_matrix: [][]const u8,
    build_cross_remainder: [][]const u8,
    matrix_count: usize,
    ek_smoke_count: usize,
    ek_hil_total_count: usize,
    ek_hil_matrix_count: usize,
    overlap_count: usize,
};

fn replaceSlashesColons(alloc: std.mem.Allocator, s: []const u8) ![]u8 {
    return std.mem.replaceOwned(u8, alloc, s, "/", "::");
}

fn hasMainEntry(alloc: std.mem.Allocator, io: std.Io, app_dir: []const u8) !bool {
    const c_main = try std.fs.path.join(alloc, &.{ app_dir, "src/main.c" });
    const zig_main = try std.fs.path.join(alloc, &.{ app_dir, "src/main.zig" });
    return fs_util.fileExists(io, c_main) or fs_util.fileExists(io, zig_main);
}

fn isExampleManifestMatch(
    alloc: std.mem.Allocator,
    io: std.Io,
    base: []const u8,
    app_dir: []const u8,
    include_extra: bool,
) !bool {
    if (std.mem.eql(u8, base, "app.zon")) {
        return try hasMainEntry(alloc, io, app_dir);
    }
    if (!include_extra) return false;
    if (std.mem.eql(u8, base, "build.zig")) {
        return fs_util.fileExists(io, try std.fs.path.join(alloc, &.{ app_dir, "src/firmware.zig" }));
    }
    return false;
}

fn findApps(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, include_extra: bool) ![]AppEntry {
    var out: std.ArrayList(AppEntry) = .empty;
    var seen = std.StringHashMap(void).init(alloc);

    const ex_root = try std.fs.path.join(alloc, &.{ repo_root, "examples" });
    var ex_files: std.ArrayList([]const u8) = .empty;
    try fs_util.collectFilesRecursive(alloc, io, ex_root, &.{ "build", "target", ".zig-cache", "zig-out" }, &ex_files);

    for (ex_files.items) |f| {
        const base = std.fs.path.basename(f);
        const app_dir = std.fs.path.dirname(f) orelse continue;
        if (!try isExampleManifestMatch(alloc, io, base, app_dir, include_extra)) continue;
        const rel_ex = std.mem.trimStart(u8, app_dir[ex_root.len..], "/");
        const group = std.fs.path.dirname(rel_ex) orelse "";
        if (group.len == 0 or std.mem.startsWith(u8, group, "shared")) continue;
        const rel_dir = std.mem.trimStart(u8, app_dir[repo_root.len..], "/");
        if (seen.contains(rel_dir)) continue;
        try seen.put(rel_dir, {});
        const name = std.fs.path.basename(app_dir);
        const g_col = try replaceSlashesColons(alloc, group);
        try out.append(alloc, .{
            .name = name,
            .group = group,
            .rel_dir = rel_dir,
            .id = try std.fmt.allocPrint(alloc, "{s}::{s}", .{ g_col, name }),
        });
    }

    return out.items;
}

pub fn parseSmokeApps(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) !std.StringHashMap([][]const u8) {
    var map = std.StringHashMap([][]const u8).init(alloc);
    var ek_list: std.ArrayList([]const u8) = .empty;
    var fpb8_list: std.ArrayList([]const u8) = .empty;
    var fpb4_list: std.ArrayList([]const u8) = .empty;

    const ex_root = try std.fs.path.join(alloc, &.{ repo_root, "examples" });
    var files: std.ArrayList([]const u8) = .empty;
    if (fs_util.dirExists(io, ex_root)) {
        try fs_util.collectFilesRecursive(alloc, io, ex_root, &.{ "build", "zig-out", ".zig-cache" }, &files);
    }
    for (files.items) |fp| {
        if (!std.mem.eql(u8, std.fs.path.basename(fp), "verify.zon")) continue;
        const text = fs_util.readFileAlloc(alloc, io, fp, 256 * 1024) catch continue;
        if (std.mem.indexOf(u8, text, ".exclude =") != null) continue;
        if (std.mem.indexOf(u8, text, ".enabled = false") != null) continue;
        const app_dir = std.fs.path.dirname(fp) orelse continue;
        const app_name = try alloc.dupe(u8, std.fs.path.basename(app_dir));
        if (std.mem.indexOf(u8, text, "\"ek-ra8d2\"") != null) {
            try ek_list.append(alloc, app_name);
        } else if (std.mem.indexOf(u8, text, "\"fpb-ra8e1\"") != null) {
            try fpb8_list.append(alloc, app_name);
        } else if (std.mem.indexOf(u8, text, "\"fpb-ra4t1\"") != null) {
            try fpb4_list.append(alloc, app_name);
        }
    }
    try map.put("ek-ra8d2", if (ek_list.items.len > 0) ek_list.items else try alloc.dupe([]const u8, &.{"blink"}));
    try map.put("fpb-ra8e1", if (fpb8_list.items.len > 0) fpb8_list.items else try alloc.dupe([]const u8, &.{"blink_fpb_ra8e1"}));
    try map.put("fpb-ra4t1", if (fpb4_list.items.len > 0) fpb4_list.items else try alloc.dupe([]const u8, &.{"blink_fpb_ra4t1"}));
    return map;
}

fn findUniqueAppId(alloc: std.mem.Allocator, apps_list: []const AppEntry, selector: []const u8) ![]const u8 {
    const query = try replaceSlashesColons(alloc, selector);
    for (apps_list) |a| {
        if (std.mem.eql(u8, a.id, query)) return a.id;
    }
    var short: ?[]const u8 = null;
    for (apps_list) |a| {
        if (std.mem.eql(u8, a.name, query)) {
            if (short != null) return error.AmbiguousAppSelector;
            short = a.id;
        }
    }
    if (short) |s| return s;
    return error.UnknownAppSelector;
}

pub fn computePartition(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) !BuildPartition {
    const cmake_apps = try findApps(alloc, io, repo_root, false);
    const all_apps = try findApps(alloc, io, repo_root, true);
    var rel_to_id = std.StringHashMap([]const u8).init(alloc);
    for (all_apps) |a| try rel_to_id.put(a.rel_dir, a.id);

    var matrix_set = std.StringHashMap(void).init(alloc);
    for (cmake_apps) |a| {
        try matrix_set.put(a.id, {});
    }
    if (matrix_set.count() == 0) return error.EmptyMatrix;

    const smoke_map = try parseSmokeApps(alloc, io, repo_root);
    const cfg_path = try std.fs.path.join(alloc, &.{ repo_root, "ci/ci-config.json" });

    var ek_smoke = std.StringHashMap(void).init(alloc);
    for (smoke_map.get("ek-ra8d2").?) |s| {
        const id = try findUniqueAppId(alloc, all_apps, s);
        if (!matrix_set.contains(id)) return error.SmokeMissingFromMatrix;
        try ek_smoke.put(id, {});
    }

    const ek_hil_m = try ci_config.resolveBoardHil(alloc, io, cfg_path, repo_root, "ek-ra8d2", null);
    var ek_hil_mat = std.StringHashMap(void).init(alloc);
    var ek_extra: std.ArrayList([]const u8) = .empty;
    for (ek_hil_m.cases) |c| {
        const id = rel_to_id.get(c.id) orelse return error.MissingHilApp;
        if (matrix_set.contains(id)) {
            try ek_hil_mat.put(id, {});
        } else {
            try ek_extra.append(alloc, id);
        }
    }

    var ek_union = std.StringHashMap(void).init(alloc);
    var overlap: usize = 0;
    var sm_it = ek_smoke.keyIterator();
    while (sm_it.next()) |k| try ek_union.put(k.*, {});
    var hm_it = ek_hil_mat.keyIterator();
    while (hm_it.next()) |k| {
        if (ek_smoke.contains(k.*)) overlap += 1;
        try ek_union.put(k.*, {});
    }

    var fpb_set = std.StringHashMap(void).init(alloc);
    for (fpb_boards) |board| {
        for (smoke_map.get(board).?) |s| {
            const id = try findUniqueAppId(alloc, all_apps, s);
            if (!matrix_set.contains(id) or ek_union.contains(id)) return error.FpbPartitionError;
            try fpb_set.put(id, {});
        }
        const fm = try ci_config.resolveBoardHil(alloc, io, cfg_path, repo_root, board, null);
        for (fm.cases) |c| {
            const id = rel_to_id.get(c.id) orelse return error.MissingHilApp;
            if (!matrix_set.contains(id) or ek_union.contains(id)) return error.FpbPartitionError;
            try fpb_set.put(id, {});
        }
    }

    var rem: std.ArrayList([]const u8) = .empty;
    var mat_it = matrix_set.keyIterator();
    while (mat_it.next()) |k| {
        if (!ek_union.contains(k.*) and !fpb_set.contains(k.*)) {
            try rem.append(alloc, k.*);
        }
    }

    var ek_u_list: std.ArrayList([]const u8) = .empty;
    var eu_it = ek_union.keyIterator();
    while (eu_it.next()) |k| try ek_u_list.append(alloc, k.*);

    var fpb_list: std.ArrayList([]const u8) = .empty;
    var fl_it = fpb_set.keyIterator();
    while (fl_it.next()) |k| try fpb_list.append(alloc, k.*);

    fs_util.sortStrings(ek_u_list.items);
    fs_util.sortStrings(ek_extra.items);
    fs_util.sortStrings(fpb_list.items);
    fs_util.sortStrings(rem.items);

    return .{
        .ek_ra8d2_matrix = ek_u_list.items,
        .ek_ra8d2_extra = ek_extra.items,
        .fpb_matrix = fpb_list.items,
        .build_cross_remainder = rem.items,
        .matrix_count = matrix_set.count(),
        .ek_smoke_count = ek_smoke.count(),
        .ek_hil_total_count = ek_hil_m.cases.len,
        .ek_hil_matrix_count = ek_hil_mat.count(),
        .overlap_count = overlap,
    };
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    default_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    var summary = false;
    var nul_sep = false;
    var set_name: ?[]const u8 = null;
    var repo_root = default_root;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--selftest")) return try runSelftest(alloc, io, default_root, stdout, stderr);
        if (std.mem.eql(u8, a, "--summary")) summary = true else if (std.mem.eql(u8, a, "--nul")) nul_sep = true else if (std.mem.eql(u8, a, "--set") and i + 1 < args.len) {
            i += 1;
            set_name = args[i];
        } else if (std.mem.eql(u8, a, "--repo-root") and i + 1 < args.len) {
            i += 1;
            repo_root = args[i];
        }
    }
    if (!summary and set_name == null) {
        try stderr.writeAll("usage: ra8_ci_tools partition <--summary | --set NAME> [--nul]\n");
        try stderr.flush();
        return 2;
    }
    const p = computePartition(alloc, io, repo_root) catch |e| {
        try stderr.print("partition error: {s}\n", .{@errorName(e)});
        try stderr.flush();
        return 1;
    };
    if (summary) {
        try stdout.print(
            \\{{
            \\  "counts": {{
            \\    "matrix": {d},
            \\    "ek_smoke": {d},
            \\    "ek_hil_total": {d},
            \\    "ek_hil_matrix": {d},
            \\    "ek_hil_extra": {d},
            \\    "overlap": {d},
            \\    "ek_union": {d},
            \\    "fpb": {d},
            \\    "remainder": {d}
            \\  }},
            \\  "ek_ra8d2_extra": [
        , .{
            p.matrix_count,
            p.ek_smoke_count,
            p.ek_hil_total_count,
            p.ek_hil_matrix_count,
            p.ek_ra8d2_extra.len,
            p.overlap_count,
            p.ek_ra8d2_matrix.len,
            p.fpb_matrix.len,
            p.build_cross_remainder.len,
        });
        for (p.ek_ra8d2_extra, 0..) |item, idx| {
            if (idx > 0) try stdout.writeAll(", ");
            try stdout.writeAll("\n    ");
            try fs_util.writeJsonString(stdout, item);
        }
        if (p.ek_ra8d2_extra.len > 0) try stdout.writeByte('\n');
        try stdout.writeAll("  ]\n}\n");
        try stdout.flush();
        return 0;
    }

    const items = if (std.mem.eql(u8, set_name.?, "ek-ra8d2-matrix"))
        p.ek_ra8d2_matrix
    else if (std.mem.eql(u8, set_name.?, "ek-ra8d2-extra"))
        p.ek_ra8d2_extra
    else if (std.mem.eql(u8, set_name.?, "fpb-matrix"))
        p.fpb_matrix
    else if (std.mem.eql(u8, set_name.?, "build-cross-remainder"))
        p.build_cross_remainder
    else {
        try stderr.print("partition: unknown set '{s}'\n", .{set_name.?});
        try stderr.flush();
        return 2;
    };

    const sep: u8 = if (nul_sep) 0 else '\n';
    for (items) |id| {
        try stdout.writeAll(id);
        try stdout.writeByte(sep);
    }
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const p = try computePartition(alloc, io, repo_root);
    if (p.ek_ra8d2_matrix.len + p.fpb_matrix.len + p.build_cross_remainder.len != p.matrix_count) {
        try stderr.writeAll("FAIL partition selftest: union != matrix\n");
        try stderr.flush();
        return 1;
    }
    try stdout.print("ra8_ci_tools partition --selftest: PASS (matrix={d}, ek_union={d}, fpb={d}, rem={d})\n", .{
        p.matrix_count, p.ek_ra8d2_matrix.len, p.fpb_matrix.len, p.build_cross_remainder.len,
    });
    try stdout.flush();
    return 0;
}
