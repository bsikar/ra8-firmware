//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_verify` CLI entrypoint (RFC 0002 Rev 2 §2).

const std = @import("std");
const rv = @import("ra8_verify");

fn printUsage(w: *std.Io.Writer) !void {
    try w.writeAll(
        \\usage: ra8_verify <subcommand> [options]
        \\
        \\subcommands:
        \\  check-parity           Validate <app>/verify.zon coverage & cross-check app.zon + ci/hil-lanes.json
        \\                         [--repo-root <dir>] [--verify-overlay <dir>] [--json]
        \\  manifest export-json   Emit zig-out/verify/manifest.json for star-hil & ra8_eil
        \\                         [--repo-root <dir>] [--verify-overlay <dir>] [--out <path>|-]
        \\                         [--board <board>] [--lane <lane>]
        \\  affected               Compute transitive lib -> app.zon -> verify.zon -> Tier-2 closure
        \\                         [--repo-root <dir>] [--verify-overlay <dir>]
        \\                         [--changed <f1,f2,...>] [--changed-file <path>] [--json]
        \\  convert                Convert legacy <app>/hil.conf + emu_fixtures -> <app>/verify.zon
        \\                         [--repo-root <dir>] [--dry-run | --write | --out-dir <dir>] [--json]
        \\  diff-legacy            Diff-verify <app>/verify.zon 1:1 against legacy hil.conf + emu_fixtures
        \\                         [--repo-root <dir>] [--verify-overlay <dir>] [--json]
        \\  validate <file>        Parse and validate a single verify.zon file
        \\
    );
    try w.flush();
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const gpa = init.gpa;
    const arena = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(arena);

    var stdout_buf: [8192]u8 = undefined;
    var stderr_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);

    if (argv.len < 2 or std.mem.eql(u8, argv[1], "-h") or std.mem.eql(u8, argv[1], "--help")) {
        try printUsage(&stdout.interface);
        return 0;
    }

    const env_root = init.environ_map.get("RA8_REPO_ROOT");
    const sub = argv[1];
    const rest = argv[2..];

    if (std.mem.eql(u8, sub, "check-parity")) {
        return cmdCheckParity(gpa, arena, io, env_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "manifest")) {
        return cmdManifest(gpa, arena, io, env_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "affected")) {
        return cmdAffected(gpa, arena, io, env_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "convert")) {
        return cmdConvert(gpa, arena, io, env_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "diff-legacy")) {
        return cmdDiffLegacy(gpa, arena, io, env_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "validate")) {
        return cmdValidate(gpa, arena, io, rest, &stdout.interface, &stderr.interface);
    }

    try stderr.interface.print("ra8_verify: unknown subcommand '{s}'\n", .{sub});
    try stderr.interface.flush();
    return 2;
}

fn cmdCheckParity(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    env_root: ?[]const u8,
    args: []const []const u8,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var root_override: ?[]const u8 = env_root;
    var overlay: ?[]const u8 = null;
    var as_json = false;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--repo-root") and i + 1 < args.len) {
            i += 1;
            root_override = args[i];
        } else if (std.mem.eql(u8, args[i], "--verify-overlay") and i + 1 < args.len) {
            i += 1;
            overlay = try rv.fs_util.normalizeTrimmed(arena, args[i]);
        } else if (std.mem.eql(u8, args[i], "--json")) {
            as_json = true;
        } else {
            try err.print("check-parity: unknown arg '{s}'\n", .{args[i]});
            try err.flush();
            return 2;
        }
    }

    const repo_root = try rv.fs_util.resolveRepoRoot(arena, io, root_override);
    const report = try rv.parity.checkParity(gpa, arena, io, repo_root, overlay);

    if (as_json) {
        try out.print("{{\"ok\":{},\"lane_root_apps\":{d},\"checked_apps\":{d},\"excluded_apps\":{d},\"findings\":[", .{
            report.ok(),
            report.lane_root_apps,
            report.checked_apps,
            report.excluded_apps,
        });
        for (report.findings, 0..) |f, fi| {
            if (fi > 0) try out.writeByte(',');
            try out.writeAll("{\"rel_dir\":");
            try rv.fs_util.writeJsonString(out, f.rel_dir);
            try out.writeAll(",\"code\":");
            try rv.fs_util.writeJsonString(out, f.code);
            try out.writeAll(",\"message\":");
            try rv.fs_util.writeJsonString(out, f.message);
            try out.writeByte('}');
        }
        try out.writeAll("]}\n");
    } else if (report.ok()) {
        try out.print("PASS check-parity: {d} apps validated ({d} lane-root, {d} excluded)\n", .{
            report.checked_apps,
            report.lane_root_apps,
            report.excluded_apps,
        });
    } else {
        for (report.findings) |f| {
            try err.print("FAIL [{s}] {s}: {s}\n", .{ f.code, f.rel_dir, f.message });
        }
        try err.print("FAIL check-parity: {d} finding(s) across {d} checked app(s)\n", .{
            report.findings.len,
            report.checked_apps,
        });
        try err.flush();
    }
    try out.flush();
    return if (report.ok()) 0 else 1;
}

