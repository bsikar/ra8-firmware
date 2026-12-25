// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Dependency-aware affected-target planner in Zig (RA8FW-1487).
//!
//! Replaces `scripts/ci/dep_graph.py`, `scripts/ci/select_affected.py`, and
//! `ctest_regex` for Zig host tests by parsing `libs/*` and
//! `apps/shared_libs/*` `build.zig` / `build.zig.zon` deps, Zig `@import()`
//! edges, and test sources directly in Zig.

const std = @import("std");

pub const Mode = enum {
    skip,
    scoped,
    full,

    pub fn asString(self: Mode) []const u8 {
        return switch (self) {
            .skip => "skip",
            .scoped => "scoped",
            .full => "full",
        };
    }
};

pub const Plan = struct {
    mode: Mode,
    run_host_tests: bool,
    affected_modules: []const []const u8,
    selected_tests: []const []const u8,
};

pub const RepoGraph = struct {
    modules: [][]const u8,
    header_to_modules: std.StringHashMap(std.ArrayList([]const u8)),
    module_rdeps: std.StringHashMap(std.ArrayList([]const u8)),
    source_to_tests: std.StringHashMap(std.ArrayList([]const u8)),
    module_to_tests: std.StringHashMap(std.ArrayList([]const u8)),
};

const full_exact_paths = [_][]const u8{
    ".zig-host-target.json",
    ".zig-test-contract.json",
    "build.zig",
    "build.zig.zon",
    "justfile",
    "tests/build.zig",
    "tests/build.zig.zon",
};

const full_prefixes = [_][]const u8{
    "libs/core/fw_arch_armv8m/",
    "libs/core/ra8_posix/",
    "tests/fixtures/",
    "tests/mocks/",
    "tests/support/",
    "tests/zig_build_graph/",
    "tests/zig_host/",
    "tools/zig_build/",
    "zig_build/",
    "libs/core/fw_core/",
    "libs/hal/ra8_hal/",
    "libs/core/if/",
};

const skip_exact_paths = [_][]const u8{
    "CHANGELOG.md",
    "LICENSE",
    "ROADMAP.md",
    "THIRD_PARTY_LICENSES.md",
};

const skip_prefixes = [_][]const u8{
    "docs/",
};

const fixture_test_prefixes = [_]struct { prefix: []const u8, tests: []const []const u8 }{
    .{ .prefix = "tools/mkbookimg/", .tests = &.{"test_ra8_mkbookimg_names"} },
};

pub fn normalizeRepoPath(raw: []const u8) []const u8 {
    var s = std.mem.trim(u8, raw, " \t\r\n");
    while (std.mem.startsWith(u8, s, "./")) {
        s = s[2..];
    }
    return s;
}

pub fn isSkipPath(path: []const u8) bool {
    for (skip_exact_paths) |p| {
        if (std.mem.eql(u8, path, p)) return true;
    }
    for (skip_prefixes) |pfx| {
        if (std.mem.startsWith(u8, path, pfx)) return true;
    }
    return std.mem.endsWith(u8, path, ".md");
}

pub fn isFullPath(path: []const u8) bool {
    for (full_exact_paths) |p| {
        if (std.mem.eql(u8, path, p)) return true;
    }
    for (full_prefixes) |pfx| {
        if (std.mem.startsWith(u8, path, pfx)) return true;
    }
    return false;
}

pub fn findOwningModule(path: []const u8, modules: []const []const u8) ?[]const u8 {
    for (modules) |mod| {
        if (std.mem.eql(u8, path, mod)) return mod;
        if (path.len > mod.len and std.mem.startsWith(u8, path, mod) and path[mod.len] == '/') {
            return mod;
        }
    }
    return null;
}

fn appendUnique(allocator: std.mem.Allocator, list: *std.ArrayList([]const u8), item: []const u8) !void {
    for (list.items) |existing| {
        if (std.mem.eql(u8, existing, item)) return;
    }
    try list.append(allocator, item);
}

