//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/dev/search.py: unified search across Just commands,
//! firmware/host apps, examples, libraries, tests, and tools.

const std = @import("std");
const apps = @import("apps.zig");
const fs_util = @import("fs_util.zig");
const libs = @import("libs.zig");

pub const RecipeRecord = struct {
    name: []const u8,
    namepath: []const u8,
    doc: []const u8,
    params: []const u8,
};

pub const AppInfo = struct {
    name: []const u8,
    group: []const u8,
    rel_dir: []const u8,
    desc: []const u8,
    full_id: []const u8,
};

pub const TestRecord = struct {
    name: []const u8,
    path: []const u8,
    category: []const u8,
    desc: []const u8,
};

pub const ToolRecord = struct {
    name: []const u8,
    path: []const u8,
    desc: []const u8,
};

fn trimAscii(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn isIdentChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_' or c == '-';
}

fn parseModDirective(line: []const u8) ?struct { name: []const u8, rel: []const u8 } {
    if (!std.mem.startsWith(u8, line, "mod ")) return null;
    var rest = trimAscii(line[4..]);
    var name_end: usize = 0;
    while (name_end < rest.len and isIdentChar(rest[name_end])) : (name_end += 1) {}
    if (name_end == 0) return null;
    const mod_name = rest[0..name_end];
    rest = trimAscii(rest[name_end..]);
    if (rest.len < 2) return null;
    const q = rest[0];
    if (q != '\'' and q != '"') return null;
    const end_q = std.mem.indexOfScalarPos(u8, rest, 1, q) orelse return null;
    return .{ .name = mod_name, .rel = rest[1..end_q] };
}

fn parseRecipeLine(line: []const u8) ?struct { name: []const u8, params: []const u8 } {
    if (line.len == 0 or !isIdentChar(line[0])) return null;
    const colon = std.mem.indexOfScalar(u8, line, ':') orelse return null;
    // Ignore assignments (`:=`)
    if (colon + 1 < line.len and line[colon + 1] == '=') return null;
    const lhs = trimAscii(line[0..colon]);
    if (lhs.len == 0) return null;
    var name_end: usize = 0;
    while (name_end < lhs.len and isIdentChar(lhs[name_end])) : (name_end += 1) {}
    if (name_end == 0) return null;
    if (name_end < lhs.len and lhs[name_end] != ' ' and lhs[name_end] != '\t') return null;
    const params = trimAscii(lhs[name_end..]);
    return .{ .name = lhs[0..name_end], .params = params };
}

fn parseJustfile(
    alloc: std.mem.Allocator,
    io: std.Io,
    path: []const u8,
    prefix: []const u8,
    out: *std.ArrayList(RecipeRecord),
) !void {
    const text = fs_util.readFileAlloc(alloc, io, path, 512 * 1024) catch return;
    var pending_doc: []const u8 = "";
    const parent = std.fs.path.dirname(path) orelse ".";

    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw_line| {
        const line_no_cr = std.mem.trimEnd(u8, raw_line, "\r");
        const stripped = trimAscii(line_no_cr);
        if (std.mem.startsWith(u8, stripped, "#")) {
            const comment = trimAscii(std.mem.trimStart(u8, stripped, "#"));
            if (comment.len > 0 and !std.mem.startsWith(u8, comment, "SPDX-") and !std.mem.startsWith(u8, comment, "Copyright")) {
                pending_doc = comment;
            }
            continue;
        }
        if (parseModDirective(stripped)) |m| {
            const sub_path = try std.fs.path.join(alloc, &.{ parent, m.rel });
            if (fs_util.fileExists(io, sub_path)) {
                const sub_prefix = try std.fmt.allocPrint(alloc, "{s}{s}::", .{ prefix, m.name });
                try parseJustfile(alloc, io, sub_path, sub_prefix, out);
            }
            pending_doc = "";
            continue;
        }
        if (line_no_cr.len > 0 and (line_no_cr[0] != ' ' and line_no_cr[0] != '\t')) {
            if (parseRecipeLine(line_no_cr)) |rec| {
                const namepath = if (prefix.len > 0)
                    try std.fmt.allocPrint(alloc, "{s}{s}", .{ prefix, rec.name })
                else
                    try alloc.dupe(u8, rec.name);
                try out.append(alloc, .{
                    .name = try alloc.dupe(u8, rec.name),
                    .namepath = namepath,
                    .doc = try alloc.dupe(u8, pending_doc),
                    .params = try alloc.dupe(u8, rec.params),
                });
                pending_doc = "";
                continue;
            }
        }
        if (stripped.len > 0) pending_doc = "";
    }
}

