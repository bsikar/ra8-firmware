//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/ci/select_affected.py: compute affected host tests and
//! per-board EIL apps from changed repo-relative paths.

const std = @import("std");
const dep_graph = @import("dep_graph.zig");
const fs_util = @import("fs_util.zig");

const max_scoped_tests: usize = 90;
const max_ctest_regex_len: usize = 4096;

const full_exact_paths = [_][]const u8{
    ".zig-host-target.json", ".zig-test-contract.json", "CMakeLists.txt",
    "CMakePresets.json",     "VERSION",                 "build.zig",
    "build.zig.zon",         "justfile",                "pyproject.toml",
    "tools/ra8_emulator",    "uv.lock",
};

const full_prefixes = [_][]const u8{
    ".github/workflows/", "arch/", "cmake/",              "config/",
    "just/",              "port/", "scripts/builders/",   "scripts/ci/",
    "scripts/emu/",       "soc/",  "tools/ra8_emulator/", "tools/zig_build/",
};

const shared_test_prefixes = [_][]const u8{
    "tests/CMakeLists.txt", "tests/build_tests.sh", "tests/cmake/",
    "tests/fixtures/",      "tests/mocks/",         "tests/run_tests.sh",
    "tests/support/",
};

const skip_exact = [_][]const u8{ "CHANGELOG.md", "LICENSE.txt", "THIRD_PARTY_LICENSES.md" };

pub const BoardPlan = struct {
    run: bool,
    mode: []const u8,
    apps: [][]const u8,
};

pub const AffectedPlan = struct {
    mode: []const u8,
    run_host_tests: bool,
    host_targets: [][]const u8,
    ctest_regex: []const u8,
    eil_ek_ra8d2: BoardPlan,
    eil_fpb_ra8e1: BoardPlan,
    eil_fpb_ra4t1: BoardPlan,
};

fn isSkipPath(p: []const u8) bool {
    if (std.mem.endsWith(u8, p, ".md") or std.mem.startsWith(u8, p, "docs/")) return true;
    for (skip_exact) |e| {
        if (std.mem.eql(u8, p, e)) return true;
    }
    return false;
}

fn isFullPath(p: []const u8) bool {
    for (full_exact_paths) |e| {
        if (std.mem.eql(u8, p, e)) return true;
    }
    for (full_prefixes) |pfx| {
        if (std.mem.startsWith(u8, p, pfx)) return true;
    }
    return false;
}

fn findOwningModule(alloc: std.mem.Allocator, p: []const u8, modules: *const std.StringHashMap(void)) !?[]const u8 {
    if (std.mem.startsWith(u8, p, "libs/")) {
        const rest = p["libs/".len..];
        const seg = std.mem.sliceTo(rest, '/');
        const cand = try std.fmt.allocPrint(alloc, "libs/{s}", .{seg});
        if (modules.contains(cand)) return cand;
    }
    if (std.mem.startsWith(u8, p, "apps/shared_libs/")) {
        const rest = p["apps/shared_libs/".len..];
        const seg = std.mem.sliceTo(rest, '/');
        const cand = try std.fmt.allocPrint(alloc, "apps/shared_libs/{s}", .{seg});
        if (modules.contains(cand)) return cand;
    }
    return null;
}

fn mapThirdPartySharedLib(p: []const u8, modules: *const std.StringHashMap(void), out: *std.StringHashMap(void)) !bool {
    if (std.mem.startsWith(u8, p, "apps/shared_libs/third_party/miniz/")) {
        if (modules.contains("apps/shared_libs/epub")) try out.put("apps/shared_libs/epub", {});
        return true;
    }
    if (std.mem.startsWith(u8, p, "apps/shared_libs/third_party/xz_embedded/")) {
        if (modules.contains("apps/shared_libs/unarch")) try out.put("apps/shared_libs/unarch", {});
        return true;
    }
    if (std.mem.startsWith(u8, p, "apps/shared_libs/third_party/stb/")) {
        if (modules.contains("apps/shared_libs/reflow")) try out.put("apps/shared_libs/reflow", {});
        if (modules.contains("apps/shared_libs/rabook_compile")) try out.put("apps/shared_libs/rabook_compile", {});
        return true;
    }
    return false;
}