fn addMapListItem(
    allocator: std.mem.Allocator,
    map: *std.StringHashMap(std.ArrayList([]const u8)),
    key: []const u8,
    val: []const u8,
) !void {
    const gop = try map.getOrPut(key);
    if (!gop.found_existing) {
        gop.value_ptr.* = .empty;
    }
    try appendUnique(allocator, gop.value_ptr, val);
}

/// Extract `#include "foo.h"` or `#include <foo.h>` header basenames from C/C++ source.
pub fn parseIncludeBasenames(allocator: std.mem.Allocator, text: []const u8) ![][]const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    errdefer out.deinit(allocator);

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trimStart(u8, raw_line, " \t");
        if (!std.mem.startsWith(u8, line, "#")) continue;
        const after_hash = std.mem.trimStart(u8, line[1..], " \t");
        if (!std.mem.startsWith(u8, after_hash, "include")) continue;
        const after_inc = std.mem.trimStart(u8, after_hash["include".len..], " \t");
        if (after_inc.len < 3) continue;
        const close_ch: u8 = switch (after_inc[0]) {
            '"' => '"',
            '<' => '>',
            else => continue,
        };
        const end = std.mem.indexOfScalarPos(u8, after_inc, 1, close_ch) orelse continue;
        const inc_path = after_inc[1..end];
        const base = std.fs.path.basename(inc_path);
        if (base.len > 0) try appendUnique(allocator, &out, base);
    }
    return out.toOwnedSlice(allocator);
}

/// Extract module names from `@import("mod_name")` calls in Zig source.
pub fn parseZigImports(allocator: std.mem.Allocator, text: []const u8) ![][]const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    errdefer out.deinit(allocator);

    const needle = "@import(";
    var cursor: usize = 0;
    while (std.mem.indexOfPos(u8, text, cursor, needle)) |hit| {
        cursor = hit + needle.len;
        const q1 = std.mem.indexOfScalarPos(u8, text, cursor, '"') orelse break;
        const q2 = std.mem.indexOfScalarPos(u8, text, q1 + 1, '"') orelse break;
        const between = std.mem.trim(u8, text[cursor..q1], " \t\r\n");
        cursor = q2 + 1;
        if (between.len != 0) continue;
        const name = text[q1 + 1 .. q2];
        if (name.len == 0 or std.mem.eql(u8, name, "std") or std.mem.eql(u8, name, "builtin") or std.mem.eql(u8, name, "root")) continue;
        if (std.mem.endsWith(u8, name, ".zig") or std.mem.indexOfScalar(u8, name, '/') != null) continue;
        try appendUnique(allocator, &out, name);
    }
    return out.toOwnedSlice(allocator);
}

fn findModuleByName(name: []const u8, modules: []const []const u8) ?[]const u8 {
    for (modules) |cand| {
        if (std.mem.eql(u8, std.fs.path.basename(cand), name)) return cand;
    }
    return null;
}

fn isZigTestFilePath(rel: []const u8) bool {
    const base = std.fs.path.basename(rel);
    if (!std.mem.endsWith(u8, base, ".zig")) return false;
    if (std.mem.eql(u8, base, "build.zig") or std.mem.eql(u8, base, "root.zig")) return false;
    if (std.mem.startsWith(u8, rel, "tests/mocks/") or
        std.mem.startsWith(u8, rel, "tests/support/") or
        std.mem.startsWith(u8, rel, "tests/fixtures/") or
        std.mem.startsWith(u8, rel, "tests/zig_host/") or
        std.mem.startsWith(u8, rel, "tests/bench/") or
        std.mem.startsWith(u8, rel, "tests/golden/"))
    {
        return false;
    }
    const stem = base[0 .. base.len - 4];
    if (std.mem.endsWith(u8, stem, "_helper") or
        std.mem.endsWith(u8, stem, "_harness") or
        std.mem.endsWith(u8, stem, "_api") or
        std.mem.endsWith(u8, stem, "_types") or
        std.mem.endsWith(u8, stem, "_fake") or
        std.mem.endsWith(u8, stem, "_stub") or
        std.mem.eql(u8, stem, "mocks") or
        std.mem.eql(u8, stem, "helpers"))
    {
        return false;
    }
    return std.mem.indexOf(u8, rel, "/tests/") != null or
        std.mem.startsWith(u8, rel, "tests/zig_build_graph/") or
        std.mem.startsWith(u8, base, "test_") or
        std.mem.startsWith(u8, base, "fuzz_");
}

