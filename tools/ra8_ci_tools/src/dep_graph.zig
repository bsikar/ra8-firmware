//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig repository build and dependency graph parser for CI target
//! selection (app.zon, build.zig.zon, build.zig, and tests/).

const std = @import("std");
const fs_util = @import("fs_util.zig");
const partition = @import("partition.zig");

const universal_app_modules = [_][]const u8{
    "libs/core/fw_core",
    "libs/hal/ra8_hal",
    "libs/drivers/ra8_usb_pal",
    "libs/net/ra8_net_pal",
    "libs/security/fw_secure_app",
    "libs/security/ra8_nsc",
    "libs/core/if",
    "libs/hal/if_ra8_cgc",
    "libs/hal/if_ra8_gpt",
};

pub const ExampleSpec = struct {
    name: []const u8,
    board: []const u8,
    rel_dir: []const u8,
    libs: std.StringHashMap(void),
    extra_srcs: std.StringHashMap(void),
};

pub const TestTargetSpec = struct {
    cmake_target: []const u8,
    ctest_names: std.StringHashMap(void),
    source_paths: std.StringHashMap(void),
    modules: std.StringHashMap(void),
};

pub const RepoGraph = struct {
    repo_root: []const u8,
    modules: std.StringHashMap(void),
    header_to_modules: std.StringHashMap(std.StringHashMap(void)),
    module_rdeps: std.StringHashMap(std.StringHashMap(void)),
    examples_by_dir: std.StringHashMap(ExampleSpec),
    examples_by_name: std.StringHashMap(ExampleSpec),
    smoke_apps: std.StringHashMap([][]const u8),
    test_targets: std.StringHashMap(TestTargetSpec),
    source_to_tests: std.StringHashMap(std.StringHashMap(void)),
    module_to_tests: std.StringHashMap(std.StringHashMap(void)),
};

fn addToSetMap(alloc: std.mem.Allocator, map: *std.StringHashMap(std.StringHashMap(void)), key: []const u8, val: []const u8) !void {
    const gop = try map.getOrPut(key);
    if (!gop.found_existing) gop.value_ptr.* = std.StringHashMap(void).init(alloc);
    try gop.value_ptr.put(val, {});
}

const lib_domain_roots = [_][]const u8{
    "libs/core",
    "libs/os",
    "libs/drivers",
    "libs/boards",
    "libs/hal",
    "libs/codecs",
    "libs/net",
    "libs/security",
};

fn resolveModuleName(alloc: std.mem.Allocator, modules: *const std.StringHashMap(void), name: []const u8) !?[]const u8 {
    for (lib_domain_roots) |parent| {
        const cand = try std.fmt.allocPrint(alloc, "{s}/{s}", .{ parent, name });
        if (modules.contains(cand)) return cand;
    }
    return null;
}

pub fn parseZonStringField(text: []const u8, field: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (!std.mem.startsWith(u8, line, ".")) continue;
        const eq = std.mem.indexOfScalar(u8, line, '=') orelse continue;
        const key = std.mem.trim(u8, line[1..eq], " \t");
        if (!std.mem.eql(u8, key, field)) continue;
        const val = std.mem.trim(u8, line[eq + 1 ..], " \t,");
        if (val.len >= 2 and val[0] == '"' and val[val.len - 1] == '"') return val[1 .. val.len - 1];
    }
    return null;
}

pub fn parseZonStringList(alloc: std.mem.Allocator, text: []const u8, field: []const u8) ![][]const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, ".")) |dot| {
        const after_dot = text[dot + 1 ..];
        if (!std.mem.startsWith(u8, after_dot, field)) {
            pos = dot + 1;
            continue;
        }
        var cur = std.mem.trimStart(u8, after_dot[field.len..], " \t");
        if (!std.mem.startsWith(u8, cur, "=")) {
            pos = dot + 1;
            continue;
        }
        cur = std.mem.trimStart(u8, cur[1..], " \t");
        if (!std.mem.startsWith(u8, cur, ".{")) {
            pos = dot + 1;
            continue;
        }
        const open_brace = std.mem.indexOfScalarPos(u8, text, dot, '{') orelse break;
        var i = open_brace + 1;
        var depth: usize = 1;
        var in_quotes = false;
        var q_start: usize = 0;
        while (i < text.len and depth > 0) : (i += 1) {
            const ch = text[i];
            if (ch == '"' and (i == 0 or text[i - 1] != '\\')) {
                if (!in_quotes) {
                    in_quotes = true;
                    q_start = i + 1;
                } else {
                    in_quotes = false;
                    if (depth == 1) try out.append(alloc, text[q_start..i]);
                }
            } else if (!in_quotes) {
                if (ch == '{') depth += 1 else if (ch == '}') depth -= 1;
            }
        }
        break;
    }
    return try out.toOwnedSlice(alloc);
}