fn fullPlan() AffectedPlan {
    return .{
        .mode = "full",
        .run_host_tests = true,
        .host_targets = &.{},
        .ctest_regex = "",
        .eil_ek_ra8d2 = .{ .run = true, .mode = "full", .apps = &.{} },
        .eil_fpb_ra8e1 = .{ .run = true, .mode = "full", .apps = &.{} },
        .eil_fpb_ra4t1 = .{ .run = true, .mode = "full", .apps = &.{} },
    };
}

fn skipPlan() AffectedPlan {
    return .{
        .mode = "skip",
        .run_host_tests = false,
        .host_targets = &.{},
        .ctest_regex = "",
        .eil_ek_ra8d2 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .eil_fpb_ra8e1 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .eil_fpb_ra4t1 = .{ .run = false, .mode = "skip", .apps = &.{} },
    };
}

fn escapeRegex(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    if (std.mem.endsWith(u8, name, ".*")) {
        const stem = name[0 .. name.len - 2];
        var out: std.ArrayList(u8) = .empty;
        for (stem) |c| {
            if (std.mem.indexOfScalar(u8, ".^$*+?{}[]\\|()", c) != null) try out.append(alloc, '\\');
            try out.append(alloc, c);
        }
        try out.appendSlice(alloc, ".*");
        return out.toOwnedSlice(alloc);
    }
    var out: std.ArrayList(u8) = .empty;
    for (name) |c| {
        if (std.mem.indexOfScalar(u8, ".^$*+?{}[]\\|()", c) != null) try out.append(alloc, '\\');
        try out.append(alloc, c);
    }
    return out.toOwnedSlice(alloc);
}

