//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/ci/dep_graph.py: build the reverse-dependency graph of
//! modules (`libs/*`, `apps/shared_libs/*`), host tests, and EIL examples.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const partition = @import("partition.zig");

const universal_app_modules = [_][]const u8{
    "libs/ra8_core",
    "libs/ra8_hal",
    "libs/ra8_usb_pal",
    "libs/ra8_net_pal",
    "libs/ra8_secure_app",
    "libs/ra8_nsc",
    "libs/if",
    "libs/if_ra8_cgc",
    "libs/if_ra8_gpt",
};

const ra8_add_app_keywords = [_][]const u8{
    "AUX_SRCS",     "BOARD",           "BOOT_PROFILE",    "CPU1_IMAGE", "DESCRIPTION",
    "EXTRA_SRCS",   "LIBS",            "MRAM_LENGTH",     "NAME",       "NO_NSC",
    "NSC_SRCS",     "NS_INLINE_IMAGE", "OFF_TARGET_LIBS", "SRAM_TEXT",  "STACK_BYTES",
    "THREADX_HEAP", "USES",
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
    if (!gop.found_existing) {
        gop.value_ptr.* = std.StringHashMap(void).init(alloc);
    }
    try gop.value_ptr.put(val, {});
}

fn resolveModuleName(alloc: std.mem.Allocator, modules: *const std.StringHashMap(void), name: []const u8) !?[]const u8 {
    for ([_][]const u8{ "libs/", "apps/shared_libs/" }) |pfx| {
        const cand = try std.fmt.allocPrint(alloc, "{s}{s}", .{ pfx, name });
        if (modules.contains(cand)) return cand;
    }
    return null;
}

fn isKeyword(tok: []const u8) bool {
    for (ra8_add_app_keywords) |kw| {
        if (std.mem.eql(u8, tok, kw)) return true;
    }
    return false;
}

pub fn stripCmakeComments(alloc: std.mem.Allocator, text: []const u8) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var in_quotes = false;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        const ch = text[i];
        if (ch == '"' and (i == 0 or text[i - 1] != '\\')) {
            in_quotes = !in_quotes;
            try out.append(alloc, ch);
        } else if (ch == '#' and !in_quotes) {
            while (i < text.len and text[i] != '\n') : (i += 1) {}
            if (i < text.len) try out.append(alloc, '\n');
        } else {
            try out.append(alloc, ch);
        }
    }
    return out.toOwnedSlice(alloc);
}

fn extractCalls(alloc: std.mem.Allocator, clean: []const u8, func_name: []const u8) ![][][]const u8 {
    var calls: std.ArrayList([][]const u8) = .empty;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, clean, pos, func_name)) |idx| {
        if (idx > 0 and (std.ascii.isAlphanumeric(clean[idx - 1]) or clean[idx - 1] == '_')) {
            pos = idx + func_name.len;
            continue;
        }
        var cur = idx + func_name.len;
        while (cur < clean.len and std.ascii.isWhitespace(clean[cur])) : (cur += 1) {}
        if (cur >= clean.len or clean[cur] != '(') {
            pos = cur;
            continue;
        }
        cur += 1;
        const start = cur;
        var depth: usize = 1;
        var in_quotes = false;
        while (cur < clean.len and depth > 0) : (cur += 1) {
            const ch = clean[cur];
            if (ch == '"' and clean[cur - 1] != '\\') {
                in_quotes = !in_quotes;
            } else if (!in_quotes) {
                if (ch == '(') depth += 1 else if (ch == ')') depth -= 1;
            }
        }
        if (depth == 0) {
            const body = clean[start .. cur - 1];
            var toks: std.ArrayList([]const u8) = .empty;
            var bi: usize = 0;
            while (bi < body.len) {
                while (bi < body.len and std.ascii.isWhitespace(body[bi])) : (bi += 1) {}
                if (bi >= body.len) break;
                if (body[bi] == '"') {
                    bi += 1;
                    const ts = bi;
                    while (bi < body.len and body[bi] != '"') : (bi += 1) {}
                    try toks.append(alloc, body[ts..bi]);
                    if (bi < body.len) bi += 1;
                } else {
                    const ts = bi;
                    while (bi < body.len and !std.ascii.isWhitespace(body[bi])) : (bi += 1) {}
                    try toks.append(alloc, body[ts..bi]);
                }
            }
            try calls.append(alloc, toks.items);
        }
        pos = cur;
    }
    return calls.items;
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
        const inc = rest[1..end];
        try out.append(alloc, try alloc.dupe(u8, std.fs.path.basename(inc)));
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

