//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_verify check-parity` engine:
//! - Enforces 100% `<app>/verify.zon` coverage across all `ci/hil-lanes.json` `app_roots`
//!   (and `examples/ra8p1_foundation` EIL apps) or audited `exclude` with YouTrack ID.
//! - Cross-validates `verify.zon` against sibling `app.zon` (`board`, `stack_bytes`,
//!   `trust_zone`, `ns`, `cpu1`, `rtos_mod_manager`).
//! - Enforces mode completeness, SW4 profile fidelity, fixture fidelity, and golden paths.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const schema = @import("schema.zig");
const app_zon = @import("app_zon.zig");
const hil_lanes = @import("hil_lanes.zig");

pub const ParityFinding = struct {
    rel_dir: []const u8,
    code: []const u8,
    message: []const u8,
};

pub const ParityReport = struct {
    checked_apps: usize = 0,
    excluded_apps: usize = 0,
    lane_root_apps: usize = 0,
    findings: []const ParityFinding = &.{},

    pub fn ok(self: ParityReport) bool {
        return self.findings.len == 0;
    }
};

pub fn resolveVerifyZonPath(
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    verify_overlay: ?[]const u8,
    rel_dir: []const u8,
) !?[]const u8 {
    if (verify_overlay) |ov| {
        const ov_path = try std.fs.path.join(arena, &.{ ov, rel_dir, "verify.zon" });
        if (fs_util.fileExists(io, ov_path)) return try fs_util.normalizeSlashes(arena, ov_path);
    }
    const repo_path = try std.fs.path.join(arena, &.{ repo_root, rel_dir, "verify.zon" });
    if (fs_util.fileExists(io, repo_path)) return try fs_util.normalizeSlashes(arena, repo_path);
    return null;
}

