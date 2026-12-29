//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_verify affected --changed <files>`: computes the exact transitive
//! library -> `app.zon` -> `verify.zon` -> per-board & Tier-2 suite closure
//! (RFC 0002 Rev 2 §2.1 & §5.2).
//!
//! Key cache-orthogonality guarantee: editing `<app>/verify.zon` (or display
//! golden files) selects ONLY that app's EIL/HIL run with `arm_build_dirty=false`,
//! never invalidating ARM ELF build caches. Editing `tools/eil_harness/**` keeps
//! `arm_build_dirty=false` while enabling full EIL across all 4 target classes
//! and Tier-2 suites. Unrecognized non-skip paths fail closed to full mode.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const schema = @import("schema.zig");
const app_zon = @import("app_zon.zig");
const hil_lanes = @import("hil_lanes.zig");
const parity = @import("parity.zig");

const full_exact_paths = [_][]const u8{
    ".zig-host-target.json",
    ".zig-test-contract.json",
    "VERSION",
    "build.zig",
    "build.zig.zon",
    "ci/ci-config.json",
    "ci/hil-lanes.json",
    "ci/toolchain.json",
    "justfile",
    "pyproject.toml",
    "uv.lock",
};

const full_prefixes = [_][]const u8{
    ".github/workflows/",
    "config/",
    "just/",
    "libs/core/fw_arch_armv8m/",
    "libs/core/ra8_posix/",
    "scripts/builders/",
    "scripts/ci/",
    "scripts/emu/",
    "tools/host_ar/",
};

const skip_exact = [_][]const u8{
    "CHANGELOG.md",
    "LICENSE",
    "LICENSE.txt",
    "THIRD_PARTY_LICENSES.md",
};

const universal_app_modules = [_][]const u8{
    "libs/hal/ra8_hal",
    "libs/core/fw_arch_armv8m",
};

const all_tier2_suites = [_][]const u8{
    "test-eil-faults",
    "test-eil-rtos",
    "test-eil-security",
    "test-fuzz-regress",
};

pub const BoardPlan = struct {
    run: bool,
    mode: []const u8,
    apps: []const []const u8,
};

pub const AffectedReport = struct {
    mode: []const u8,
    arm_build_dirty: bool,
    eil_harness_dirty: bool,
    ra8_verify_dirty: bool,
    affected_modules: []const []const u8,
    ek_ra8d2: BoardPlan,
    fpb_ra8e1: BoardPlan,
    fpb_ra4t1: BoardPlan,
    ra8p1: BoardPlan,
    tier2_suites: []const []const u8,
};

const AppNode = struct {
    rel_dir: []const u8,
    app_name: []const u8,
    board: []const u8,
    modules: std.StringHashMap(void),
    extra_sources: []const []const u8,
    golden_file: ?[]const u8,
    trust_zone: bool,
    has_ns: bool,
    has_cpu1: bool,
    txm_manager: bool,
    has_fault_scenarios: bool,
};

fn isSkipPath(p: []const u8) bool {
    if (std.mem.endsWith(u8, p, ".md") or std.mem.startsWith(u8, p, "docs/")) return true;
    return fs_util.sliceContainsStr(&skip_exact, p);
}

fn isFullPath(p: []const u8) bool {
    if (fs_util.sliceContainsStr(&full_exact_paths, p)) return true;
    for (full_prefixes) |pfx| {
        if (std.mem.startsWith(u8, p, pfx)) return true;
    }
    return false;
}

fn parsePathDepsFromBuildZon(arena: std.mem.Allocator, content: []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    const needle = ".path";
    while (std.mem.indexOfPos(u8, content, i, needle)) |pos| {
        i = pos + needle.len;
        const eq = std.mem.indexOfScalarPos(u8, content, i, '=') orelse break;
        const q1 = std.mem.indexOfScalarPos(u8, content, eq + 1, '"') orelse break;
        const q2 = std.mem.indexOfScalarPos(u8, content, q1 + 1, '"') orelse break;
        try out.append(arena, content[q1 + 1 .. q2]);
        i = q2 + 1;
    }
    return out.toOwnedSlice(arena);
}