fn parseZonModuleDeps(
    allocator: std.mem.Allocator,
    repo_root: std.Io.Dir,
    io: std.Io,
    mod: []const u8,
    modules: []const []const u8,
) ![][]const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    errdefer out.deinit(allocator);

    const zon_rel = try std.fmt.allocPrint(allocator, "{s}/build.zig.zon", .{mod});
    const text = repo_root.readFileAlloc(io, zon_rel, allocator, .limited(256 * 1024)) catch return out.toOwnedSlice(allocator);

    const needle = ".path";
    var cursor: usize = 0;
    while (std.mem.indexOfPos(u8, text, cursor, needle)) |hit| {
        cursor = hit + needle.len;
        const eq = std.mem.indexOfScalarPos(u8, text, cursor, '=') orelse break;
        const q1 = std.mem.indexOfScalarPos(u8, text, eq + 1, '"') orelse break;
        const q2 = std.mem.indexOfScalarPos(u8, text, q1 + 1, '"') orelse break;
        const rel_target = text[q1 + 1 .. q2];
        cursor = q2 + 1;

        const base_name = std.fs.path.basename(rel_target);
        for (modules) |cand| {
            if (std.mem.eql(u8, std.fs.path.basename(cand), base_name) and !std.mem.eql(u8, cand, mod)) {
                try appendUnique(allocator, &out, cand);
            }
        }
    }
    return out.toOwnedSlice(allocator);
}

fn collectFilesWithExt(
    allocator: std.mem.Allocator,
    root: std.Io.Dir,
    io: std.Io,
    rel_dir: []const u8,
    exts: []const []const u8,
    skip_tests_dir: bool,
    out: *std.ArrayList([]const u8),
) !void {
    var dir = root.openDir(io, rel_dir, .{ .iterate = true }) catch return;
    defer dir.close(io);

    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .directory) {
            if (std.mem.eql(u8, entry.name, ".zig-cache") or std.mem.eql(u8, entry.name, "zig-out") or std.mem.eql(u8, entry.name, "zig-pkg")) {
                continue;
            }
            if (skip_tests_dir and (std.mem.eql(u8, entry.name, "tests") or std.mem.eql(u8, entry.name, "build"))) {
                continue;
            }
            const sub = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ rel_dir, entry.name });
            try collectFilesWithExt(allocator, root, io, sub, exts, skip_tests_dir, out);
            continue;
        }
        if (entry.kind != .file) continue;
        for (exts) |ext| {
            if (std.mem.endsWith(u8, entry.name, ext)) {
                const full = try std.fmt.allocPrint(allocator, "{s}/{s}", .{ rel_dir, entry.name });
                try out.append(allocator, full);
                break;
            }
        }
    }
}

