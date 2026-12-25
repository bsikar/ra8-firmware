//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/checks/audit_init_order.py: walk every example src/main.c
//! and src/main.zig at any depth, enforce APP_FLOOR >= 150 and canonical
//! CGC -> MSTP -> IOPORT -> TIME -> ISR_CORE -> peripheral init ordering.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const app_floor: usize = 150;
pub const rank_cgc: u32 = 10;
pub const rank_mstp: u32 = 20;
pub const rank_ioport: u32 = 30;
pub const rank_time: u32 = 35;
pub const rank_isr_core: u32 = 38;
pub const rank_peripheral: u32 = 100;

const RankEntry = struct { prefix: []const u8, rank: u32 };
const rank_table = [_]RankEntry{
    .{ .prefix = "ra8_cgc_init", .rank = rank_cgc },
    .{ .prefix = "ra8_cgc_get_clock_hz", .rank = rank_cgc },
    .{ .prefix = "ra8_mstp_init", .rank = rank_mstp },
    .{ .prefix = "ra8_pfs_init", .rank = rank_ioport },
    .{ .prefix = "ra8_pfs_route", .rank = rank_ioport },
    .{ .prefix = "ra8_gpio_init", .rank = rank_ioport },
    .{ .prefix = "ra8_gpio_output_init", .rank = rank_ioport },
    .{ .prefix = "ra8_gpio_input_init", .rank = rank_ioport },
    .{ .prefix = "ra8_port_init", .rank = rank_ioport },
    .{ .prefix = "ra8_pin_validator", .rank = rank_ioport },
    .{ .prefix = "ra8_time_init", .rank = rank_time },
    .{ .prefix = "ra8_systick_init", .rank = rank_time },
    .{ .prefix = "ra8_icu_init", .rank = rank_isr_core },
    .{ .prefix = "ra8_isr_init", .rank = rank_isr_core },
};

pub const InitCall = struct {
    name: []const u8,
    line: usize,
    rank: u32,
};

pub const Violation = struct {
    prev: InitCall,
    cur: InitCall,
};

pub const AppAudit = struct {
    app: []const u8,
    main_path: []const u8,
    calls: []InitCall,
    violations: []Violation,
};

fn isIdentChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_';
}

fn rankFor(alloc: std.mem.Allocator, symbol: []const u8) !u32 {
    const lower = try fs_util.toLowerAlloc(alloc, symbol);
    defer alloc.free(lower);
    for (rank_table) |entry| {
        if (std.mem.startsWith(u8, lower, entry.prefix)) return entry.rank;
    }
    return rank_peripheral;
}

fn isInitCall(alloc: std.mem.Allocator, symbol: []const u8) !bool {
    const lower = try fs_util.toLowerAlloc(alloc, symbol);
    defer alloc.free(lower);
    if (std.mem.eql(u8, lower, "ra8_cgc_get_clock_hz")) return true;
    return std.mem.endsWith(u8, lower, "_init") or
        std.mem.endsWith(u8, lower, "_pins_init") or
        std.mem.indexOf(u8, lower, "_init_") != null;
}

fn containsMainSig(line: []const u8) bool {
    const sigs = [_][]const u8{ "int main", "int32_t main", "void main", "fn main(" };
    for (sigs) |sig| {
        if (std.mem.indexOf(u8, line, sig)) |idx| {
            const after_sig = line[idx + sig.len ..];
            const trimmed = std.mem.trimStart(u8, after_sig, " \t");
            if (std.mem.endsWith(u8, sig, "(") or (trimmed.len > 0 and trimmed[0] == '(')) {
                return true;
            }
        }
    }
    return false;
}

fn countChar(s: []const u8, ch: u8) i32 {
    var n: i32 = 0;
    for (s) |c| {
        if (c == ch) n += 1;
    }
    return n;
}