fn resolveRelativeModule(
    arena: std.mem.Allocator,
    from_mod_dir: []const u8,
    rel_dep: []const u8,
    modules: *const std.StringHashMap(void),
) !?[]const u8 {
    const joined = try std.fs.path.resolvePosix(arena, &.{ from_mod_dir, rel_dep });
    const norm = std.mem.trimStart(u8, joined, "/");
    if (modules.contains(norm)) return norm;
    const base = std.fs.path.basename(norm);
    return resolveShortModuleName(arena, modules, base);
}

const lib_domain_roots = [_][]const u8{
    "libs/boards",
    "libs/codecs",
    "libs/core",
    "libs/drivers",
    "libs/hal",
    "libs/net",
    "libs/os",
    "libs/security",
};

fn resolveShortModuleName(
    arena: std.mem.Allocator,
    modules: *const std.StringHashMap(void),
    tok: []const u8,
) !?[]const u8 {
    if (modules.contains(tok)) return tok;
    const flat = try std.fmt.allocPrint(arena, "libs/{s}", .{tok});
    if (modules.contains(flat)) return flat;
    for (lib_domain_roots) |root_sub| {
        const cand = try std.fmt.allocPrint(arena, "{s}/{s}", .{ root_sub, tok });
        if (modules.contains(cand)) return cand;
    }
    return null;
}

fn addEdge(arena: std.mem.Allocator, map: *std.StringHashMap(std.ArrayList([]const u8)), from: []const u8, to: []const u8) !void {
    const gop = try map.getOrPut(from);
    if (!gop.found_existing) gop.value_ptr.* = .empty;
    for (gop.value_ptr.items) |existing| {
        if (std.mem.eql(u8, existing, to)) return;
    }
    try gop.value_ptr.append(arena, to);
}

fn owningModule(arena: std.mem.Allocator, p: []const u8, modules: *const std.StringHashMap(void)) !?[]const u8 {
    if (!std.mem.startsWith(u8, p, "libs/")) return null;
    const rest = p["libs/".len..];
    const seg1 = std.mem.sliceTo(rest, '/');
    if (rest.len > seg1.len + 1) {
        const rest2 = rest[seg1.len + 1 ..];
        const seg2 = std.mem.sliceTo(rest2, '/');
        const nested = try std.fmt.allocPrint(arena, "libs/{s}/{s}", .{ seg1, seg2 });
        if (modules.contains(nested)) return nested;
    }
    const flat = try std.fmt.allocPrint(arena, "libs/{s}", .{seg1});
    if (modules.contains(flat)) return flat;
    return null;
}

fn mapTier2ForModule(mod: []const u8, suites: *std.StringHashMap(void)) !void {
    const base = std.fs.path.basename(mod);
    if (std.mem.indexOf(u8, base, "rtos") != null or
        std.mem.indexOf(u8, base, "threadx") != null or
        std.mem.indexOf(u8, base, "txm") != null or
        std.mem.indexOf(u8, base, "ipc") != null)
    {
        try suites.put("test-eil-rtos", {});
    }
    if (std.mem.indexOf(u8, base, "tz") != null or
        std.mem.indexOf(u8, base, "crypto") != null or
        std.mem.indexOf(u8, base, "rot") != null or
        std.mem.indexOf(u8, base, "dfu") != null or
        std.mem.indexOf(u8, base, "ota") != null or
        std.mem.indexOf(u8, base, "mram") != null or
        std.mem.indexOf(u8, base, "sec") != null)
    {
        try suites.put("test-eil-security", {});
    }
    if (std.mem.indexOf(u8, base, "hal") != null or
        std.mem.indexOf(u8, base, "ra8_io") != null or
        std.mem.indexOf(u8, base, "sdhi") != null or
        std.mem.indexOf(u8, base, "fs") != null or
        std.mem.indexOf(u8, base, "i2c") != null or
        std.mem.indexOf(u8, base, "spi") != null)
    {
        try suites.put("test-eil-faults", {});
    }
    if (std.mem.indexOf(u8, base, "epub") != null or
        std.mem.indexOf(u8, base, "fs") != null or
        std.mem.indexOf(u8, base, "imgdec") != null or
        std.mem.indexOf(u8, base, "ttf") != null or
        std.mem.indexOf(u8, base, "jpeg") != null or
        std.mem.indexOf(u8, base, "webp") != null or
        std.mem.indexOf(u8, base, "net") != null)
    {
        try suites.put("test-fuzz-regress", {});
    }
}