fn parseIncludes(alloc: std.mem.Allocator, io: std.Io, path: []const u8) ![][]const u8 {
    const text = fs_util.readFileAlloc(alloc, io, path, 2 * 1024 * 1024) catch return &.{};
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const t = std.mem.trimStart(u8, raw, " \t");
        if (!std.mem.startsWith(u8, t, "#")) continue;
        const after_hash = std.mem.trimStart(u8, t[1..], " \t");
        if (!std.mem.startsWith(u8, after_hash, "include")) continue;
        const rest = std.mem.trimStart(u8, after_hash["include".len..], " \t");
        if (rest.len < 3) continue;
        const close_ch: u8 = if (rest[0] == '<') '>' else if (rest[0] == '"') '"' else continue;
        const end = std.mem.indexOfScalarPos(u8, rest, 1, close_ch) orelse continue;
        try out.append(alloc, try alloc.dupe(u8, std.fs.path.basename(rest[1..end])));
    }
    return out.items;
}

fn ensureCtest(alloc: std.mem.Allocator, reg: *RepoGraph, target: []const u8, ctest: []const u8) !void {
    const gop = try reg.test_targets.getOrPut(target);
    if (!gop.found_existing) {
        gop.value_ptr.* = .{
            .cmake_target = target,
            .ctest_names = std.StringHashMap(void).init(alloc),
            .source_paths = std.StringHashMap(void).init(alloc),
            .modules = std.StringHashMap(void).init(alloc),
        };
    }
    try gop.value_ptr.ctest_names.put(ctest, {});
}

fn registerSource(alloc: std.mem.Allocator, io: std.Io, reg: *RepoGraph, aux_hdrs: *const std.StringHashMap(std.ArrayList([]const u8)), target: []const u8, rel_src: []const u8) !void {
    const gop = try reg.test_targets.getOrPut(target);
    if (!gop.found_existing) {
        gop.value_ptr.* = .{
            .cmake_target = target,
            .ctest_names = std.StringHashMap(void).init(alloc),
            .source_paths = std.StringHashMap(void).init(alloc),
            .modules = std.StringHashMap(void).init(alloc),
        };
    }
    try gop.value_ptr.source_paths.put(rel_src, {});
    try addToSetMap(alloc, &reg.source_to_tests, rel_src, target);
    const abs_src = try std.fs.path.join(alloc, &.{ reg.repo_root, rel_src });
    if (!fs_util.fileExists(io, abs_src)) return;

    var pending: std.ArrayList([]const u8) = .empty;
    try pending.appendSlice(alloc, try parseIncludes(alloc, io, abs_src));
    var seen_hdrs = std.StringHashMap(void).init(alloc);
    while (pending.pop()) |hdr| {
        if (seen_hdrs.contains(hdr)) continue;
        try seen_hdrs.put(hdr, {});
        if (reg.header_to_modules.get(hdr)) |mods| {
            var it = mods.keyIterator();
            while (it.next()) |m| {
                try gop.value_ptr.modules.put(m.*, {});
                try addToSetMap(alloc, &reg.module_to_tests, m.*, target);
            }
        }
        if (aux_hdrs.get(hdr)) |hpaths| {
            for (hpaths.items) |hp| {
                for (try parseIncludes(alloc, io, hp)) |nh| {
                    if (!seen_hdrs.contains(nh)) try pending.append(alloc, nh);
                }
            }
        }
    }
}