pub fn buildRepoGraph(
    arena: std.mem.Allocator,
    repo_root: std.Io.Dir,
    io: std.Io,
) !RepoGraph {
    var mods_list: std.ArrayList([]const u8) = .empty;
    var header_to_modules = std.StringHashMap(std.ArrayList([]const u8)).init(arena);
    var module_rdeps = std.StringHashMap(std.ArrayList([]const u8)).init(arena);
    var source_to_tests = std.StringHashMap(std.ArrayList([]const u8)).init(arena);
    var module_to_tests = std.StringHashMap(std.ArrayList([]const u8)).init(arena);

    const parents = [_][]const u8{ "libs/core", "libs/os", "libs/drivers", "libs/boards", "libs/hal", "libs/codecs", "libs/net", "libs/security", "libs" };
    for (parents) |parent| {
        var pdir = repo_root.openDir(io, parent, .{ .iterate = true }) catch continue;
        defer pdir.close(io);
        var it = pdir.iterate();
        while (try it.next(io)) |entry| {
            if (entry.kind != .directory) continue;
            if (std.mem.eql(u8, entry.name, "third_party")) continue;
            if (std.mem.eql(u8, parent, "libs") and (std.mem.eql(u8, entry.name, "core") or
                std.mem.eql(u8, entry.name, "os") or std.mem.eql(u8, entry.name, "drivers") or
                std.mem.eql(u8, entry.name, "boards") or std.mem.eql(u8, entry.name, "hal") or
                std.mem.eql(u8, entry.name, "codecs") or std.mem.eql(u8, entry.name, "net") or
                std.mem.eql(u8, entry.name, "security"))) continue;
            const mod_rel = try std.fmt.allocPrint(arena, "{s}/{s}", .{ parent, entry.name });
            try mods_list.append(arena, mod_rel);
        }
    }

    std.mem.sort([]const u8, mods_list.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lt);

    const modules = try mods_list.toOwnedSlice(arena);

    for (modules) |mod| {
        for ([_][]const u8{ "inc", "src" }) |sub| {
            const sub_rel = try std.fmt.allocPrint(arena, "{s}/{s}", .{ mod, sub });
            var hdrs: std.ArrayList([]const u8) = .empty;
            try collectFilesWithExt(arena, repo_root, io, sub_rel, &.{".h"}, false, &hdrs);
            for (hdrs.items) |hpath| {
                try addMapListItem(arena, &header_to_modules, std.fs.path.basename(hpath), mod);
            }
        }
    }

    for (modules) |mod| {
        const bzig_rel = try std.fmt.allocPrint(arena, "{s}/build.zig", .{mod});
        if (repo_root.openFile(io, bzig_rel, .{})) |f| {
            f.close(io);
            const target = try std.fmt.allocPrint(arena, "{s}_zig_library", .{std.fs.path.basename(mod)});
            try addMapListItem(arena, &module_to_tests, mod, target);
        } else |_| {}

        const zon_deps = try parseZonModuleDeps(arena, repo_root, io, mod, modules);
        for (zon_deps) |dst| {
            try addMapListItem(arena, &module_rdeps, dst, mod);
        }

        var zig_srcs: std.ArrayList([]const u8) = .empty;
        try collectFilesWithExt(arena, repo_root, io, mod, &.{".zig"}, true, &zig_srcs);
        for (zig_srcs.items) |zrel| {
            const bytes = repo_root.readFileAlloc(io, zrel, arena, .limited(512 * 1024)) catch continue;
            const imps = try parseZigImports(arena, bytes);
            for (imps) |imp_name| {
                const dst = findModuleByName(imp_name, modules) orelse continue;
                if (!std.mem.eql(u8, dst, mod)) {
                    try addMapListItem(arena, &module_rdeps, dst, mod);
                }
            }
        }

        var srcs: std.ArrayList([]const u8) = .empty;
        try collectFilesWithExt(arena, repo_root, io, mod, &.{ ".h", ".c", ".cpp", ".cc" }, true, &srcs);
        for (srcs.items) |srel| {
            const bytes = repo_root.readFileAlloc(io, srel, arena, .limited(512 * 1024)) catch continue;
            const incs = try parseIncludeBasenames(arena, bytes);
            for (incs) |hdr| {
                const owners = header_to_modules.get(hdr) orelse continue;
                for (owners.items) |dst| {
                    if (!std.mem.eql(u8, dst, mod)) {
                        try addMapListItem(arena, &module_rdeps, dst, mod);
                    }
                }
            }
        }
    }

    // Index Zig unit tests and fuzzers -> test target names and modules.
    var zig_tests: std.ArrayList([]const u8) = .empty;
    try collectFilesWithExt(arena, repo_root, io, "tests", &.{".zig"}, false, &zig_tests);
    for (zig_tests.items) |trel| {
        const base = std.fs.path.basename(trel);
        if (!isZigTestFilePath(trel)) continue;
        const stem = std.fs.path.stem(base);
        try addMapListItem(arena, &source_to_tests, trel, stem);
        const bytes = repo_root.readFileAlloc(io, trel, arena, .limited(512 * 1024)) catch continue;
        const imps = try parseZigImports(arena, bytes);
        for (imps) |imp_name| {
            const owner = findModuleByName(imp_name, modules) orelse continue;
            try addMapListItem(arena, &module_to_tests, owner, stem);
        }
    }
    for (modules) |mod| {
        const mod_tests_rel = try std.fmt.allocPrint(arena, "{s}/tests", .{mod});
        var mod_zig_tests: std.ArrayList([]const u8) = .empty;
        try collectFilesWithExt(arena, repo_root, io, mod_tests_rel, &.{".zig"}, false, &mod_zig_tests);
        for (mod_zig_tests.items) |trel| {
            const base = std.fs.path.basename(trel);
            if (!isZigTestFilePath(trel)) continue;
            const stem = std.fs.path.stem(base);
            try addMapListItem(arena, &source_to_tests, trel, stem);
            try addMapListItem(arena, &module_to_tests, mod, stem);
            const bytes = repo_root.readFileAlloc(io, trel, arena, .limited(512 * 1024)) catch continue;
            const imps = try parseZigImports(arena, bytes);
            for (imps) |imp_name| {
                const owner = findModuleByName(imp_name, modules) orelse continue;
                try addMapListItem(arena, &module_to_tests, owner, stem);
            }
        }
    }

    // Index legacy unit test and fuzz sources -> test target names and modules.
    var test_srcs: std.ArrayList([]const u8) = .empty;
    try collectFilesWithExt(arena, repo_root, io, "tests", &.{ ".c", ".cpp", ".cc" }, false, &test_srcs);
    for (modules) |mod| {
        const mod_tests_rel = try std.fmt.allocPrint(arena, "{s}/tests/src", .{mod});
        try collectFilesWithExt(arena, repo_root, io, mod_tests_rel, &.{ ".c", ".cpp", ".cc" }, false, &test_srcs);
    }

    for (test_srcs.items) |trel| {
        const base = std.fs.path.basename(trel);
        if (!std.mem.startsWith(u8, base, "test_") and !std.mem.startsWith(u8, base, "fuzz_")) continue;
        const stem = std.fs.path.stem(base);
        try addMapListItem(arena, &source_to_tests, trel, stem);

        const bytes = repo_root.readFileAlloc(io, trel, arena, .limited(512 * 1024)) catch continue;
        const incs = try parseIncludeBasenames(arena, bytes);
        for (incs) |hdr| {
            const owners = header_to_modules.get(hdr) orelse continue;
            for (owners.items) |mod| {
                try addMapListItem(arena, &module_to_tests, mod, stem);
            }
        }
    }

    return .{
        .modules = modules,
        .header_to_modules = header_to_modules,
        .module_rdeps = module_rdeps,
        .source_to_tests = source_to_tests,
        .module_to_tests = module_to_tests,
    };
}