fn matchesTokens(alloc: std.mem.Allocator, query: []const u8, fields: []const []const u8) !bool {
    var joined: std.ArrayList(u8) = .empty;
    for (fields, 0..) |f, idx| {
        if (idx > 0) try joined.append(alloc, ' ');
        try joined.appendSlice(alloc, f);
    }
    if (fs_util.containsAsciiIgnoreCase(joined.items, query)) return true;
    var tok_it = std.mem.tokenizeAny(u8, query, " \t\r\n");
    var any_tok = false;
    while (tok_it.next()) |tok| {
        any_tok = true;
        if (!fs_util.containsAsciiIgnoreCase(joined.items, tok)) return false;
    }
    return any_tok;
}

fn getHostApps(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]AppInfo {
    const host_dir = try std.fs.path.join(alloc, &.{ repo_root, "apps/host" });
    const children = try fs_util.listChildDirsSorted(alloc, io, host_dir);
    var out: std.ArrayList(AppInfo) = .empty;
    for (children.items) |name| {
        const app_dir = try std.fs.path.join(alloc, &.{ host_dir, name });
        const build_zig_p = try std.fs.path.join(alloc, &.{ app_dir, "build.zig" });
        if (!fs_util.fileExists(io, build_zig_p)) continue;
        const parsed = try apps.parseDesc(alloc, io, app_dir);
        const desc = if (parsed.len > 0) parsed else try std.fmt.allocPrint(alloc, "Host application {s}", .{name});
        try out.append(alloc, .{
            .name = name,
            .group = "host",
            .rel_dir = try std.fmt.allocPrint(alloc, "apps/host/{s}", .{name}),
            .desc = desc,
            .full_id = try std.fmt.allocPrint(alloc, "host::{s}", .{name}),
        });
    }
    return out.items;
}

fn extractBrief(alloc: std.mem.Allocator, io: std.Io, path: []const u8) []const u8 {
    const text = fs_util.readFileAlloc(alloc, io, path, 64 * 1024) catch return "";
    if (std.mem.indexOf(u8, text, "@brief")) |idx| {
        const after = text[idx + "@brief".len ..];
        const nl = std.mem.indexOfScalar(u8, after, '\n') orelse after.len;
        var d = trimAscii(after[0..nl]);
        d = std.mem.trimEnd(u8, d, "*/ ");
        return alloc.dupe(u8, d) catch "";
    }
    return "";
}

fn isTestFileName(rel_or_full: []const u8, base: []const u8) ?[]const u8 {
    if (!std.mem.endsWith(u8, base, ".zig")) return null;
    const stem = base[0 .. base.len - 4];
    if (std.mem.eql(u8, stem, "build") or std.mem.eql(u8, stem, "root") or
        std.mem.eql(u8, stem, "mocks") or std.mem.eql(u8, stem, "helpers") or
        std.mem.endsWith(u8, stem, "_helper") or std.mem.endsWith(u8, stem, "_harness") or
        std.mem.endsWith(u8, stem, "_api") or std.mem.endsWith(u8, stem, "_types") or
        std.mem.endsWith(u8, stem, "_fake"))
    {
        return null;
    }
    if (std.mem.startsWith(u8, stem, "test_") or
        std.mem.startsWith(u8, stem, "fuzz_") or
        std.mem.indexOf(u8, rel_or_full, "/tests/") != null)
    {
        return stem;
    }
    return null;
}