pub fn planAffected(alloc: std.mem.Allocator, graph: *const dep_graph.RepoGraph, changed_raw: []const []const u8) !AffectedPlan {
    var non_skip: std.ArrayList([]const u8) = .empty;
    for (changed_raw) |raw| {
        const clean = std.mem.trimStart(u8, raw, "./");
        if (clean.len > 0 and !isSkipPath(clean)) try non_skip.append(alloc, clean);
    }
    if (non_skip.items.len == 0) return skipPlan();

    var full_host_tests = false;
    var seed_modules = std.StringHashMap(void).init(alloc);
    var direct_tests = std.StringHashMap(void).init(alloc);
    var direct_examples = std.StringHashMap(void).init(alloc);

    for (non_skip.items) |path| {
        if (isFullPath(path)) return fullPlan();
        var matched = false;
        if (try findOwningModule(alloc, path, &graph.modules)) |mod| {
            try seed_modules.put(mod, {});
            matched = true;
        }
        if (try mapThirdPartySharedLib(path, &graph.modules, &seed_modules)) matched = true;

        var ex_it = graph.examples_by_dir.iterator();
        while (ex_it.next()) |kv| {
            const spec = kv.value_ptr.*;
            if (std.mem.eql(u8, path, spec.rel_dir) or
                (std.mem.startsWith(u8, path, spec.rel_dir) and path.len > spec.rel_dir.len and path[spec.rel_dir.len] == '/'))
            {
                try direct_examples.put(spec.name, {});
                matched = true;
            }
            if (spec.extra_srcs.contains(path)) {
                try direct_examples.put(spec.name, {});
                matched = true;
            }
        }

        if (graph.source_to_tests.get(path)) |tset| {
            var tit = tset.keyIterator();
            while (tit.next()) |t| try direct_tests.put(t.*, {});
            matched = true;
        }
        for (shared_test_prefixes) |stp| {
            if (std.mem.startsWith(u8, path, stp)) {
                full_host_tests = true;
                matched = true;
            }
        }
        if (!matched) return fullPlan();
    }

    // Reverse dependency closure
    var affected_mods = std.StringHashMap(void).init(alloc);
    var queue: std.ArrayList([]const u8) = .empty;
    var sit = seed_modules.keyIterator();
    while (sit.next()) |m| {
        try affected_mods.put(m.*, {});
        try queue.append(alloc, m.*);
    }
    while (queue.items.len > 0) {
        const cur = queue.pop().?;
        if (graph.module_rdeps.get(cur)) |rset| {
            var rit = rset.keyIterator();
            while (rit.next()) |dep| {
                if (!affected_mods.contains(dep.*)) {
                    try affected_mods.put(dep.*, {});
                    try queue.append(alloc, dep.*);
                }
            }
        }
    }

    var sel_targets = std.StringHashMap(void).init(alloc);
    var dtit = direct_tests.keyIterator();
    while (dtit.next()) |t| try sel_targets.put(t.*, {});
    var amit = affected_mods.keyIterator();
    while (amit.next()) |m| {
        if (graph.module_to_tests.get(m.*)) |mtests| {
            var mtit = mtests.keyIterator();
            while (mtit.next()) |t| try sel_targets.put(t.*, {});
        }
    }
    _ = sel_targets.remove("test_coverage_compile_all");

    var sel_ctests = std.StringHashMap(void).init(alloc);
    var tgt_list: std.ArrayList([]const u8) = .empty;
    var stit = sel_targets.keyIterator();
    while (stit.next()) |t| {
        try tgt_list.append(alloc, t.*);
        if (graph.test_targets.get(t.*)) |spec| {
            var cit = spec.ctest_names.keyIterator();
            while (cit.next()) |cn| try sel_ctests.put(cn.*, {});
        } else {
            try sel_ctests.put(t.*, {});
        }
    }
    fs_util.sortStrings(tgt_list.items);

    var cname_list: std.ArrayList([]const u8) = .empty;
    var cit = sel_ctests.keyIterator();
    while (cit.next()) |cn| try cname_list.append(alloc, cn.*);
    fs_util.sortStrings(cname_list.items);

    var regex_buf: std.ArrayList(u8) = .empty;
    if (cname_list.items.len > 0) {
        try regex_buf.appendSlice(alloc, "^(");
        for (cname_list.items, 0..) |cn, idx| {
            if (idx > 0) try regex_buf.append(alloc, '|');
            try regex_buf.appendSlice(alloc, try escapeRegex(alloc, cn));
        }
        try regex_buf.appendSlice(alloc, ")$");
    }

    var run_host = false;
    var host_targets: [][]const u8 = &.{};
    var ctest_regex: []const u8 = "";
    if (full_host_tests or cname_list.items.len > max_scoped_tests or regex_buf.items.len > max_ctest_regex_len) {
        run_host = true;
    } else if (tgt_list.items.len > 0 and cname_list.items.len > 0) {
        run_host = true;
        host_targets = tgt_list.items;
        ctest_regex = regex_buf.items;
    }

    // Per-board EIL smoke plans
    const ek_plan = try buildBoardPlan(alloc, graph, &non_skip, &affected_mods, &direct_examples, "ek-ra8d2", "ek_ra8d2");
    const r8e1_plan = try buildBoardPlan(alloc, graph, &non_skip, &affected_mods, &direct_examples, "fpb-ra8e1", "fpb_ra8e1");
    const r4t1_plan = try buildBoardPlan(alloc, graph, &non_skip, &affected_mods, &direct_examples, "fpb-ra4t1", "fpb_ra4t1");

    return .{
        .mode = "scoped",
        .run_host_tests = run_host,
        .host_targets = host_targets,
        .ctest_regex = ctest_regex,
        .eil_ek_ra8d2 = ek_plan,
        .eil_fpb_ra8e1 = r8e1_plan,
        .eil_fpb_ra4t1 = r4t1_plan,
    };
}