pub fn extractCalls(alloc: std.mem.Allocator, text: []const u8) ![]InitCall {
    var calls: std.ArrayList(InitCall) = .empty;
    var in_main = false;
    var depth: i32 = 0;
    var lineno: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        lineno += 1;
        const line = std.mem.trimEnd(u8, raw_line, "\r");
        const stripped = std.mem.trimStart(u8, line, " \t");
        if (std.mem.startsWith(u8, stripped, "//") or
            std.mem.startsWith(u8, stripped, "/*") or
            std.mem.startsWith(u8, stripped, "*"))
        {
            continue;
        }
        if (!in_main) {
            if (containsMainSig(line)) {
                in_main = true;
                depth = countChar(line, '{') - countChar(line, '}');
                if (depth < 0) depth = 0;
            }
            continue;
        }
        depth += countChar(line, '{') - countChar(line, '}');
        if (depth <= 0) {
            in_main = false;
            continue;
        }

        // Scan `ra8_<ident>(` and `ra8_board_<ident>(` calls (case-insensitive prefix `ra8_`).
        var i: usize = 0;
        while (i + 4 < line.len) : (i += 1) {
            if (i > 0 and isIdentChar(line[i - 1])) continue;
            if (!std.ascii.eqlIgnoreCase(line[i .. i + 4], "ra8_")) continue;
            var j = i + 4;
            while (j < line.len and isIdentChar(line[j])) : (j += 1) {}
            if (j < line.len and line[j] == '(') {
                const sym = line[i..j];
                if (try isInitCall(alloc, sym)) {
                    try calls.append(alloc, .{
                        .name = try alloc.dupe(u8, sym),
                        .line = lineno,
                        .rank = try rankFor(alloc, sym),
                    });
                }
            }
            i = j;
        }
    }
    return calls.items;
}

pub fn auditApp(alloc: std.mem.Allocator, io: std.Io, app: []const u8, main_path: []const u8) !AppAudit {
    const text = try fs_util.readFileAlloc(alloc, io, main_path, 2 * 1024 * 1024);
    const calls = try extractCalls(alloc, text);
    var violations: std.ArrayList(Violation) = .empty;
    var prev: ?InitCall = null;
    for (calls) |call| {
        if (prev) |p| {
            if (call.rank < p.rank) {
                try violations.append(alloc, .{ .prev = p, .cur = call });
            }
        }
        prev = call;
    }
    return .{
        .app = app,
        .main_path = main_path,
        .calls = calls,
        .violations = violations.items,
    };
}

pub const AppEntry = struct { app: []const u8, main_path: []const u8 };