fn computeClosure(
    allocator: std.mem.Allocator,
    graph: *const RepoGraph,
    seeds: []const []const u8,
) ![][]const u8 {
    var visited = std.StringHashMap(void).init(allocator);
    defer visited.deinit();
    var queue: std.ArrayList([]const u8) = .empty;
    defer queue.deinit(allocator);

    for (seeds) |s| {
        if (!visited.contains(s)) {
            try visited.put(s, {});
            try queue.append(allocator, s);
        }
    }

    var idx: usize = 0;
    while (idx < queue.items.len) : (idx += 1) {
        const cur = queue.items[idx];
        const rdeps = graph.module_rdeps.get(cur) orelse continue;
        for (rdeps.items) |dep| {
            if (!visited.contains(dep)) {
                try visited.put(dep, {});
                try queue.append(allocator, dep);
            }
        }
    }

    var out: std.ArrayList([]const u8) = .empty;
    var it = visited.keyIterator();
    while (it.next()) |k| {
        try out.append(allocator, k.*);
    }
    std.mem.sort([]const u8, out.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lt);
    return out.toOwnedSlice(allocator);
}

fn mapThirdPartyPath(path: []const u8, _: []const []const u8) ?[]const u8 {
    if (std.mem.startsWith(u8, path, "libs/codecs/fw_deflate/")) {
        return null;
    }
    if (std.mem.startsWith(u8, path, "libs/codecs/fw_imgdec/") or std.mem.startsWith(u8, path, "libs/codecs/fw_ttf/")) {
        return null;
    }
    return null;
}