pub fn validateManifest(
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    rel_dir: []const u8,
    manifest: schema.VerifyManifest,
    app_meta: app_zon.AppMeta,
    lanes_cfg: *const hil_lanes.HilLanesConfig,
    required_lane: ?hil_lanes.LaneSpec,
    findings: *std.ArrayList(ParityFinding),
) !void {
    if (manifest.schema_version != schema.schema_version_current) {
        try addFinding(arena, findings, rel_dir, "schema_version", "unsupported schema_version (expected 1)");
    }

    if (manifest.exclude) |ex| {
        if (fs_util.trimWhitespace(ex.reason).len == 0) {
            try addFinding(arena, findings, rel_dir, "exclude_reason", "exclude.reason must be non-empty");
        }
        if (!schema.isValidTicketId(ex.ticket)) {
            try addFinding(arena, findings, rel_dir, "exclude_ticket", "exclude.ticket must be a valid YouTrack ID (e.g. RA8FW-1234)");
        }
        return;
    }

    const sh = manifest.shared;
    if (sh.lanes.len == 0) {
        try addFinding(arena, findings, rel_dir, "lanes_empty", "shared.lanes must list at least one target lane");
    }

    var primary_board: []const u8 = app_zon.inferBoardFromRelDir(rel_dir);
    for (sh.lanes, 0..) |lid, idx| {
        if (!lanes_cfg.isKnownLaneId(lid)) {
            const msg = try std.fmt.allocPrint(arena, "unknown lane '{s}' in shared.lanes", .{lid});
            try findings.append(arena, .{ .rel_dir = rel_dir, .code = "unknown_lane", .message = msg });
        } else if (idx == 0) {
            if (lanes_cfg.findLaneByCanonical(lid)) |l| {
                primary_board = l.board;
            } else if (std.mem.eql(u8, lid, "ra8p1")) {
                primary_board = "ra8p1";
            }
        }
    }

    if (required_lane) |rl| {
        if (!fs_util.sliceContainsStr(sh.lanes, rl.canonical_id)) {
            const msg = try std.fmt.allocPrint(arena, "app under lane root must declare lane '{s}' in shared.lanes", .{rl.canonical_id});
            try findings.append(arena, .{ .rel_dir = rel_dir, .code = "missing_required_lane", .message = msg });
        }
        if (rl.required_sw4_profile) |req_sw4| {
            const got = sh.fixtures.sw4_profile orelse "";
            if (!std.mem.eql(u8, got, req_sw4)) {
                const msg = try std.fmt.allocPrint(arena, "shared.fixtures.sw4_profile '{s}' does not match lane required_sw4_profile '{s}'", .{ got, req_sw4 });
                try findings.append(arena, .{ .rel_dir = rel_dir, .code = "sw4_profile_mismatch", .message = msg });
            }
        }
    }

    if (sh.fixtures.sw4_profile) |prof| {
        if (!std.mem.eql(u8, primary_board, "ra8p1") and !lanes_cfg.hasSw4Profile(primary_board, prof)) {
            const msg = try std.fmt.allocPrint(arena, "unknown sw4_profile '{s}' for board '{s}'", .{ prof, primary_board });
            try findings.append(arena, .{ .rel_dir = rel_dir, .code = "unknown_sw4_profile", .message = msg });
        }
    }

    // Mode-specific completeness and assertion-strength checks.
    switch (sh.mode) {
        .uart_scrape => {
            const exp = sh.expect orelse "";
            if (exp.len == 0) {
                try addFinding(arena, findings, rel_dir, "missing_expect", "uart_scrape mode requires non-empty shared.expect");
            } else if (exp.len < 10 and !sh.expect_short_ok) {
                try addFinding(arena, findings, rel_dir, "short_expect", "shared.expect shorter than 10 chars requires shared.expect_short_ok = true");
            }
            if (sh.expect_negative.len == 0) {
                try addFinding(arena, findings, rel_dir, "missing_expect_negative", "uart_scrape mode requires non-empty shared.expect_negative");
            } else {
                for (sh.expect_negative) |pat| {
                    if (fs_util.trimWhitespace(pat).len == 0) {
                        try addFinding(arena, findings, rel_dir, "empty_expect_negative", "shared.expect_negative entries must be non-empty");
                        break;
                    }
                }
            }
        },
        .alive => {
            var in_active_hil_lane = required_lane != null;
            if (!in_active_hil_lane) {
                for (sh.lanes) |lid| {
                    if (lanes_cfg.findLaneByCanonical(lid) != null) {
                        in_active_hil_lane = true;
                        break;
                    }
                }
            }
            if (in_active_hil_lane) {
                try addFinding(
                    arena,
                    findings,
                    rel_dir,
                    "disallowed_alive_mode",
                    "mode .alive is not permitted in active HIL lanes (silently dropped by HIL); use uart_scrape, rtt_scrape, jlink_memprobe, or explicit .exclude",
                );
            }
        },
        .jlink_memprobe => {
            if (sh.memprobe) |mp| {
                if (mp.symbol.len == 0) {
                    try addFinding(arena, findings, rel_dir, "missing_probe_symbol", "jlink_memprobe requires non-empty shared.memprobe.symbol");
                }
                if (mp.min_advance == 0) {
                    try addFinding(arena, findings, rel_dir, "invalid_min_advance", "jlink_memprobe requires shared.memprobe.min_advance > 0");
                }
                if (mp.failure_symbol) |fsym| {
                    if (fs_util.trimWhitespace(fsym).len == 0) {
                        try addFinding(arena, findings, rel_dir, "empty_failure_symbol", "jlink_memprobe shared.memprobe.failure_symbol must be non-empty when set");
                    }
                } else if (!mp.heartbeat_only) {
                    try addFinding(
                        arena,
                        findings,
                        rel_dir,
                        "missing_failure_symbol",
                        "jlink_memprobe requires shared.memprobe.failure_symbol unless shared.memprobe.heartbeat_only = true",
                    );
                }
            } else {
                try addFinding(arena, findings, rel_dir, "missing_memprobe", "jlink_memprobe mode requires shared.memprobe");
            }
        },
        .rtt_scrape => {
            if (sh.rtt) |rtt| {
                if (rtt.buf_symbol.len == 0 or rtt.buf_bytes == 0) {
                    try addFinding(arena, findings, rel_dir, "invalid_rtt", "rtt_scrape requires non-empty buf_symbol and buf_bytes > 0");
                }
            } else {
                try addFinding(arena, findings, rel_dir, "missing_rtt", "rtt_scrape mode requires shared.rtt");
            }
            const rtt_exp: []const u8 = sh.expect orelse "";
            if (rtt_exp.len == 0) {
                try addFinding(arena, findings, rel_dir, "missing_expect", "rtt_scrape mode requires non-empty shared.expect");
            }
            if (sh.expect_negative.len == 0) {
                try addFinding(arena, findings, rel_dir, "missing_expect_negative", "rtt_scrape mode requires non-empty shared.expect_negative");
            } else {
                for (sh.expect_negative) |pat| {
                    if (fs_util.trimWhitespace(pat).len == 0) {
                        try addFinding(arena, findings, rel_dir, "empty_expect_negative", "shared.expect_negative entries must be non-empty");
                        break;
                    }
                }
            }
        },
        .eth_tcp => {
            if (sh.eth_tcp) |et| {
                if (et.board_ip.len == 0 or et.port == 0) {
                    try addFinding(arena, findings, rel_dir, "invalid_eth_tcp", "eth_tcp requires non-empty board_ip and port > 0");
                }
            } else {
                try addFinding(arena, findings, rel_dir, "missing_eth_tcp", "eth_tcp mode requires shared.eth_tcp");
            }
            if (!sh.fixtures.ethernet) {
                try addFinding(arena, findings, rel_dir, "missing_ethernet_fixture", "eth_tcp mode requires shared.fixtures.ethernet = true");
            }
        },
        .c6_camera_livestream => {
            if (sh.camera_livestream) |cam| {
                if (cam.frame_width == 0 or cam.frame_height == 0) {
                    try addFinding(arena, findings, rel_dir, "invalid_camera_dims", "c6_camera_livestream requires frame_width > 0 and frame_height > 0");
                }
            } else {
                try addFinding(arena, findings, rel_dir, "missing_camera_spec", "c6_camera_livestream mode requires shared.camera_livestream");
            }
        },
    }

    // Fixture fidelity checks.
    switch (sh.fixtures.sd_card) {
        .blank => |b| {
            if (b.size_mib == 0) {
                try addFinding(arena, findings, rel_dir, "invalid_sd_size", "blank sd_card fixture requires size_mib > 0");
            }
        },
        else => {},
    }
    switch (sh.fixtures.touch_script) {
        .sequence => |seq| {
            if (seq.len == 0) {
                try addFinding(arena, findings, rel_dir, "empty_touch_seq", "touch_script.sequence must have at least one tap");
            }
        },
        else => {},
    }

    // Cross-validation against sibling app.zon.
    if (app_meta.has_app_zon) {
        if (app_meta.board) |raw_board| {
            const norm = app_zon.normalizeBoardName(raw_board);
            var matched = false;
            for (sh.lanes) |lid| {
                if (std.mem.eql(u8, lid, norm)) matched = true;
                if (lanes_cfg.findLaneByCanonical(lid)) |l| {
                    if (std.mem.eql(u8, l.board, norm)) matched = true;
                }
            }
            if (!matched) {
                const msg = try std.fmt.allocPrint(arena, "app.zon .board='{s}' conflicts with verify.zon shared.lanes", .{raw_board});
                try findings.append(arena, .{ .rel_dir = rel_dir, .code = "board_mismatch", .message = msg });
            }
            if (manifest.eil.device_override) |dev| {
                if (!std.mem.eql(u8, dev.toBoardName(), norm)) {
                    const msg = try std.fmt.allocPrint(arena, "eil.device_override '{s}' conflicts with app.zon .board='{s}'", .{ dev.toBoardName(), raw_board });
                    try findings.append(arena, .{ .rel_dir = rel_dir, .code = "device_override_mismatch", .message = msg });
                }
            }
        }
        if (app_meta.stack_bytes) |sb| {
            if (manifest.eil.budgets.max_msp_used_bytes) |budget_msp| {
                if (budget_msp > sb) {
                    const msg = try std.fmt.allocPrint(arena, "eil.budgets.max_msp_used_bytes ({d}) exceeds app.zon .stack_bytes ({d})", .{ budget_msp, sb });
                    try findings.append(arena, .{ .rel_dir = rel_dir, .code = "msp_budget_exceeds_stack", .message = msg });
                }
            }
        }
    }

    // EIL budgets, display golden files, and fault scenario validation.
    if (manifest.eil.budgets.max_virtual_ms == 0) {
        try addFinding(arena, findings, rel_dir, "invalid_virtual_ms", "eil.budgets.max_virtual_ms must be > 0");
    }
    if (manifest.eil.budgets.max_instructions == 0) {
        try addFinding(arena, findings, rel_dir, "invalid_instructions", "eil.budgets.max_instructions must be > 0");
    }
    if (manifest.eil.display) |disp| {
        if (disp.golden_file) |gf| {
            const full_gf = try fs_util.joinRel(arena, repo_root, gf);
            if (!fs_util.fileExists(io, full_gf) and !fs_util.dirExists(io, full_gf)) {
                const msg = try std.fmt.allocPrint(arena, "eil.display.golden_file '{s}' does not exist in repo", .{gf});
                try findings.append(arena, .{ .rel_dir = rel_dir, .code = "missing_golden_file", .message = msg });
            }
        }
    }

    var seen_scenarios = std.StringHashMap(void).init(arena);
    for (manifest.eil.fault_scenarios) |fs_item| {
        if (fs_item.name.len == 0) {
            try addFinding(arena, findings, rel_dir, "empty_fault_name", "fault_scenarios entry must have a non-empty name");
        } else {
            const gop = try seen_scenarios.getOrPut(fs_item.name);
            if (gop.found_existing) {
                const msg = try std.fmt.allocPrint(arena, "duplicate fault_scenarios name '{s}'", .{fs_item.name});
                try findings.append(arena, .{ .rel_dir = rel_dir, .code = "duplicate_fault_name", .message = msg });
            }
        }
        if (fs_item.actions.len == 0) {
            try addFinding(arena, findings, rel_dir, "empty_fault_actions", "fault_scenarios entry must define at least one action");
        }
        if (fs_item.expect.max_virtual_ms == 0) {
            try addFinding(arena, findings, rel_dir, "invalid_fault_budget", "fault_scenarios.expect.max_virtual_ms must be > 0");
        }
    }
}