pub fn collectApps(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]AppEntry {
    const examples_dir = try std.fs.path.join(alloc, &.{ repo_root, "examples" });
    var files: std.ArrayList([]const u8) = .empty;
    try fs_util.collectFilesRecursive(alloc, io, examples_dir, &.{ "build", ".zig-cache", "zig-out" }, &files);
    var out: std.ArrayList(AppEntry) = .empty;
    for (files.items) |p| {
        const base = std.fs.path.basename(p);
        if (!std.mem.eql(u8, base, "main.c") and !std.mem.eql(u8, base, "main.zig")) continue;
        const src_dir = std.fs.path.dirname(p) orelse continue;
        if (!std.mem.eql(u8, std.fs.path.basename(src_dir), "src")) continue;
        const app_dir = std.fs.path.dirname(src_dir) orelse continue;
        try out.append(alloc, .{
            .app = try alloc.dupe(u8, std.fs.path.basename(app_dir)),
            .main_path = p,
        });
    }
    return out.items;
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    default_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    var repo_root = default_root;
    var report_path: ?[]const u8 = null;
    var strict = true;
    var selftest = false;

    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const a = args[i];
        if (std.mem.eql(u8, a, "--selftest")) {
            selftest = true;
        } else if (std.mem.eql(u8, a, "--no-strict")) {
            strict = false;
        } else if (std.mem.eql(u8, a, "--strict")) {
            strict = true;
        } else if (std.mem.eql(u8, a, "--repo-root") and i + 1 < args.len) {
            i += 1;
            repo_root = args[i];
        } else if (std.mem.eql(u8, a, "--report") and i + 1 < args.len) {
            i += 1;
            report_path = args[i];
        }
    }
    if (selftest) return try runSelftest(alloc, io, default_root, stdout, stderr);

    const apps_list = try collectApps(alloc, io, repo_root);
    if (apps_list.len < app_floor) {
        try stderr.print("audit_init_order: FATAL -- discovered only {d} app(s) under {s}/examples, below the floor of {d}.\n", .{ apps_list.len, repo_root, app_floor });
        try stderr.flush();
        return 2;
    }

    var bad_count: usize = 0;
    var audits: std.ArrayList(AppAudit) = .empty;
    for (apps_list) |entry| {
        const a = try auditApp(alloc, io, entry.app, entry.main_path);
        try audits.append(alloc, a);
        if (a.violations.len == 0) continue;
        bad_count += 1;
        const rel = if (std.mem.startsWith(u8, a.main_path, repo_root))
            std.mem.trimStart(u8, a.main_path[repo_root.len..], "/")
        else
            a.main_path;
        for (a.violations) |v| {
            try stdout.print("WARN {s}: {s}:{d}: {s} (rank {d}) follows {s} (rank {d}) at line {d}\n", .{
                a.app, rel, v.cur.line, v.cur.name, v.cur.rank, v.prev.name, v.prev.rank, v.prev.line,
            });
        }
    }
    if (report_path) |rp| {
        var md: std.ArrayList(u8) = .empty;
        try md.appendSlice(alloc, "# RA8 Firmware Init-Order Audit\n\n");
        try md.appendSlice(alloc, try std.fmt.allocPrint(alloc, "Audited **{d}** applications (`{d}` with warnings).\n", .{ audits.items.len, bad_count }));
        try fs_util.writeFile(io, rp, md.items);
        try stdout.print("Report written to {s}\n", .{rp});
    }
    try stdout.print("audit_init_order: {d} apps audited, {d} with violations.\n", .{ audits.items.len, bad_count });
    try stdout.flush();
    return if (strict and bad_count > 0) 1 else 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const tmp_base = "/tmp/ra8-dev-audit-selftest";
    _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};
    defer _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};

    const main_c = try std.fs.path.join(alloc, &.{ tmp_base, "examples/tier/group/deep/app/src/main.c" });
    try fs_util.writeFile(io, main_c, "int main(void)\n{\n  ra8_cgc_init();\n  ra8_mstp_init();\n  ra8_sci_init();\n  return 0;\n}\n");
    const found = try collectApps(alloc, io, tmp_base);
    if (found.len != 1) {
        try stderr.writeAll("FAIL audit-init selftest: nested discovery failed\n");
        try stderr.flush();
        return 1;
    }
    const ok_audit = try auditApp(alloc, io, "app", main_c);
    if (ok_audit.calls.len != 3 or ok_audit.violations.len != 0) {
        try stderr.writeAll("FAIL audit-init selftest: good order flagged\n");
        try stderr.flush();
        return 1;
    }
    try fs_util.writeFile(io, main_c, "int main(void)\n{\n  ra8_sci_init();\n  ra8_cgc_init();\n  return 0;\n}\n");
    const bad_audit = try auditApp(alloc, io, "app", main_c);
    if (bad_audit.violations.len == 0) {
        try stderr.writeAll("FAIL audit-init selftest: inverted order missed\n");
        try stderr.flush();
        return 1;
    }
    const live = try collectApps(alloc, io, repo_root);
    if (live.len < app_floor) {
        try stderr.print("FAIL audit-init selftest: live discovery {d} < {d}\n", .{ live.len, app_floor });
        try stderr.flush();
        return 1;
    }
    try stdout.print("ra8_dev audit-init --selftest: PASS ({d} live apps >= {d})\n", .{ live.len, app_floor });
    try stdout.flush();
    return 0;
}

test "audit_init assigns canonical ranks in CGC -> MSTP -> IOPORT -> TIME -> ISR order" {
    const testing = std.testing;
    const r_cgc = try rankFor(testing.allocator, "ra8_cgc_init");
    const r_mstp = try rankFor(testing.allocator, "ra8_mstp_init");
    const r_pfs = try rankFor(testing.allocator, "ra8_pfs_init");
    const r_time = try rankFor(testing.allocator, "ra8_time_init");
    const r_isr = try rankFor(testing.allocator, "ra8_isr_init");
    const r_periph = try rankFor(testing.allocator, "ra8_spi_init");
    try testing.expect(r_cgc < r_mstp and r_mstp < r_pfs and r_pfs < r_time and r_time < r_isr and r_isr < r_periph);
    try testing.expect(try isInitCall(testing.allocator, "ra8_cgc_init"));
    try testing.expect(!try isInitCall(testing.allocator, "ra8_gpio_write"));
}