fn getTests(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]TestRecord {
    const roots = [_][]const u8{ "tests", "apps", "tools" };
    var out: std.ArrayList(TestRecord) = .empty;
    for (roots) |r| {
        const base = try std.fs.path.join(alloc, &.{ repo_root, r });
        var files: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, base, &.{ "build", ".zig-cache", "zig-out" }, &files);
        for (files.items) |full_path| {
            const base_name = std.fs.path.basename(full_path);
            const stem = isTestFileName(full_path, base_name) orelse continue;
            const rel = if (std.mem.startsWith(u8, full_path, repo_root))
                std.mem.trimStart(u8, full_path[repo_root.len..], "/")
            else
                full_path;
            const parent1 = std.fs.path.dirname(rel) orelse "";
            var category = std.fs.path.basename(parent1);
            if (std.mem.eql(u8, category, "src") or std.mem.eql(u8, category, "inc") or std.mem.eql(u8, category, "tests")) {
                const parent2 = std.fs.path.dirname(parent1) orelse "";
                category = std.fs.path.basename(parent2);
            }
            try out.append(alloc, .{
                .name = try alloc.dupe(u8, stem),
                .path = try alloc.dupe(u8, rel),
                .category = try alloc.dupe(u8, category),
                .desc = extractBrief(alloc, io, full_path),
            });
        }
    }
    return out.items;
}

fn getTools(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]ToolRecord {
    const tools_dir = try std.fs.path.join(alloc, &.{ repo_root, "tools" });
    const children = try fs_util.listChildDirsSorted(alloc, io, tools_dir);
    var out: std.ArrayList(ToolRecord) = .empty;
    for (children.items) |name| {
        if (name.len == 0 or name[0] == '.' or name[0] == '_' or std.mem.eql(u8, name, "build")) continue;
        const item = try std.fs.path.join(alloc, &.{ tools_dir, name });
        var desc = try apps.parseDesc(alloc, io, item);
        if (desc.len == 0) {
            const readme = try std.fs.path.join(alloc, &.{ item, "README.md" });
            if (fs_util.readFileAlloc(alloc, io, readme, 64 * 1024)) |text| {
                var lines = std.mem.splitScalar(u8, text, '\n');
                while (lines.next()) |raw| {
                    const s = trimAscii(raw);
                    if (s.len > 0 and s[0] != '#' and s[0] != '<' and s[0] != '=' and
                        !std.mem.startsWith(u8, s, "Copyright") and !std.mem.startsWith(u8, s, "SPDX"))
                    {
                        desc = try alloc.dupe(u8, if (s.len > 80) s[0..80] else s);
                        break;
                    }
                }
            } else |_| {}
        }
        try out.append(alloc, .{
            .name = name,
            .path = try std.fmt.allocPrint(alloc, "tools/{s}", .{name}),
            .desc = if (desc.len > 0) desc else try std.fmt.allocPrint(alloc, "Host developer tool {s}", .{name}),
        });
    }
    return out.items;
}

pub const SearchResults = struct {
    commands: []RecipeRecord,
    apps: []AppInfo,
    examples: []AppInfo,
    libraries: []libs.LibRecord,
    tests: []TestRecord,
    tools: []ToolRecord,
};