fn cmdManifest(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    env_root: ?[]const u8,
    args: []const []const u8,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    if (args.len < 1 or !std.mem.eql(u8, args[0], "export-json")) {
        try err.writeAll("usage: ra8_verify manifest export-json [--repo-root <dir>] [--verify-overlay <dir>] [--out <path>|-] [--board <board>] [--lane <lane>]\n");
        try err.flush();
        return 2;
    }

    var root_override: ?[]const u8 = env_root;
    var opts: rv.manifest.ExportOptions = .{};
    var out_path: ?[]const u8 = null;

    var i: usize = 1;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--repo-root") and i + 1 < args.len) {
            i += 1;
            root_override = args[i];
        } else if (std.mem.eql(u8, args[i], "--verify-overlay") and i + 1 < args.len) {
            i += 1;
            opts.verify_overlay = try rv.fs_util.normalizeTrimmed(arena, args[i]);
        } else if (std.mem.eql(u8, args[i], "--out") and i + 1 < args.len) {
            i += 1;
            out_path = args[i];
        } else if (std.mem.eql(u8, args[i], "--board") and i + 1 < args.len) {
            i += 1;
            opts.board_filter = args[i];
        } else if (std.mem.eql(u8, args[i], "--lane") and i + 1 < args.len) {
            i += 1;
            opts.lane_filter = args[i];
        } else {
            try err.print("manifest export-json: unknown arg '{s}'\n", .{args[i]});
            try err.flush();
            return 2;
        }
    }

    const repo_root = try rv.fs_util.resolveRepoRoot(arena, io, root_override);
    var aw: std.Io.Writer.Allocating = .init(arena);
    const count = try rv.manifest.exportManifestJson(gpa, arena, io, repo_root, opts, &aw.writer);
    const json_bytes = try aw.toOwnedSlice();

    const target_path = out_path orelse try rv.fs_util.joinRel(arena, repo_root, "zig-out/verify/manifest.json");
    if (std.mem.eql(u8, target_path, "-")) {
        try out.writeAll(json_bytes);
        try out.flush();
    } else {
        try rv.fs_util.writeFile(io, target_path, json_bytes);
        try out.print("OK exported {d} case(s) to {s}\n", .{ count, target_path });
        try out.flush();
    }
    return 0;
}

fn cmdAffected(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    env_root: ?[]const u8,
    args: []const []const u8,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var root_override: ?[]const u8 = env_root;
    var overlay: ?[]const u8 = null;
    var changed: std.ArrayList([]const u8) = .empty;
    var as_json = false;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--repo-root") and i + 1 < args.len) {
            i += 1;
            root_override = args[i];
        } else if (std.mem.eql(u8, args[i], "--verify-overlay") and i + 1 < args.len) {
            i += 1;
            overlay = try rv.fs_util.normalizeTrimmed(arena, args[i]);
        } else if (std.mem.eql(u8, args[i], "--changed") and i + 1 < args.len) {
            i += 1;
            var it = std.mem.splitAny(u8, args[i], ",\n");
            while (it.next()) |tok| {
                const t = rv.fs_util.trimWhitespace(tok);
                if (t.len > 0) try changed.append(arena, t);
            }
        } else if (std.mem.eql(u8, args[i], "--changed-file") and i + 1 < args.len) {
            i += 1;
            const txt = try rv.fs_util.readFileAlloc(arena, io, args[i]);
            var it = std.mem.splitScalar(u8, txt, '\n');
            while (it.next()) |line| {
                const t = rv.fs_util.trimWhitespace(line);
                if (t.len > 0) try changed.append(arena, t);
            }
        } else if (std.mem.eql(u8, args[i], "--json")) {
            as_json = true;
        } else {
            try err.print("affected: unknown arg '{s}'\n", .{args[i]});
            try err.flush();
            return 2;
        }
    }

    const repo_root = try rv.fs_util.resolveRepoRoot(arena, io, root_override);
    const report = try rv.affected.computeAffected(gpa, arena, io, repo_root, overlay, changed.items);

    if (as_json) {
        try rv.affected.writeAffectedJson(out, report);
    } else {
        try out.print("mode={s} arm_build_dirty={} eil_harness_dirty={} ra8_verify_dirty={}\n", .{
            report.mode,
            report.arm_build_dirty,
            report.eil_harness_dirty,
            report.ra8_verify_dirty,
        });
        try out.print("ek-ra8d2={s}({d}) fpb-ra8e1={s}({d}) fpb-ra4t1={s}({d}) ra8p1={s}({d}) tier2={d}\n", .{
            report.ek_ra8d2.mode,
            report.ek_ra8d2.apps.len,
            report.fpb_ra8e1.mode,
            report.fpb_ra8e1.apps.len,
            report.fpb_ra4t1.mode,
            report.fpb_ra4t1.apps.len,
            report.ra8p1.mode,
            report.ra8p1.apps.len,
            report.tier2_suites.len,
        });
    }
    try out.flush();
    return 0;
}