pub fn planAffected(
    allocator: std.mem.Allocator,
    graph: *const RepoGraph,
    changed_paths: []const []const u8,
) !Plan {
    var seed_mods: std.ArrayList([]const u8) = .empty;
    defer seed_mods.deinit(allocator);
    var direct_tests: std.ArrayList([]const u8) = .empty;
    defer direct_tests.deinit(allocator);

    var any_non_skip = false;
    var need_full = false;

    for (changed_paths) |raw| {
        const path = normalizeRepoPath(raw);
        if (path.len == 0 or isSkipPath(path)) continue;
        any_non_skip = true;
        if (isFullPath(path)) {
            need_full = true;
            break;
        }

        var matched = false;
        if (findOwningModule(path, graph.modules)) |mod| {
            try appendUnique(allocator, &seed_mods, mod);
            matched = true;
        }
        if (mapThirdPartyPath(path, graph.modules)) |tp_mod| {
            try appendUnique(allocator, &seed_mods, tp_mod);
            matched = true;
        }
        if (graph.source_to_tests.get(path)) |tests| {
            for (tests.items) |t| try appendUnique(allocator, &direct_tests, t);
            matched = true;
        }
        for (fixture_test_prefixes) |fp| {
            if (std.mem.startsWith(u8, path, fp.prefix)) {
                for (fp.tests) |t| try appendUnique(allocator, &direct_tests, t);
                matched = true;
            }
        }
        if (!matched) {
            need_full = true;
            break;
        }
    }

    if (!any_non_skip) {
        return .{
            .mode = .skip,
            .run_host_tests = false,
            .affected_modules = &.{},
            .selected_tests = &.{},
        };
    }

    if (need_full) {
        return .{
            .mode = .full,
            .run_host_tests = true,
            .affected_modules = &.{},
            .selected_tests = &.{},
        };
    }

    const closure = try computeClosure(allocator, graph, seed_mods.items);
    var selected: std.ArrayList([]const u8) = .empty;
    for (direct_tests.items) |t| try appendUnique(allocator, &selected, t);
    for (closure) |mod| {
        if (graph.module_to_tests.get(mod)) |tests| {
            for (tests.items) |t| try appendUnique(allocator, &selected, t);
        }
    }

    std.mem.sort([]const u8, selected.items, {}, struct {
        fn lt(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.order(u8, a, b) == .lt;
        }
    }.lt);

    // Fail-open to full host tests if a module edit maps to zero tests.
    if (seed_mods.items.len > 0 and selected.items.len == 0) {
        return .{
            .mode = .full,
            .run_host_tests = true,
            .affected_modules = closure,
            .selected_tests = &.{},
        };
    }

    return .{
        .mode = .scoped,
        .run_host_tests = selected.items.len > 0,
        .affected_modules = closure,
        .selected_tests = try selected.toOwnedSlice(allocator),
    };
}

pub fn formatJsonPlan(allocator: std.mem.Allocator, plan: Plan) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);

    try out.print(allocator, "{{\"mode\":\"{s}\",\"run_host_tests\":{s},\"affected_modules\":[", .{
        plan.mode.asString(),
        if (plan.run_host_tests) "true" else "false",
    });
    for (plan.affected_modules, 0..) |m, i| {
        if (i > 0) try out.append(allocator, ',');
        try out.print(allocator, "\"{s}\"", .{m});
    }
    try out.appendSlice(allocator, "],\"selected_tests\":[");
    for (plan.selected_tests, 0..) |t, i| {
        if (i > 0) try out.append(allocator, ',');
        try out.print(allocator, "\"{s}\"", .{t});
    }
    try out.appendSlice(allocator, "]}\n");
    return out.toOwnedSlice(allocator);
}