fn sortedKeys(arena: std.mem.Allocator, map: *const std.StringHashMap(void)) ![]const []const u8 {
    var list: std.ArrayList([]const u8) = .empty;
    var it = map.keyIterator();
    while (it.next()) |k| try list.append(arena, k.*);
    fs_util.sortStrings(list.items);
    return list.toOwnedSlice(arena);
}

fn makeBoardPlan(apps: []const []const u8) BoardPlan {
    if (apps.len == 0) return .{ .run = false, .mode = "skip", .apps = &.{} };
    return .{ .run = true, .mode = "scoped", .apps = apps };
}

fn fullBoardPlan() BoardPlan {
    return .{ .run = true, .mode = "full", .apps = &.{} };
}

fn skipReport() AffectedReport {
    return .{
        .mode = "skip",
        .arm_build_dirty = false,
        .eil_harness_dirty = false,
        .ra8_verify_dirty = false,
        .affected_modules = &.{},
        .ek_ra8d2 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .fpb_ra8e1 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .fpb_ra4t1 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .ra8p1 = .{ .run = false, .mode = "skip", .apps = &.{} },
        .tier2_suites = &.{},
    };
}

pub fn computeAffected(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    verify_overlay: ?[]const u8,
    changed_raw: []const []const u8,
) !AffectedReport {
    var changed: std.ArrayList([]const u8) = .empty;
    for (changed_raw) |raw| {
        const norm = try fs_util.normalizeSlashes(arena, fs_util.trimWhitespace(raw));
        const clean = std.mem.trimStart(u8, norm, "./");
        if (clean.len > 0) try changed.append(arena, clean);
    }

    if (changed.items.len == 0) return skipReport();

    var modules = std.StringHashMap(void).init(arena);
    for (lib_domain_roots) |root_sub| {
        const subs = try fs_util.collectImmediateSubdirs(arena, io, try fs_util.joinRel(arena, repo_root, root_sub));
        for (subs) |s| {
            try modules.put(try std.fmt.allocPrint(arena, "{s}/{s}", .{ root_sub, s }), {});
        }
    }
    const flat_subs = try fs_util.collectImmediateSubdirs(arena, io, try fs_util.joinRel(arena, repo_root, "libs"));
    for (flat_subs) |s| {
        const rel = try std.fmt.allocPrint(arena, "libs/{s}", .{s});
        if (fs_util.fileExists(io, try std.fs.path.join(arena, &.{ repo_root, rel, "build.zig.zon" }))) {
            try modules.put(rel, {});
        }
    }

    var rev_deps = std.StringHashMap(std.ArrayList([]const u8)).init(arena);
    var mod_it = modules.keyIterator();
    while (mod_it.next()) |mod_ptr| {
        const mod = mod_ptr.*;
        const bzon_path = try std.fs.path.join(arena, &.{ repo_root, mod, "build.zig.zon" });
        if (fs_util.fileExists(io, bzon_path)) {
            const text = fs_util.readFileAlloc(arena, io, bzon_path) catch continue;
            for (try parsePathDepsFromBuildZon(arena, text)) |dep_rel| {
                if (try resolveRelativeModule(arena, mod, dep_rel, &modules)) |dep_mod| {
                    if (!std.mem.eql(u8, dep_mod, mod)) {
                        try addEdge(arena, &rev_deps, dep_mod, mod);
                    }
                }
            }
        }
    }

    const lanes_cfg = try hil_lanes.loadHilLanes(arena, io, repo_root);
    var app_dirs_seen = std.StringHashMap(void).init(arena);
    var app_nodes: std.ArrayList(AppNode) = .empty;

    var scan_files: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ "examples", "apps/board" }) |sub| {
        try fs_util.collectFilesRecursive(arena, io, try fs_util.joinRel(arena, repo_root, sub), &.{ "build", "zig-out", ".zig-cache" }, &scan_files);
        if (verify_overlay) |ov| {
            try fs_util.collectFilesRecursive(arena, io, try fs_util.joinRel(arena, ov, sub), &.{ "build", "zig-out", ".zig-cache" }, &scan_files);
        }
    }

    for (scan_files.items) |fp| {
        const bn = std.fs.path.basename(fp);
        if (!std.mem.eql(u8, bn, "app.zon") and !std.mem.eql(u8, bn, "verify.zon") and !std.mem.eql(u8, bn, "hil.conf")) continue;
        const dir_abs = std.fs.path.dirname(fp) orelse continue;
        const rel_dir = if (verify_overlay) |ov|
            (if (std.mem.startsWith(u8, dir_abs, ov)) fs_util.relativeTo(ov, dir_abs) else fs_util.relativeTo(repo_root, dir_abs))
        else
            fs_util.relativeTo(repo_root, dir_abs);
        const gop = try app_dirs_seen.getOrPut(rel_dir);
        if (gop.found_existing) continue;

        const repo_dir_abs = try fs_util.joinRel(arena, repo_root, rel_dir);
        const dir_base = std.fs.path.basename(rel_dir);
        var app_diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
        const meta = app_zon.loadAppMeta(gpa, arena, io, repo_dir_abs, dir_base, &app_diag) catch app_zon.AppMeta{
            .has_app_zon = false,
            .name = dir_base,
        };

        var golden_file: ?[]const u8 = null;
        var has_faults = false;
        var board: []const u8 = if (meta.board) |b| app_zon.normalizeBoardName(b) else app_zon.inferBoardFromRelDir(rel_dir);

        if (try parity.resolveVerifyZonPath(arena, io, repo_root, verify_overlay, rel_dir)) |vp| {
            if (fs_util.readFileAllocZ(arena, io, vp)) |zsrc| {
                var vdiag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
                if (schema.parseVerifyZon(gpa, arena, zsrc, &vdiag)) |vm| {
                    if (vm.eil.display) |d| golden_file = d.golden_file;
                    has_faults = vm.eil.fault_scenarios.len > 0;
                    if (vm.shared.lanes.len > 0) {
                        if (lanes_cfg.findLaneByCanonical(vm.shared.lanes[0])) |l| {
                            board = l.board;
                        } else if (std.mem.eql(u8, vm.shared.lanes[0], "ra8p1")) {
                            board = "ra8p1";
                        }
                    }
                } else |_| {}
            } else |_| {}
        }

        var app_mods = std.StringHashMap(void).init(arena);
        for (meta.libs) |l| {
            if (try resolveShortModuleName(arena, &modules, l)) |rm| try app_mods.put(rm, {});
        }
        for (universal_app_modules) |u| {
            if (modules.contains(u)) try app_mods.put(u, {});
        }
        const b_us = try std.mem.replaceOwned(u8, arena, board, "-", "_");
        const bmod = try std.fmt.allocPrint(arena, "libs/boards/ra8_board_{s}", .{b_us});
        if (modules.contains(bmod)) try app_mods.put(bmod, {});

        try app_nodes.append(arena, .{
            .rel_dir = rel_dir,
            .app_name = meta.name,
            .board = board,
            .modules = app_mods,
            .extra_sources = meta.extra_sources,
            .golden_file = golden_file,
            .trust_zone = meta.trust_zone,
            .has_ns = meta.has_ns,
            .has_cpu1 = meta.has_cpu1,
            .txm_manager = meta.txm_manager,
            .has_fault_scenarios = has_faults,
        });
    }

    var is_full = false;
    var any_non_skip = false;
    var arm_dirty = false;
    var harness_dirty = false;
    var verify_dirty = false;
    var eil_all_boards = false;

    var seed_mods = std.StringHashMap(void).init(arena);
    var direct_apps = std.StringHashMap(void).init(arena);
    var tier2 = std.StringHashMap(void).init(arena);

    for (changed.items) |p| {
        if (isSkipPath(p)) continue;
        any_non_skip = true;

        if (isFullPath(p)) {
            is_full = true;
            arm_dirty = true;
            harness_dirty = true;
            continue;
        }
        if (std.mem.startsWith(u8, p, "tools/eil_harness/")) {
            // RFC 0002 §1.2 & §5.1: 0% ARM cache invalidation, full EIL across all boards & Tier-2.
            harness_dirty = true;
            eil_all_boards = true;
            for (all_tier2_suites) |s| try tier2.put(s, {});
            continue;
        }
        if (std.mem.startsWith(u8, p, "tools/ra8_verify/")) {
            verify_dirty = true;
            continue;
        }
        if (std.mem.startsWith(u8, p, "tests/eil/")) {
            if (std.mem.startsWith(u8, p, "tests/eil/rtos")) {
                try tier2.put("test-eil-rtos", {});
            } else if (std.mem.startsWith(u8, p, "tests/eil/security")) {
                try tier2.put("test-eil-security", {});
            } else if (std.mem.startsWith(u8, p, "tests/eil/faults")) {
                try tier2.put("test-eil-faults", {});
            } else {
                // Shared tests/eil/ support (e.g. eil_kit.zig) affects all Tier-2 EIL suites.
                try tier2.put("test-eil-rtos", {});
                try tier2.put("test-eil-security", {});
                try tier2.put("test-eil-faults", {});
            }
            continue;
        }
        if (std.mem.startsWith(u8, p, "tests/fuzz_corpora/")) {
            try tier2.put("test-fuzz-regress", {});
            continue;
        }

        if (try owningModule(arena, p, &modules)) |mod| {
            try seed_mods.put(mod, {});
            arm_dirty = true;
            continue;
        }

        var matched = false;
        for (app_nodes.items) |node| {
            const pfx = try std.fmt.allocPrint(arena, "{s}/", .{node.rel_dir});
            if (std.mem.startsWith(u8, p, pfx)) {
                try direct_apps.put(node.rel_dir, {});
                const rel_inside = p[pfx.len..];
                if (!std.mem.eql(u8, rel_inside, "verify.zon") and !std.mem.startsWith(u8, rel_inside, "fixtures/")) {
                    arm_dirty = true;
                }
                matched = true;
                break;
            }
            for (node.extra_sources) |extra_raw| {
                const extra_norm = try fs_util.normalizeSlashes(arena, extra_raw);
                const extra_clean = std.mem.trimStart(u8, extra_norm, "./");
                if (extra_clean.len == 0) continue;
                const app_rel_extra = try std.fmt.allocPrint(arena, "{s}/{s}", .{ node.rel_dir, extra_clean });
                if (std.mem.eql(u8, p, extra_clean) or std.mem.eql(u8, p, app_rel_extra)) {
                    try direct_apps.put(node.rel_dir, {});
                    arm_dirty = true;
                    matched = true;
                }
            }
            if (node.golden_file) |gf| {
                if (std.mem.eql(u8, p, gf) or std.mem.startsWith(u8, p, try std.fmt.allocPrint(arena, "{s}/", .{gf}))) {
                    try direct_apps.put(node.rel_dir, {});
                    matched = true;
                }
            }
        }
        if (!matched) {
            // Fail closed on unrecognized non-skip paths so CI never silently skips.
            is_full = true;
            arm_dirty = true;
            harness_dirty = true;
        }
    }

    if (!any_non_skip) return skipReport();

    if (is_full) {
        return .{
            .mode = "full",
            .arm_build_dirty = true,
            .eil_harness_dirty = true,
            .ra8_verify_dirty = verify_dirty,
            .affected_modules = &.{},
            .ek_ra8d2 = fullBoardPlan(),
            .fpb_ra8e1 = fullBoardPlan(),
            .fpb_ra4t1 = fullBoardPlan(),
            .ra8p1 = fullBoardPlan(),
            .tier2_suites = try arena.dupe([]const u8, &all_tier2_suites),
        };
    }

    var closure_mods = std.StringHashMap(void).init(arena);
    var queue: std.ArrayList([]const u8) = .empty;
    var sit = seed_mods.keyIterator();
    while (sit.next()) |k| {
        try closure_mods.put(k.*, {});
        try queue.append(arena, k.*);
    }
    var head: usize = 0;
    while (head < queue.items.len) : (head += 1) {
        const cur = queue.items[head];
        try mapTier2ForModule(cur, &tier2);
        if (rev_deps.get(cur)) |dependents| {
            for (dependents.items) |dep| {
                const gop = try closure_mods.getOrPut(dep);
                if (!gop.found_existing) try queue.append(arena, dep);
            }
        }
    }

    var ek_apps = std.StringHashMap(void).init(arena);
    var ra8e1_apps = std.StringHashMap(void).init(arena);
    var ra4t1_apps = std.StringHashMap(void).init(arena);
    var ra8p1_apps = std.StringHashMap(void).init(arena);

    for (app_nodes.items) |node| {
        var hit = direct_apps.contains(node.rel_dir);
        if (!hit) {
            var mit = closure_mods.keyIterator();
            while (mit.next()) |m| {
                if (node.modules.contains(m.*)) {
                    hit = true;
                    break;
                }
            }
        }
        if (!hit) continue;

        if (node.txm_manager or node.has_cpu1) try tier2.put("test-eil-rtos", {});
        if (node.trust_zone or node.has_ns) try tier2.put("test-eil-security", {});
        if (node.has_fault_scenarios) try tier2.put("test-eil-faults", {});

        if (std.mem.eql(u8, node.board, "fpb-ra8e1")) {
            try ra8e1_apps.put(node.app_name, {});
        } else if (std.mem.eql(u8, node.board, "fpb-ra4t1")) {
            try ra4t1_apps.put(node.app_name, {});
        } else if (std.mem.eql(u8, node.board, "ra8p1")) {
            try ra8p1_apps.put(node.app_name, {});
        } else {
            try ek_apps.put(node.app_name, {});
        }
    }

    return .{
        .mode = "scoped",
        .arm_build_dirty = arm_dirty,
        .eil_harness_dirty = harness_dirty,
        .ra8_verify_dirty = verify_dirty,
        .affected_modules = try sortedKeys(arena, &closure_mods),
        .ek_ra8d2 = if (eil_all_boards) fullBoardPlan() else makeBoardPlan(try sortedKeys(arena, &ek_apps)),
        .fpb_ra8e1 = if (eil_all_boards) fullBoardPlan() else makeBoardPlan(try sortedKeys(arena, &ra8e1_apps)),
        .fpb_ra4t1 = if (eil_all_boards) fullBoardPlan() else makeBoardPlan(try sortedKeys(arena, &ra4t1_apps)),
        .ra8p1 = if (eil_all_boards) fullBoardPlan() else makeBoardPlan(try sortedKeys(arena, &ra8p1_apps)),
        .tier2_suites = try sortedKeys(arena, &tier2),
    };
}