fn buildBoardPlan(
    alloc: std.mem.Allocator,
    graph: *const dep_graph.RepoGraph,
    non_skip: *const std.ArrayList([]const u8),
    affected_mods: *const std.StringHashMap(void),
    direct_examples: *const std.StringHashMap(void),
    board_dash: []const u8,
    board_snake: []const u8,
) !BoardPlan {
    var affected_set = std.StringHashMap(void).init(alloc);
    var dit = direct_examples.keyIterator();
    while (dit.next()) |en| {
        if (graph.examples_by_name.get(en.*)) |spec| {
            if (std.mem.eql(u8, spec.board, board_dash)) try affected_set.put(en.*, {});
        }
    }
    var ex_it = graph.examples_by_dir.iterator();
    while (ex_it.next()) |kv| {
        const spec = kv.value_ptr.*;
        if (!std.mem.eql(u8, spec.board, board_dash)) continue;
        var lit = spec.libs.keyIterator();
        while (lit.next()) |l| {
            if (affected_mods.contains(l.*)) {
                try affected_set.put(spec.name, {});
                break;
            }
        }
    }

    const blink_app = if (std.mem.eql(u8, board_dash, "fpb-ra8e1"))
        "blink_fpb_ra8e1"
    else if (std.mem.eql(u8, board_dash, "fpb-ra4t1"))
        "blink_fpb_ra4t1"
    else
        "blink";
    const smoke_list = graph.smoke_apps.get(board_dash) orelse &[_][]const u8{blink_app};

    const bmod = try std.fmt.allocPrint(alloc, "libs/ra8_board_{s}", .{board_snake});
    const ex_pfx = try std.fmt.allocPrint(alloc, "examples/{s}/", .{board_snake});
    var board_touched = affected_set.count() > 0 or affected_mods.contains(bmod);
    if (!board_touched) {
        for (non_skip.items) |p| {
            if (std.mem.startsWith(u8, p, ex_pfx)) {
                board_touched = true;
                break;
            }
        }
    }
    if (!board_touched) {
        return .{ .run = false, .mode = "skip", .apps = &.{} };
    }

    var affected_smoke: std.ArrayList([]const u8) = .empty;
    for (smoke_list) |s| {
        if (affected_set.contains(s)) try affected_smoke.append(alloc, s);
    }
    if (smoke_list.len > 1 and affected_smoke.items.len >= smoke_list.len) {
        return .{ .run = true, .mode = "full", .apps = &.{} };
    }
    var apps_out: std.ArrayList([]const u8) = .empty;
    try apps_out.append(alloc, blink_app);
    for (affected_smoke.items) |a| {
        if (!std.mem.eql(u8, a, blink_app)) try apps_out.append(alloc, a);
    }
    return .{ .run = true, .mode = "scoped", .apps = apps_out.items };
}