test "docs-only changes yield skip plan and core/build edits yield full plan" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const graph = try buildRepoGraph(a, tmp.dir, std.testing.io);
    const skip_plan = try planAffected(a, &graph, &.{ "docs/README.md", "./CHANGELOG.md" });
    try std.testing.expectEqual(Mode.skip, skip_plan.mode);
    try std.testing.expect(!skip_plan.run_host_tests);

    const full_plan = try planAffected(a, &graph, &.{"tests/zig_host/paths.zig"});
    try std.testing.expectEqual(Mode.full, full_plan.mode);
    try std.testing.expect(full_plan.run_host_tests);
}

test "scoped plan follows module header dependencies and transitive reverse closure" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.createDirPath(std.testing.io, "libs/leaf_a/inc");
    try tmp.dir.createDirPath(std.testing.io, "libs/leaf_a/src");
    try tmp.dir.createDirPath(std.testing.io, "libs/mid_b/inc");
    try tmp.dir.createDirPath(std.testing.io, "libs/mid_b/src");
    try tmp.dir.createDirPath(std.testing.io, "tests/misc/src");

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/leaf_a/inc/leaf_a.h", .data = "#pragma once\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/leaf_a/src/leaf_a.c", .data = "#include \"leaf_a.h\"\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/mid_b/inc/mid_b.h", .data = "#pragma once\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/mid_b/src/mid_b.c", .data = "#include \"mid_b.h\"\n#include \"leaf_a.h\"\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "tests/misc/src/test_mid_b.c", .data = "#include \"mid_b.h\"\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "tests/misc/src/test_other.c", .data = "#include <stdio.h>\n" });

    const graph = try buildRepoGraph(a, tmp.dir, std.testing.io);
    const plan = try planAffected(a, &graph, &.{"libs/leaf_a/src/leaf_a.c"});
    try std.testing.expectEqual(Mode.scoped, plan.mode);
    try std.testing.expect(plan.run_host_tests);
    try std.testing.expectEqual(@as(usize, 2), plan.affected_modules.len);
    try std.testing.expectEqual(@as(usize, 1), plan.selected_tests.len);
    try std.testing.expectEqualStrings("test_mid_b", plan.selected_tests[0]);

    const json = try formatJsonPlan(a, plan);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"test_mid_b\"") != null);
}

test "scoped plan tracks pure-Zig modules, @import edges, and fails open when unmapped" {
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    try tmp.dir.createDirPath(std.testing.io, "libs/zleaf/src");
    try tmp.dir.createDirPath(std.testing.io, "libs/zmid/src");
    try tmp.dir.createDirPath(std.testing.io, "libs/zmid/tests");
    try tmp.dir.createDirPath(std.testing.io, "libs/zbaren/src");

    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/zleaf/build.zig", .data = "// zig\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/zleaf/src/leaf.zig", .data = "pub const x = 1;\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/zmid/build.zig", .data = "// zig\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/zmid/src/mid.zig", .data = "const z = @import(\"zleaf\");\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/zmid/tests/mid.zig", .data = "const std = @import(\"std\");\n" });
    try tmp.dir.writeFile(std.testing.io, .{ .sub_path = "libs/zbaren/src/b.zig", .data = "pub const y = 2;\n" });

    const graph = try buildRepoGraph(a, tmp.dir, std.testing.io);
    const plan = try planAffected(a, &graph, &.{"libs/zleaf/src/leaf.zig"});
    try std.testing.expectEqual(Mode.scoped, plan.mode);
    try std.testing.expect(plan.run_host_tests);
    try std.testing.expectEqual(@as(usize, 2), plan.affected_modules.len);
    try std.testing.expect(plan.selected_tests.len >= 3);

    const arch_plan = try planAffected(a, &graph, &.{"libs/core/fw_arch_armv8m/src/scb.zig"});
    try std.testing.expectEqual(Mode.full, arch_plan.mode);
    try std.testing.expect(arch_plan.run_host_tests);

    const unmapped_plan = try planAffected(a, &graph, &.{"libs/zbaren/src/b.zig"});
    try std.testing.expectEqual(Mode.full, unmapped_plan.mode);
    try std.testing.expect(unmapped_plan.run_host_tests);
}