pub fn writeAffectedJson(w: *std.Io.Writer, r: AffectedReport) !void {
    try w.writeAll("{\n  \"mode\": ");
    try fs_util.writeJsonString(w, r.mode);
    try w.print(",\n  \"arm_build_dirty\": {},\n  \"eil_harness_dirty\": {},\n  \"ra8_verify_dirty\": {},\n  \"affected_modules\": ", .{
        r.arm_build_dirty,
        r.eil_harness_dirty,
        r.ra8_verify_dirty,
    });
    try fs_util.writeJsonStringArray(w, r.affected_modules);
    try w.writeAll(",\n  \"boards\": {");
    try writeBoardPlanJson(w, "ek-ra8d2", r.ek_ra8d2, false);
    try writeBoardPlanJson(w, "fpb-ra8e1", r.fpb_ra8e1, true);
    try writeBoardPlanJson(w, "fpb-ra4t1", r.fpb_ra4t1, true);
    try writeBoardPlanJson(w, "ra8p1", r.ra8p1, true);
    try w.writeAll("\n  },\n  \"tier2_suites\": ");
    try fs_util.writeJsonStringArray(w, r.tier2_suites);
    try w.writeAll("\n}\n");
}

fn writeBoardPlanJson(w: *std.Io.Writer, name: []const u8, bp: BoardPlan, comma: bool) !void {
    if (comma) try w.writeByte(',');
    try w.writeAll("\n    ");
    try fs_util.writeJsonString(w, name);
    try w.print(": {{\"run\":{},\"mode\":", .{bp.run});
    try fs_util.writeJsonString(w, bp.mode);
    try w.writeAll(",\"apps\":");
    try fs_util.writeJsonStringArray(w, bp.apps);
    try w.writeByte('}');
}