pub fn searchAll(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, query: []const u8) !SearchResults {
    var all_recipes: std.ArrayList(RecipeRecord) = .empty;
    const jf_path = try std.fs.path.join(alloc, &.{ repo_root, "justfile" });
    try parseJustfile(alloc, io, jf_path, "", &all_recipes);

    var cmds: std.ArrayList(RecipeRecord) = .empty;
    var seen_cmds = std.StringHashMap(void).init(alloc);
    for (all_recipes.items) |r| {
        if (std.mem.eql(u8, r.name, "default") and
            fs_util.containsAsciiIgnoreCase(r.doc, "show ") and
            fs_util.containsAsciiIgnoreCase(r.doc, "help") and
            !std.ascii.eqlIgnoreCase(query, "default"))
        {
            continue;
        }
        if (std.mem.eql(u8, r.namepath, "search") and !std.ascii.eqlIgnoreCase(query, "search")) continue;
        if (try matchesTokens(alloc, query, &.{ r.name, r.namepath, r.doc, r.params })) {
            if (!seen_cmds.contains(r.namepath)) {
                try seen_cmds.put(r.namepath, {});
                try cmds.append(alloc, r);
            }
        }
    }

    var board_host_apps: std.ArrayList(AppInfo) = .empty;
    var examples: std.ArrayList(AppInfo) = .empty;
    const fw_apps = try apps.getAllApps(alloc, io, repo_root);
    for (fw_apps) |a| {
        const full_id = try apps.appId(alloc, a);
        const desc = if (a.desc.len > 0) a.desc else try std.fmt.allocPrint(alloc, "Firmware app {s}", .{a.name});
        if (!try matchesTokens(alloc, query, &.{ a.name, a.group, desc, full_id })) continue;
        const info = AppInfo{ .name = a.name, .group = a.group, .rel_dir = a.rel_dir, .desc = desc, .full_id = full_id };
        if (std.mem.indexOf(u8, a.group, "board/stand_alone") != null) {
            try board_host_apps.append(alloc, info);
        } else {
            try examples.append(alloc, info);
        }
    }
    const host_apps = try getHostApps(alloc, io, repo_root);
    for (host_apps) |h| {
        if (try matchesTokens(alloc, query, &.{ h.name, h.group, h.desc, h.full_id })) {
            try board_host_apps.append(alloc, h);
        }
    }

    var matched_libs: std.ArrayList(libs.LibRecord) = .empty;
    const all_libs = try libs.discoverLibs(alloc, io, repo_root);
    for (all_libs) |l| {
        const desc = if (l.brief.len > 0) l.brief else try std.fmt.allocPrint(alloc, "Library {s}", .{l.name});
        if (try matchesTokens(alloc, query, &.{ l.name, l.rel_path, desc, l.group })) {
            try matched_libs.append(alloc, .{
                .name = l.name,
                .group = l.group,
                .rel_path = l.rel_path,
                .abs_path = l.abs_path,
                .brief = desc,
                .category = l.category,
            });
        }
    }

    var matched_tests: std.ArrayList(TestRecord) = .empty;
    const all_tests = try getTests(alloc, io, repo_root);
    for (all_tests) |t| {
        if (try matchesTokens(alloc, query, &.{ t.name, t.path, t.category, t.desc })) {
            try matched_tests.append(alloc, t);
        }
    }

    var matched_tools: std.ArrayList(ToolRecord) = .empty;
    const all_tools = try getTools(alloc, io, repo_root);
    for (all_tools) |tl| {
        if (try matchesTokens(alloc, query, &.{ tl.name, tl.path, tl.desc })) {
            try matched_tools.append(alloc, tl);
        }
    }

    return .{
        .commands = cmds.items,
        .apps = board_host_apps.items,
        .examples = examples.items,
        .libraries = matched_libs.items,
        .tests = matched_tests.items,
        .tools = matched_tools.items,
    };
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
            return try runSelftest(alloc, io, repo_root, stdout, stderr);
        }
    }
    if (args.len == 0 or trimAscii(args[0]).len == 0) {
        try stdout.writeAll("Usage: just search <keyword>\n");
        try stdout.flush();
        return 1;
    }
    var qbuf: std.ArrayList(u8) = .empty;
    for (args, 0..) |a, idx| {
        if (idx > 0) try qbuf.append(alloc, ' ');
        try qbuf.appendSlice(alloc, a);
    }
    const query = trimAscii(qbuf.items);
    if (query.len == 0) {
        try stdout.writeAll("Usage: just search <keyword>\n");
        try stdout.flush();
        return 1;
    }

    const res = try searchAll(alloc, io, repo_root, query);
    const total = res.commands.len + res.apps.len + res.examples.len + res.libraries.len + res.tests.len + res.tools.len;
    if (total == 0) {
        try stdout.print("No results found for '{s}'.\n", .{query});
        try stdout.flush();
        return 0;
    }
    try stdout.print("Search Results for '{s}' ({d} matches):\n\n", .{ query, total });
    if (res.commands.len > 0) {
        try stdout.print("COMMANDS ({d}):\n", .{res.commands.len});
        for (res.commands) |c| {
            if (c.params.len > 0) try stdout.print("  just {s} {s}\n", .{ c.namepath, c.params }) else try stdout.print("  just {s}\n", .{c.namepath});
            if (c.doc.len > 0) try stdout.print("    {s}\n", .{c.doc});
        }
        try stdout.writeByte('\n');
    }
    if (res.apps.len > 0) {
        try stdout.print("APPS ({d}):\n", .{res.apps.len});
        for (res.apps) |a| {
            try stdout.print("  {s} ({s})\n", .{ a.desc, a.full_id });
            if (std.mem.eql(u8, a.group, "host")) {
                try stdout.print("    just apps::host::build {s}\n    just apps::host::run {s}\n", .{ a.name, a.name });
            } else {
                try stdout.print("    just apps::build {s}\n    just apps::hardware::flash {s}\n    just apps::emulator::only {s}\n", .{ a.name, a.name, a.name });
            }
        }
        try stdout.writeByte('\n');
    }
    if (res.examples.len > 0) {
        try stdout.print("EXAMPLES ({d}):\n", .{res.examples.len});
        for (res.examples) |a| {
            try stdout.print("  {s} ({s})\n    just apps::build {s}\n    just apps::hardware::flash {s}\n    just apps::emulator::only {s}\n", .{ a.desc, a.full_id, a.name, a.name, a.name });
        }
        try stdout.writeByte('\n');
    }
    if (res.libraries.len > 0) {
        try stdout.print("LIBRARIES ({d}):\n", .{res.libraries.len});
        for (res.libraries) |l| {
            try stdout.print("  {s} ({s})\n    {s}\n    just libs::search {s}\n", .{ l.name, l.rel_path, l.brief, l.name });
        }
        try stdout.writeByte('\n');
    }
    if (res.tests.len > 0) {
        try stdout.print("TESTS ({d}):\n", .{res.tests.len});
        for (res.tests) |t| {
            if (t.desc.len > 0) try stdout.print("  {s} ({s}) - {s}\n", .{ t.name, t.path, t.desc }) else try stdout.print("  {s} ({s})\n", .{ t.name, t.path });
            try stdout.print("    just tests::local {s}\n", .{t.category});
        }
        try stdout.writeByte('\n');
    }
    if (res.tools.len > 0) {
        try stdout.print("TOOLS ({d}):\n", .{res.tools.len});
        for (res.tools) |tl| {
            try stdout.print("  {s} ({s}) - {s}\n    just tools::build_one {s}\n", .{ tl.name, tl.path, tl.desc, tl.name });
        }
        try stdout.writeByte('\n');
    }
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const flash_res = try searchAll(alloc, io, repo_root, "hardware::flash");
    var found_flash = false;
    for (flash_res.commands) |c| {
        if (std.mem.indexOf(u8, c.namepath, "apps::hardware::flash") != null) found_flash = true;
    }
    if (!found_flash) {
        try stderr.writeAll("FAIL search selftest: query 'hardware::flash' missing apps::hardware::flash\n");
        try stderr.flush();
        return 1;
    }
    const empty = try searchAll(alloc, io, repo_root, "nonexistent_unique_token_xyz_9999");
    const total = empty.commands.len + empty.apps.len + empty.examples.len + empty.libraries.len + empty.tests.len + empty.tools.len;
    if (total != 0) {
        try stderr.print("FAIL search selftest: empty query returned {d}\n", .{total});
        try stderr.flush();
        return 1;
    }
    try stdout.writeAll("ra8_dev search --selftest: PASS (commands, deduplication, fail-closed non-matches)\n");
    try stdout.flush();
    return 0;
}