fn registerSource(
    alloc: std.mem.Allocator,
    io: std.Io,
    reg: *RepoGraph,
    aux_hdrs: *const std.StringHashMap(std.ArrayList([]const u8)),
    target: []const u8,
    rel_src: []const u8,
) !void {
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
    while (pending.items.len > 0) {
        const hdr = pending.pop().?;
        if (seen_hdrs.contains(hdr)) continue;
        try seen_hdrs.put(hdr, {});
        if (reg.header_to_modules.get(hdr)) |mods| {
            var it = mods.keyIterator();
            while (it.next()) |m| {
                try gop.value_ptr.modules.put(m.*, {});
                try addToSetMap(alloc, &reg.module_to_tests, m.*, target);
            }
        }
        if (aux_hdrs.get(hdr)) |alist| {
            for (alist.items) |ah| {
                try pending.appendSlice(alloc, try parseIncludes(alloc, io, ah));
            }
        }
    }
}

fn normalizeCmakePath(alloc: std.mem.Allocator, repo_root: []const u8, raw: []const u8) !?[]const u8 {
    var cleaned = std.mem.trim(u8, raw, " \t\r\n\"");
    if (std.mem.indexOf(u8, cleaned, "${FW_ROOT}/")) |idx| {
        cleaned = cleaned[idx + "${FW_ROOT}/".len ..];
    } else if (std.mem.indexOf(u8, cleaned, "${CMAKE_CURRENT_SOURCE_DIR}/")) |idx| {
        const sfx = cleaned[idx + "${CMAKE_CURRENT_SOURCE_DIR}/".len ..];
        if (std.mem.startsWith(u8, sfx, "../")) {
            cleaned = sfx[3..];
        } else {
            return try std.fmt.allocPrint(alloc, "tests/{s}", .{sfx});
        }
    } else return null;
    const joined = try std.fs.path.join(alloc, &.{ repo_root, cleaned });
    const norm = try fs_util.normalizeSlashes(alloc, joined);
    _ = norm;
    return try alloc.dupe(u8, std.mem.trimStart(u8, cleaned, "./"));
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
    for ([_][]const u8{ "libs", "apps/shared_libs" }) |parent| {
        const base = try std.fs.path.join(alloc, &.{ repo_root, parent });
        var dir = std.Io.Dir.cwd().openDir(io, base, .{ .iterate = true }) catch continue;
        defer dir.close(io);
        var it = dir.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind != .directory) continue;
            if (std.mem.eql(u8, entry.name, "third_party") or std.mem.eql(u8, entry.name, "README.md")) continue;
            const rel = try std.fmt.allocPrint(alloc, "{s}/{s}", .{ parent, entry.name });
            try graph.modules.put(rel, {});
            var own = std.StringHashMap(void).init(alloc);
            for ([_][]const u8{ "inc", "src" }) |sub| {
                const sub_dir = try std.fs.path.join(alloc, &.{ repo_root, rel, sub });
                var files: std.ArrayList([]const u8) = .empty;
                try fs_util.collectFilesRecursive(alloc, io, sub_dir, &.{"build"}, &files);
                for (files.items) |p| {
                    if (!std.mem.endsWith(u8, p, ".h")) continue;
                    const hn = try alloc.dupe(u8, std.fs.path.basename(p));
                    try own.put(hn, {});
                    try addToSetMap(alloc, &graph.header_to_modules, hn, rel);
                }
            }
            try own_headers.put(rel, own);
        }
    }

    // Build module reverse dependencies via build.zig.zon paths, CMake libs/<name>, and #include headers.
    var mod_it = graph.modules.keyIterator();
    while (mod_it.next()) |mp| {
        const mod = mp.*;
        try graph.module_rdeps.put(mod, std.StringHashMap(void).init(alloc));
    }
    mod_it = graph.modules.keyIterator();
    while (mod_it.next()) |mp| {
        const mod = mp.*;
        const mod_dir = try std.fs.path.join(alloc, &.{ repo_root, mod });
        const own = own_headers.get(mod).?;
        var deps = std.StringHashMap(void).init(alloc);

        const zon_p = try std.fs.path.join(alloc, &.{ mod_dir, "build.zig.zon" });
        if (fs_util.readFileAlloc(alloc, io, zon_p, 256 * 1024)) |ztxt| {
            var pos: usize = 0;
            while (std.mem.indexOfPos(u8, ztxt, pos, ".path")) |idx| {
                pos = idx + 5;
                var cur = pos;
                while (cur < ztxt.len and (ztxt[cur] == ' ' or ztxt[cur] == '=' or ztxt[cur] == '\t')) : (cur += 1) {}
                if (cur < ztxt.len and ztxt[cur] == '"') {
                    cur += 1;
                    const end = std.mem.indexOfScalarPos(u8, ztxt, cur, '"') orelse continue;
                    const rel_dep = ztxt[cur..end];
                    // Normalize relative `../../libs/foo` or `../foo` against mod
                    var resolved = try std.fs.path.resolve(alloc, &.{ repo_root, mod, rel_dep });
                    if (std.mem.startsWith(u8, resolved, repo_root)) {
                        resolved = @constCast(std.mem.trimStart(u8, resolved[repo_root.len..], "/"));
                    }
                    if (graph.modules.contains(resolved) and !std.mem.eql(u8, resolved, mod)) {
                        try deps.put(resolved, {});
                    }
                }
            }
        } else |_| {}

        const cmake_p = try std.fs.path.join(alloc, &.{ mod_dir, "CMakeLists.txt" });
        if (fs_util.readFileAlloc(alloc, io, cmake_p, 512 * 1024)) |ctxt| {
            const clean = try stripCmakeComments(alloc, ctxt);
            var pos: usize = 0;
            while (std.mem.indexOfPos(u8, clean, pos, "libs/")) |idx| {
                var end = idx + 5;
                while (end < clean.len and (std.ascii.isAlphanumeric(clean[end]) or clean[end] == '_')) : (end += 1) {}
                const lib_name = clean[idx + 5 .. end];
                if (try resolveModuleName(alloc, &graph.modules, lib_name)) |target_m| {
                    if (!std.mem.eql(u8, target_m, mod)) try deps.put(target_m, {});
                }
                pos = end;
            }
        } else |_| {}

        var src_files: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, mod_dir, &.{ "tests", "build" }, &src_files);
        for (src_files.items) |sf| {
            if (!std.mem.endsWith(u8, sf, ".h") and !std.mem.endsWith(u8, sf, ".c") and
                !std.mem.endsWith(u8, sf, ".cpp") and !std.mem.endsWith(u8, sf, ".cc")) continue;
            for (try parseIncludes(alloc, io, sf)) |hn| {
                if (own.contains(hn)) continue;
                if (graph.header_to_modules.get(hn)) |tmods| {
                    var tm_it = tmods.keyIterator();
                    while (tm_it.next()) |tm| {
                        if (!std.mem.eql(u8, tm.*, mod)) try deps.put(tm.*, {});
                    }
                }
            }
        }

        var dep_it = deps.keyIterator();
        while (dep_it.next()) |dp| try addToSetMap(alloc, &graph.module_rdeps, dp.*, mod);
    }

    // Collect examples
    const ex_root = try std.fs.path.join(alloc, &.{ repo_root, "examples" });
    var ex_files: std.ArrayList([]const u8) = .empty;
    try fs_util.collectFilesRecursive(alloc, io, ex_root, &.{"build"}, &ex_files);
    for (ex_files.items) |f| {
        if (!std.mem.eql(u8, std.fs.path.basename(f), "CMakeLists.txt")) continue;
        const app_dir = std.fs.path.dirname(f) orelse continue;
        const rel_dir = std.mem.trimStart(u8, app_dir[repo_root.len..], "/");
        if (std.mem.indexOf(u8, rel_dir, "/_unsupported/") != null or std.mem.startsWith(u8, rel_dir, "examples/_unsupported/")) continue;
        const txt = fs_util.readFileAlloc(alloc, io, f, 512 * 1024) catch continue;
        const clean = try stripCmakeComments(alloc, txt);
        const calls = try extractCalls(alloc, clean, "ra8_add_app");

        var ex_name: []const u8 = std.fs.path.basename(app_dir);
        var board: []const u8 = "ek-ra8d2";
        var ex_libs = std.StringHashMap(void).init(alloc);
        var extra_srcs = std.StringHashMap(void).init(alloc);

        if (calls.len > 0) {
            var cur: []const u8 = "";
            var got_name = false;
            for (calls[0]) |tok| {
                if (isKeyword(tok)) {
                    cur = tok;
                } else if (std.mem.eql(u8, cur, "NAME") and !got_name) {
                    ex_name = tok;
                    got_name = true;
                } else if (std.mem.eql(u8, cur, "BOARD")) {
                    board = try std.mem.replaceOwned(u8, alloc, tok, "_", "-");
                } else if (std.mem.eql(u8, cur, "LIBS") or std.mem.eql(u8, cur, "OFF_TARGET_LIBS")) {
                    if (try resolveModuleName(alloc, &graph.modules, tok)) |rm| try ex_libs.put(rm, {});
                } else if (std.mem.eql(u8, cur, "EXTRA_SRCS")) {
                    const no_d = try std.mem.replaceOwned(u8, alloc, tok, "${_d}/", "");
                    const cleaned_extra = std.mem.trimStart(u8, no_d, "./");
                    if (cleaned_extra.len > 0 and cleaned_extra[0] != '/') {
                        try extra_srcs.put(cleaned_extra, {});
                    }
                }
            }
            for (universal_app_modules) |u| {
                if (graph.modules.contains(u)) try ex_libs.put(u, {});
            }
            const b_us = try std.mem.replaceOwned(u8, alloc, board, "-", "_");
            const bmod = try std.fmt.allocPrint(alloc, "libs/ra8_board_{s}", .{b_us});
            if (graph.modules.contains(bmod)) try ex_libs.put(bmod, {});
            // Expand transitive app libs
            const exp_rules = [_]struct { triggers: []const []const u8, extras: []const []const u8 }{
                .{ .triggers = &.{"apps/shared_libs/comic"}, .extras = &.{"unarch"} },
                .{ .triggers = &.{"apps/shared_libs/epub"}, .extras = &.{"xml"} },
                .{ .triggers = &.{ "apps/shared_libs/reflow", "apps/shared_libs/rabook_compile" }, .extras = &.{ "ra8_jpeg", "ra8_gfx", "ra8_imgdec", "ra8_mem" } },
                .{ .triggers = &.{ "libs/ra8_camera", "libs/ra8_io_bus" }, .extras = &.{ "ra8_io", "ra8_jpeg" } },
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
        } else {
            const rel_ex = std.mem.trimStart(u8, rel_dir["examples/".len..], "/");
            const first_seg = std.mem.sliceTo(rel_ex, '/');
            board = try std.mem.replaceOwned(u8, alloc, first_seg, "_", "-");
            const src_dir = try std.fs.path.join(alloc, &.{ app_dir, "src" });
            var cfiles: std.ArrayList([]const u8) = .empty;
            try fs_util.collectFilesRecursive(alloc, io, src_dir, &.{"build"}, &cfiles);
            for (cfiles.items) |cf| {
                if (!std.mem.endsWith(u8, cf, ".c")) continue;
                for (try parseIncludes(alloc, io, cf)) |hn| {
                    if (graph.header_to_modules.get(hn)) |hm| {
                        var hit = hm.keyIterator();
                        while (hit.next()) |m| try ex_libs.put(m.*, {});
                    }
                }
            }
        }

        const spec = ExampleSpec{
            .name = try alloc.dupe(u8, ex_name),
            .board = board,
            .rel_dir = try alloc.dupe(u8, rel_dir),
            .libs = ex_libs,
            .extra_srcs = extra_srcs,
        };
        try graph.examples_by_dir.put(spec.rel_dir, spec);
        try graph.examples_by_name.put(spec.name, spec);
    }

    // Index auxiliary headers under examples/ and apps/board/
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

    // Parse tests/cmake/*.cmake
    var removed_srcs = std.StringHashMap(void).init(alloc);
    const cmake_dir = try std.fs.path.join(alloc, &.{ repo_root, "tests/cmake" });
    var cmake_files: std.ArrayList([]const u8) = .empty;
    try fs_util.collectFilesRecursive(alloc, io, cmake_dir, &.{"build"}, &cmake_files);
    for (cmake_files.items) |cf| {
        if (!std.mem.endsWith(u8, cf, ".cmake")) continue;
        const ctxt = fs_util.readFileAlloc(alloc, io, cf, 1024 * 1024) catch continue;
        const clean = try stripCmakeComments(alloc, ctxt);
        for (try extractCalls(alloc, clean, "ra8_add_zig_library")) |toks| {
            var zn: []const u8 = "";
            var zr: []const u8 = "";
            var cur: []const u8 = "";
            for (toks) |tok| {
                if (std.mem.eql(u8, tok, "NAME") or std.mem.eql(u8, tok, "ZIG_ROOT") or std.mem.eql(u8, tok, "LIBRARY_NAME") or std.mem.eql(u8, tok, "DEPENDS")) {
                    cur = tok;
                } else if (std.mem.eql(u8, cur, "NAME") and zn.len == 0) {
                    zn = tok;
                    cur = "";
                } else if (std.mem.eql(u8, cur, "ZIG_ROOT") and zr.len == 0) {
                    zr = (try normalizeCmakePath(alloc, repo_root, tok)) orelse "";
                    cur = "";
                }
            }
            if (zn.len > 0 and zr.len > 0) {
                const ctgt = try std.fmt.allocPrint(alloc, "{s}_zig_library", .{zn});
                const cname = try std.fmt.allocPrint(alloc, "{s}_zig_tests", .{zn});
                try ensureCtest(alloc, &graph, ctgt, cname);
                if (graph.modules.contains(zr)) {
                    try graph.test_targets.getPtr(ctgt).?.modules.put(zr, {});
                    try addToSetMap(alloc, &graph.module_to_tests, zr, ctgt);
                }
            }
        }
        if (std.mem.eql(u8, std.fs.path.basename(cf), "unit_tests.cmake")) {
            for (try extractCalls(alloc, clean, "list")) |toks| {
                if (toks.len >= 3 and std.mem.eql(u8, toks[0], "REMOVE_ITEM") and std.mem.eql(u8, toks[1], "RA8_TEST_SOURCES")) {
                    for (toks[2..]) |item| {
                        if (try normalizeCmakePath(alloc, repo_root, item)) |n| try removed_srcs.put(n, {});
                    }
                }
            }
        }
        for (try extractCalls(alloc, clean, "ra8_add_test")) |toks| {
            if (toks.len >= 2) {
                try ensureCtest(alloc, &graph, toks[0], toks[0]);
                if (try normalizeCmakePath(alloc, repo_root, toks[1])) |n| try registerSource(alloc, io, &graph, &aux_hdrs, toks[0], n);
            }
        }
        for (try extractCalls(alloc, clean, "add_executable")) |toks| {
            if (toks.len >= 2 and !std.mem.startsWith(u8, toks[0], "${") and !std.mem.eql(u8, toks[0], "test_reflow_v2")) {
                try ensureCtest(alloc, &graph, toks[0], toks[0]);
                for (toks[1..]) |st| {
                    if (try normalizeCmakePath(alloc, repo_root, st)) |n| try registerSource(alloc, io, &graph, &aux_hdrs, toks[0], n);
                }
            }
        }
        for (try extractCalls(alloc, clean, "target_sources")) |toks| {
            if (toks.len >= 3 and !std.mem.startsWith(u8, toks[0], "${") and !std.mem.eql(u8, toks[0], "test_reflow_v2")) {
                for (toks[1..]) |st| {
                    if (std.mem.eql(u8, st, "PRIVATE") or std.mem.eql(u8, st, "PUBLIC") or std.mem.eql(u8, st, "INTERFACE")) continue;
                    if (try normalizeCmakePath(alloc, repo_root, st)) |n| try registerSource(alloc, io, &graph, &aux_hdrs, toks[0], n);
                }
            }
        }
    }

    // Auto-glob tests/*/src/test_*.c, apps/board/stand_alone/*/tests/src/test_*.c, apps/shared_libs/*/tests/src/test_*.c
    for ([_][]const u8{ "tests", "apps/board/stand_alone", "apps/shared_libs" }) |aroot| {
        const tdir = try std.fs.path.join(alloc, &.{ repo_root, aroot });
        var tfiles: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, tdir, &.{"build"}, &tfiles);
        for (tfiles.items) |tf| {
            const bn = std.fs.path.basename(tf);
            if (!std.mem.startsWith(u8, bn, "test_") or !std.mem.endsWith(u8, bn, ".c")) continue;
            const rel = std.mem.trimStart(u8, tf[repo_root.len..], "/");
            if (!std.mem.eql(u8, aroot, "tests") and std.mem.indexOf(u8, rel, "/tests/src/") == null) continue;
            if (std.mem.eql(u8, aroot, "tests") and std.mem.indexOf(u8, rel, "/src/") == null) continue;
            if (removed_srcs.contains(rel)) continue;
            const stem = bn[0 .. bn.len - 2];
            try ensureCtest(alloc, &graph, stem, stem);
            try registerSource(alloc, io, &graph, &aux_hdrs, stem, rel);
        }
    }

    // Special suites
    if (fs_util.fileExists(io, try std.fs.path.join(alloc, &.{ repo_root, "tests/host/src/exfat_fs_test.c" }))) {
        try ensureCtest(alloc, &graph, "test_ra8_fs_exfat", "test_ra8_fs_exfat");
        try registerSource(alloc, io, &graph, &aux_hdrs, "test_ra8_fs_exfat", "tests/host/src/exfat_fs_test.c");
    }
    if (fs_util.dirExists(io, try std.fs.path.join(alloc, &.{ repo_root, "libs/ra8_board_ra8p1" }))) {
        try ensureCtest(alloc, &graph, "ra8_board_ra8p1_prefixed_zig_library", "test_ra8_board_ra8p1_cov");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/ra8_board_ra8p1", "ra8_board_ra8p1_prefixed_zig_library");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/ra8_board_ra8p1", "test_ra8_board_ra8p1_cov");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/ra8_board_ra8p1", "test_ra8_npu");
        try addToSetMap(alloc, &graph.module_to_tests, "libs/ra8_board_ra8p1", "test_ra8_npu_loader");
        try ensureCtest(alloc, &graph, "test_ra8_npu", "test_ra8_npu");
        try ensureCtest(alloc, &graph, "test_ra8_npu_loader", "test_ra8_npu_loader");
    }

    return graph;
}