pub fn checkParity(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    verify_overlay: ?[]const u8,
) !ParityReport {
    const lanes_cfg = try hil_lanes.loadHilLanes(arena, io, repo_root);
    var findings: std.ArrayList(ParityFinding) = .empty;
    var checked_dirs = std.StringHashMap(void).init(arena);
    var report: ParityReport = .{};

    // 1. Validate 100% coverage of all apps under ci/hil-lanes.json app_roots.
    for (lanes_cfg.boards) |board| {
        for (board.lanes) |lane| {
            for (lane.app_roots) |app_root| {
                const abs_root = try fs_util.joinRel(arena, repo_root, app_root);
                const subdirs = try fs_util.collectImmediateSubdirs(arena, io, abs_root);
                for (subdirs) |sub| {
                    const rel_dir = try std.fmt.allocPrint(arena, "{s}/{s}", .{ app_root, sub });
                    const dir_abs = try fs_util.joinRel(arena, repo_root, rel_dir);
                    const has_src = fs_util.dirExists(io, try fs_util.joinRel(arena, dir_abs, "src")) or
                        fs_util.fileExists(io, try fs_util.joinRel(arena, dir_abs, "app.zon")) or
                        fs_util.fileExists(io, try fs_util.joinRel(arena, dir_abs, "hil.conf"));
                    if (!has_src) continue;

                    report.lane_root_apps += 1;
                    try checked_dirs.put(rel_dir, {});
                    try checkOneApp(gpa, arena, io, repo_root, verify_overlay, rel_dir, &lanes_cfg, lane, &report, &findings);
                }
            }
        }
    }

    // 2. Validate RA8P1 EIL-only foundation apps that have app.zon / hil.conf / verify.zon.
    const ra8p1_root = try fs_util.joinRel(arena, repo_root, "examples/ra8p1_foundation");
    const ra8p1_subs = try fs_util.collectImmediateSubdirs(arena, io, ra8p1_root);
    for (ra8p1_subs) |sub| {
        const rel_dir = try std.fmt.allocPrint(arena, "examples/ra8p1_foundation/{s}", .{sub});
        if (checked_dirs.contains(rel_dir)) continue;
        const dir_abs = try fs_util.joinRel(arena, repo_root, rel_dir);
        const has_app_or_hil = fs_util.fileExists(io, try fs_util.joinRel(arena, dir_abs, "app.zon")) or
            fs_util.fileExists(io, try fs_util.joinRel(arena, dir_abs, "hil.conf")) or
            (try resolveVerifyZonPath(arena, io, repo_root, verify_overlay, rel_dir)) != null;
        if (!has_app_or_hil) continue;

        try checked_dirs.put(rel_dir, {});
        try checkOneApp(gpa, arena, io, repo_root, verify_overlay, rel_dir, &lanes_cfg, null, &report, &findings);
    }

    // 3. Validate any additional verify.zon files present in repo or overlay.
    var extra_files: std.ArrayList([]const u8) = .empty;
    for ([_][]const u8{ "examples", "apps/board" }) |sub| {
        try fs_util.collectFilesRecursive(arena, io, try fs_util.joinRel(arena, repo_root, sub), &.{ "build", "zig-out", ".zig-cache" }, &extra_files);
        if (verify_overlay) |ov| {
            try fs_util.collectFilesRecursive(arena, io, try fs_util.joinRel(arena, ov, sub), &.{ "build", "zig-out", ".zig-cache" }, &extra_files);
        }
    }
    for (extra_files.items) |fp| {
        if (!std.mem.eql(u8, std.fs.path.basename(fp), "verify.zon")) continue;
        const dir_abs = std.fs.path.dirname(fp) orelse continue;
        const rel_dir = if (verify_overlay) |ov|
            (if (std.mem.startsWith(u8, dir_abs, ov)) fs_util.relativeTo(ov, dir_abs) else fs_util.relativeTo(repo_root, dir_abs))
        else
            fs_util.relativeTo(repo_root, dir_abs);
        if (checked_dirs.contains(rel_dir)) continue;
        try checked_dirs.put(rel_dir, {});
        try checkOneApp(gpa, arena, io, repo_root, verify_overlay, rel_dir, &lanes_cfg, lanes_cfg.findLaneForRelDir(rel_dir), &report, &findings);
    }

    report.findings = try findings.toOwnedSlice(arena);
    return report;
}