pub fn buildRepoGraph(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) !RepoGraph {
    var graph = RepoGraph{
        .repo_root = repo_root,
        .modules = std.StringHashMap(void).init(alloc),
        .header_to_modules = std.StringHashMap(std.StringHashMap(void)).init(alloc),
        .module_rdeps = std.StringHashMap(std.StringHashMap(void)).init(alloc),
        .examples_by_dir = std.StringHashMap(ExampleSpec).init(alloc),
        .examples_by_name = std.StringHashMap(ExampleSpec).init(alloc),
        .smoke_apps = try partition.parseSmokeApps(alloc, io, repo_root),
        .test_targets = std.StringHashMap(TestTargetSpec).init(alloc),
        .source_to_tests = std.StringHashMap(std.StringHashMap(void)).init(alloc),
        .module_to_tests = std.StringHashMap(std.StringHashMap(void)).init(alloc),
    };

    var own_headers = std.StringHashMap(std.StringHashMap(void)).init(alloc);
    for (lib_domain_roots) |parent| {
        const base = try std.fs.path.join(alloc, &.{ repo_root, parent });
        var dir = std.Io.Dir.cwd().openDir(io, base, .{ .iterate = true }) catch continue;
        defer dir.close(io);
        var it = dir.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind != .directory) continue;
            if (std.mem.eql(u8, entry.name, "third_party") or std.mem.eql(u8, entry.name, "README.md")) continue;
            const rel = try std.fmt.allocPrint(alloc, "{s}/{s}", .{ parent, entry.name });
            try graph.modules.put(rel, {});

            const mod_dir = try std.fs.path.join(alloc, &.{ repo_root, rel });
            var hdrs = std.StringHashMap(void).init(alloc);
            for ([_][]const u8{ "inc", "src" }) |sub| {
                const sub_dir = try std.fs.path.join(alloc, &.{ mod_dir, sub });
                var sub_files: std.ArrayList([]const u8) = .empty;
                try fs_util.collectFilesRecursive(alloc, io, sub_dir, &.{"build"}, &sub_files);
                for (sub_files.items) |f| {
                    if (!std.mem.endsWith(u8, f, ".h")) continue;
                    const bn = try alloc.dupe(u8, std.fs.path.basename(f));
                    try hdrs.put(bn, {});
                    try addToSetMap(alloc, &graph.header_to_modules, bn, rel);
                }
            }
            try own_headers.put(rel, hdrs);

            const bzig = try std.fs.path.join(alloc, &.{ mod_dir, "build.zig" });
            if (fs_util.fileExists(io, bzig)) {
                const mod_name = std.fs.path.basename(rel);
                const ctgt = try std.fmt.allocPrint(alloc, "{s}_zig_library", .{mod_name});
                const cname = try std.fmt.allocPrint(alloc, "{s}_zig_tests", .{mod_name});
                try ensureCtest(alloc, &graph, ctgt, cname);
                if (graph.test_targets.getPtr(ctgt)) |tgt| {
                    try tgt.modules.put(rel, {});
                }
                try addToSetMap(alloc, &graph.module_to_tests, rel, ctgt);
            }
        }
    }

    var mod_it = graph.modules.keyIterator();
    while (mod_it.next()) |mp| {
        const mod = mp.*;
        const mod_dir = try std.fs.path.join(alloc, &.{ repo_root, mod });
        var deps = std.StringHashMap(void).init(alloc);
        const zon_p = try std.fs.path.join(alloc, &.{ mod_dir, "build.zig.zon" });
        if (fs_util.readFileAlloc(alloc, io, zon_p, 512 * 1024)) |ztxt| {
            var pos: usize = 0;
            while (std.mem.indexOfPos(u8, ztxt, pos, ".path")) |hit| {
                const eq = std.mem.indexOfScalarPos(u8, ztxt, hit + 5, '=') orelse break;
                const q1 = std.mem.indexOfScalarPos(u8, ztxt, eq + 1, '"') orelse break;
                const q2 = std.mem.indexOfScalarPos(u8, ztxt, q1 + 1, '"') orelse break;
                const dep_name = std.fs.path.basename(ztxt[q1 + 1 .. q2]);
                if (try resolveModuleName(alloc, &graph.modules, dep_name)) |dm| {
                    if (!std.mem.eql(u8, dm, mod)) try deps.put(dm, {});
                }
                pos = q2 + 1;
            }
        } else |_| {}

        var src_files: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, mod_dir, &.{ "build", "tests" }, &src_files);
        for (src_files.items) |sf| {
            if (!(std.mem.endsWith(u8, sf, ".c") or std.mem.endsWith(u8, sf, ".h") or std.mem.endsWith(u8, sf, ".cpp") or std.mem.endsWith(u8, sf, ".cc"))) continue;
            for (try parseIncludes(alloc, io, sf)) |hn| {
                if (own_headers.get(mod)) |oh| {
                    if (oh.contains(hn)) continue;
                }
                if (graph.header_to_modules.get(hn)) |hm| {
                    var hit = hm.keyIterator();
                    while (hit.next()) |dm| {
                        if (!std.mem.eql(u8, dm.*, mod)) try deps.put(dm.*, {});
                    }
                }
            }
        }
        var dep_it = deps.keyIterator();
        while (dep_it.next()) |dp| try addToSetMap(alloc, &graph.module_rdeps, dp.*, mod);
    }

    const ex_root = try std.fs.path.join(alloc, &.{ repo_root, "examples" });
    var ex_files: std.ArrayList([]const u8) = .empty;
    try fs_util.collectFilesRecursive(alloc, io, ex_root, &.{"build"}, &ex_files);
    for (ex_files.items) |f| {
        if (!std.mem.eql(u8, std.fs.path.basename(f), "app.zon")) continue;
        const app_dir = std.fs.path.dirname(f) orelse continue;
        if (app_dir.len < repo_root.len) continue;
        const rel_dir = std.mem.trimStart(u8, app_dir[repo_root.len..], "/");
        if (std.mem.indexOf(u8, rel_dir, "/_unsupported/") != null or std.mem.startsWith(u8, rel_dir, "examples/_unsupported/")) continue;
        const txt = fs_util.readFileAlloc(alloc, io, f, 512 * 1024) catch continue;

        const ex_name = parseZonStringField(txt, "name") orelse std.fs.path.basename(app_dir);
        const raw_board = parseZonStringField(txt, "board") orelse "ek_ra8d2";
        const board = try std.mem.replaceOwned(u8, alloc, raw_board, "_", "-");
        var ex_libs = std.StringHashMap(void).init(alloc);
        var extra_srcs = std.StringHashMap(void).init(alloc);

        for ([_][]const u8{ "libs", "off_target_libs", "zig_libraries" }) |list_key| {
            for (try parseZonStringList(alloc, txt, list_key)) |tok| {
                if (try resolveModuleName(alloc, &graph.modules, tok)) |rm| try ex_libs.put(rm, {});
            }
        }
        for (try parseZonStringList(alloc, txt, "extra_srcs")) |tok| {
            const cleaned_extra = std.mem.trimStart(u8, tok, "./");
            if (cleaned_extra.len > 0 and cleaned_extra[0] != '/') try extra_srcs.put(cleaned_extra, {});
        }
        for (universal_app_modules) |u| {
            if (graph.modules.contains(u)) try ex_libs.put(u, {});
        }
        const b_us = try std.mem.replaceOwned(u8, alloc, board, "-", "_");
        const bmod = try std.fmt.allocPrint(alloc, "libs/boards/ra8_board_{s}", .{b_us});
        if (graph.modules.contains(bmod)) try ex_libs.put(bmod, {});

        const exp_rules = [_]struct { triggers: []const []const u8, extras: []const []const u8 }{
            .{ .triggers = &.{"apps/shared_libs/fw_comic"}, .extras = &.{"unarch"} },
            .{ .triggers = &.{"apps/shared_libs/fw_epub"}, .extras = &.{"xml"} },
            .{ .triggers = &.{ "apps/shared_libs/fw_reflow", "apps/shared_libs/fw_rabook_compile" }, .extras = &.{ "fw_jpeg", "fw_gfx", "fw_imgdec", "fw_mem" } },
            .{ .triggers = &.{ "libs/drivers/fw_camera", "libs/ra8_io_bus" }, .extras = &.{ "ra8_io", "fw_jpeg" } },
        };
        for (exp_rules) |rule| {
            var hit = false;
            for (rule.triggers) |tr| {
                if (ex_libs.contains(tr)) {
                    hit = true;
                    break;
                }
            }
            if (hit) {
                for (rule.extras) |ex| {
                    if (try resolveModuleName(alloc, &graph.modules, ex)) |rm| try ex_libs.put(rm, {});
                }
            }
        }

        const spec = ExampleSpec{
            .name = try alloc.dupe(u8, ex_name),
            .board = board,
            .rel_dir = rel_dir,
            .libs = ex_libs,
            .extra_srcs = extra_srcs,
        };
        try graph.examples_by_dir.put(rel_dir, spec);
        try graph.examples_by_name.put(spec.name, spec);
    }

    var aux_hdrs = std.StringHashMap(std.ArrayList([]const u8)).init(alloc);
    for ([_][]const u8{ "examples", "apps/board" }) |p| {
        const dir_p = try std.fs.path.join(alloc, &.{ repo_root, p });
        var files: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, dir_p, &.{"build"}, &files);
        for (files.items) |f| {
            if (!std.mem.endsWith(u8, f, ".h")) continue;
            const bn = try alloc.dupe(u8, std.fs.path.basename(f));
            const gop = try aux_hdrs.getOrPut(bn);
            if (!gop.found_existing) gop.value_ptr.* = .empty;
            try gop.value_ptr.append(alloc, f);
        }
    }

    for ([_][]const u8{ "tests", "apps/board/stand_alone", "apps/shared_libs" }) |aroot| {
        const tdir = try std.fs.path.join(alloc, &.{ repo_root, aroot });
        var tfiles: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, tdir, &.{"build"}, &tfiles);
        for (tfiles.items) |tf| {
            const bn = std.fs.path.basename(tf);
            if (!std.mem.startsWith(u8, bn, "test_") or !std.mem.endsWith(u8, bn, ".c")) continue;
            if (tf.len < repo_root.len) continue;
            const rel = std.mem.trimStart(u8, tf[repo_root.len..], "/");
            if (!std.mem.eql(u8, aroot, "tests") and std.mem.indexOf(u8, rel, "/tests/src/") == null) continue;
            if (std.mem.eql(u8, aroot, "tests") and std.mem.indexOf(u8, rel, "/src/") == null) continue;
            const stem = bn[0 .. bn.len - 2];
            try ensureCtest(alloc, &graph, stem, stem);
            try registerSource(alloc, io, &graph, &aux_hdrs, stem, rel);
        }
    }

    if (fs_util.fileExists(io, try std.fs.path.join(alloc, &.{ repo_root, "tests/host/src/exfat_fs_test.c" }))) {
        try ensureCtest(alloc, &graph, "test_ra8_fs_exfat", "test_ra8_fs_exfat");
        try registerSource(alloc, io, &graph, &aux_hdrs, "test_ra8_fs_exfat", "tests/host/src/exfat_fs_test.c");
    }
    if (fs_util.dirExists(io, try std.fs.path.join(alloc, &.{ repo_root, "libs/boards/ra8_board_ra8p1" }))) {
        try ensureCtest(alloc, &graph, "ra8_board_ra8p1_prefixed_zig_library", "test_ra8_board_ra8p1_cov");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/boards/ra8_board_ra8p1", "ra8_board_ra8p1_prefixed_zig_library");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/boards/ra8_board_ra8p1", "test_ra8_board_ra8p1_cov");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/boards/ra8_board_ra8p1", "test_ra8_npu");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/boards/ra8_board_ra8p1", "test_ra8_npu_loader");
        try ensureCtest(alloc, &graph, "test_ra8_npu", "test_ra8_npu");
        try ensureCtest(alloc, &graph, "test_ra8_npu_loader", "test_ra8_npu_loader");
    }

    return graph;
}