fn cmdConvert(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    env_root: ?[]const u8,
    args: []const []const u8,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var root_override: ?[]const u8 = env_root;
    var write_in_place = false;
    var out_dir: ?[]const u8 = null;
    var as_json = false;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--repo-root") and i + 1 < args.len) {
            i += 1;
            root_override = args[i];
        } else if (std.mem.eql(u8, args[i], "--dry-run")) {
            write_in_place = false;
            out_dir = null;
        } else if (std.mem.eql(u8, args[i], "--write")) {
            write_in_place = true;
        } else if (std.mem.eql(u8, args[i], "--out-dir") and i + 1 < args.len) {
            i += 1;
            out_dir = try rv.fs_util.normalizeTrimmed(arena, args[i]);
        } else if (std.mem.eql(u8, args[i], "--json")) {
            as_json = true;
        } else {
            try err.print("convert: unknown arg '{s}'\n", .{args[i]});
            try err.flush();
            return 2;
        }
    }

    const repo_root = try rv.fs_util.resolveRepoRoot(arena, io, root_override);
    const s = try rv.hil_conf.runConvertAll(gpa, arena, io, repo_root, write_in_place, out_dir);

    if (as_json) {
        try out.print("{{\"discovered\":{d},\"converted\":{d},\"written\":{d},\"failed\":{d}}}\n", .{
            s.discovered,
            s.converted,
            s.written,
            s.failed,
        });
    } else {
        for (s.errors) |e| try err.print("FAIL convert: {s}\n", .{e});
        try out.print("convert: discovered={d} converted={d} written={d} failed={d}\n", .{
            s.discovered,
            s.converted,
            s.written,
            s.failed,
        });
    }
    try err.flush();
    try out.flush();
    return if (s.failed == 0) 0 else 1;
}

fn cmdDiffLegacy(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    env_root: ?[]const u8,
    args: []const []const u8,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var root_override: ?[]const u8 = env_root;
    var overlay: ?[]const u8 = null;
    var as_json = false;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--repo-root") and i + 1 < args.len) {
            i += 1;
            root_override = args[i];
        } else if (std.mem.eql(u8, args[i], "--verify-overlay") and i + 1 < args.len) {
            i += 1;
            overlay = try rv.fs_util.normalizeTrimmed(arena, args[i]);
        } else if (std.mem.eql(u8, args[i], "--json")) {
            as_json = true;
        } else {
            try err.print("diff-legacy: unknown arg '{s}'\n", .{args[i]});
            try err.flush();
            return 2;
        }
    }

    const repo_root = try rv.fs_util.resolveRepoRoot(arena, io, root_override);
    const r = try rv.diff_legacy.runDiffLegacy(gpa, arena, io, repo_root, overlay);

    if (as_json) {
        try out.print("{{\"ok\":{},\"total_legacy\":{d},\"matched\":{d},\"targets\":{{\"ek-ra8d2\":{d},\"fpb-ra8e1\":{d},\"fpb-ra4t1\":{d},\"ra8p1\":{d}}},\"diffs\":{d}}}\n", .{
            r.ok(),
            r.total_legacy,
            r.matched,
            r.ek_ra8d2,
            r.fpb_ra8e1,
            r.fpb_ra4t1,
            r.ra8p1,
            r.diffs.len,
        });
    } else if (r.ok()) {
        try out.print("PASS diff-legacy: {d}/{d} matched 1:1 (ek-ra8d2={d}, fpb-ra8e1={d}, fpb-ra4t1={d}, ra8p1={d})\n", .{
            r.matched,
            r.total_legacy,
            r.ek_ra8d2,
            r.fpb_ra8e1,
            r.fpb_ra4t1,
            r.ra8p1,
        });
    } else {
        for (r.diffs) |d| try err.print("DIFF {s} [{s}]: {s}\n", .{ d.rel_dir, d.field, d.detail });
        try err.print("FAIL diff-legacy: {d} diff(s), {d}/{d} matched\n", .{ r.diffs.len, r.matched, r.total_legacy });
        try err.flush();
    }
    try out.flush();
    return if (r.ok()) 0 else 1;
}

fn cmdValidate(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: std.Io,
    args: []const []const u8,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    if (args.len < 1) {
        try err.writeAll("usage: ra8_verify validate <verify.zon>\n");
        try err.flush();
        return 2;
    }
    const zsrc = try rv.fs_util.readFileAllocZ(arena, io, args[0]);
    var diag: std.zon.parse.Diagnostics = .{ .errors = &.{} };
    const m = rv.schema.parseVerifyZon(gpa, arena, zsrc, &diag) catch |e| {
        try err.print("FAIL validate {s}: {s}\n", .{ args[0], @errorName(e) });
        try err.flush();
        return 1;
    };
    try out.print("PASS validate {s}: schema_version={d} mode={s} lanes={d}\n", .{
        args[0],
        m.schema_version,
        @tagName(m.shared.mode),
        m.shared.lanes.len,
    });
    try out.flush();
    return 0;
}