fn checkOneApp(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    verify_overlay: ?[]const u8,
    rel_dir: []const u8,
    lanes_cfg: *const hil_lanes.HilLanesConfig,
    required_lane: ?hil_lanes.LaneSpec,
    report: *ParityReport,
    findings: *std.ArrayList(ParityFinding),
) !void {
    const vpath = (try resolveVerifyZonPath(arena, io, repo_root, verify_overlay, rel_dir)) orelse {
        try addFinding(arena, findings, rel_dir, "missing_verify_zon", "app under verification root is missing sibling verify.zon");
        return;
    };

    const zsrc = fs_util.readFileAllocZ(arena, io, vpath) catch |e| {
        const msg = try std.fmt.allocPrint(arena, "failed reading verify.zon: {s}", .{@errorName(e)});
        try findings.append(arena, .{ .rel_dir = rel_dir, .code = "read_error", .message = msg });
        return;
    };

    var vdiag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    const manifest = schema.parseVerifyZon(gpa, arena, zsrc, &vdiag) catch |e| {
        const msg = try std.fmt.allocPrint(arena, "invalid verify.zon syntax/schema: {s}", .{@errorName(e)});
        try findings.append(arena, .{ .rel_dir = rel_dir, .code = "parse_error", .message = msg });
        return;
    };

    report.checked_apps += 1;
    if (manifest.exclude != null) report.excluded_apps += 1;

    const dir_abs = try fs_util.joinRel(arena, repo_root, rel_dir);
    const dir_base = std.fs.path.basename(rel_dir);
    var app_diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    const app_meta = app_zon.loadAppMeta(gpa, arena, io, dir_abs, dir_base, &app_diag) catch |e| {
        const msg = try std.fmt.allocPrint(arena, "failed parsing sibling app.zon: {s}", .{@errorName(e)});
        try findings.append(arena, .{ .rel_dir = rel_dir, .code = "app_zon_parse_error", .message = msg });
        return;
    };

    try validateManifest(arena, io, repo_root, rel_dir, manifest, app_meta, lanes_cfg, required_lane, findings);
}

fn addFinding(
    arena: std.mem.Allocator,
    findings: *std.ArrayList(ParityFinding),
    rel_dir: []const u8,
    code: []const u8,
    msg: []const u8,
) !void {
    try findings.append(arena, .{
        .rel_dir = try arena.dupe(u8, rel_dir),
        .code = code,
        .message = msg,
    });
}