fn writeBoardPlanJson(w: *std.Io.Writer, label: []const u8, p: BoardPlan) !void {
    try w.print("  \"{s}\": {{\n    \"run\": {s},\n    \"mode\": ", .{ label, if (p.run) "true" else "false" });
    try fs_util.writeJsonString(w, p.mode);
    try w.writeAll(",\n    \"apps\": [");
    for (p.apps, 0..) |a, idx| {
        if (idx > 0) try w.writeByte(',');
        try w.writeAll("\n      ");
        try fs_util.writeJsonString(w, a);
    }
    if (p.apps.len > 0) try w.writeAll("\n    ");
    try w.writeAll("]\n  }");
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    default_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    var base_ref: []const u8 = "origin/dev";
    var head_ref: []const u8 = "HEAD";
    var repo_root = default_root;
    var explicit_changed: ?std.ArrayList([]const u8) = null;
    var emit_shell: ?[]const u8 = null;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--selftest")) return try runSelftest(alloc, io, default_root, stdout, stderr);
        if (std.mem.eql(u8, a, "--base") and i + 1 < args.len) {
            i += 1;
            base_ref = args[i];
        } else if (std.mem.eql(u8, a, "--head") and i + 1 < args.len) {
            i += 1;
            head_ref = args[i];
        } else if (std.mem.eql(u8, a, "--repo-root") and i + 1 < args.len) {
            i += 1;
            repo_root = args[i];
        } else if (std.mem.eql(u8, a, "--shell-job") and i + 1 < args.len) {
            i += 1;
            emit_shell = args[i];
        } else if (std.mem.eql(u8, a, "--changed-files")) {
            explicit_changed = .empty;
            while (i + 1 < args.len and !std.mem.startsWith(u8, args[i + 1], "--")) {
                i += 1;
                try explicit_changed.?.append(alloc, args[i]);
            }
        }
    }

    var changed: std.ArrayList([]const u8) = .empty;
    if (explicit_changed) |ec| {
        changed = ec;
    } else {
        const mb = fs_util.runCmd(alloc, io, &.{ "git", "-C", repo_root, "merge-base", base_ref, head_ref }, null) catch null;
        const diff_base = if (mb != null and mb.?.term == .exited and mb.?.term.exited == 0 and std.mem.trim(u8, mb.?.stdout, " \t\r\n").len > 0)
            std.mem.trim(u8, mb.?.stdout, " \t\r\n")
        else
            base_ref;
        const diff_res = try fs_util.runCmd(alloc, io, &.{ "git", "-C", repo_root, "diff", "--name-only", diff_base, head_ref }, null);
        if (diff_res.term != .exited or diff_res.term.exited != 0) {
            try stderr.writeAll("affected: git diff failed\n");
            try stderr.flush();
            return 1;
        }
        var lines = std.mem.splitScalar(u8, diff_res.stdout, '\n');
        while (lines.next()) |line| {
            const t = std.mem.trim(u8, line, " \t\r");
            if (t.len > 0) try changed.append(alloc, t);
        }
    }

    const graph = try dep_graph.buildRepoGraph(alloc, io, repo_root);
    const plan = try planAffected(alloc, &graph, changed.items);

    if (emit_shell) |job| {
        if (std.mem.eql(u8, job, "test-suites")) {
            try stdout.print("RA8_PLAN_RUN={s}\n", .{if (plan.run_host_tests) "1" else "0"});
            try stdout.print("RA8_PLAN_REGEX={s}\n", .{plan.ctest_regex});
            for (plan.host_targets) |ht| try stdout.print("RA8_PLAN_TARGET={s}\n", .{ht});
        } else {
            const bp = if (std.mem.eql(u8, job, "eil-ek-ra8d2"))
                plan.eil_ek_ra8d2
            else if (std.mem.eql(u8, job, "eil-fpb-ra8e1"))
                plan.eil_fpb_ra8e1
            else
                plan.eil_fpb_ra4t1;
            try stdout.print("RA8_BOARD_RUN={s}\n", .{if (bp.run) "1" else "0"});
            try stdout.print("RA8_BOARD_MODE={s}\n", .{bp.mode});
            for (bp.apps) |ap| try stdout.print("RA8_BOARD_APP={s}\n", .{ap});
        }
        try stdout.flush();
        return 0;
    }

    try stdout.writeAll("{\n  \"mode\": ");
    try fs_util.writeJsonString(stdout, plan.mode);
    try stdout.print(",\n  \"run_host_tests\": {s},\n  \"host_targets\": [", .{if (plan.run_host_tests) "true" else "false"});
    for (plan.host_targets, 0..) |ht, idx| {
        if (idx > 0) try stdout.writeByte(',');
        try stdout.writeAll("\n    ");
        try fs_util.writeJsonString(stdout, ht);
    }
    if (plan.host_targets.len > 0) try stdout.writeAll("\n  ");
    try stdout.writeAll("],\n  \"ctest_regex\": ");
    try fs_util.writeJsonString(stdout, plan.ctest_regex);
    try stdout.writeAll(",\n");
    try writeBoardPlanJson(stdout, "eil_ek_ra8d2", plan.eil_ek_ra8d2);
    try stdout.writeAll(",\n");
    try writeBoardPlanJson(stdout, "eil_fpb_ra8e1", plan.eil_fpb_ra8e1);
    try stdout.writeAll(",\n");
    try writeBoardPlanJson(stdout, "eil_fpb_ra4t1", plan.eil_fpb_ra4t1);
    try stdout.writeAll("\n}\n");
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const graph = try dep_graph.buildRepoGraph(alloc, io, repo_root);
    const docs_plan = try planAffected(alloc, &graph, &.{"README.md"});
    if (!std.mem.eql(u8, docs_plan.mode, "skip") or docs_plan.run_host_tests) {
        try stderr.writeAll("FAIL affected selftest: docs change did not skip\n");
        try stderr.flush();
        return 1;
    }
    const wf_plan = try planAffected(alloc, &graph, &.{".github/workflows/ci.yml"});
    if (!std.mem.eql(u8, wf_plan.mode, "full") or !wf_plan.run_host_tests) {
        try stderr.writeAll("FAIL affected selftest: workflow edit did not force full\n");
        try stderr.flush();
        return 1;
    }
    const box_plan = try planAffected(alloc, &graph, &.{"libs/ra8_box/src/ra8_box.c"});
    if (!std.mem.eql(u8, box_plan.mode, "scoped") or !box_plan.run_host_tests or box_plan.host_targets.len == 0) {
        try stderr.writeAll("FAIL affected selftest: libs/ra8_box did not produce scoped host plan\n");
        try stderr.flush();
        return 1;
    }
    try stdout.print("ra8_ci_tools affected --selftest: PASS (skip/full/scoped: {d} box targets)\n", .{box_plan.host_targets.len});
    try stdout.flush();
    return 0;
}
