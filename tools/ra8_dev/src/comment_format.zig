//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/checks/check_comment_format.py: normalize single-line
//! C/C++ block comment interiors, align trailing `*/` closers within runs
//! under ColumnLimit=100, and report clang-format-torn alignment blocks.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const lint_targets = @import("lint_targets.zig");

const file_floor: usize = 1700;
const column_limit: usize = 100;
const max_named_lines: usize = 6;
const min_run: usize = 2;

const scan_roots = [_][]const u8{ "libs", "examples", "tools", "apps", "tests" };
const exclude_fragments = [_][]const u8{
    "libs/os/fw_fonts/",
};
const source_suffixes = [_][]const u8{
    ".c", ".h", ".cpp", ".hpp", ".cc", ".cxx", ".hh", ".hxx", ".m", ".mm", ".inl",
};

const ScanState = union(enum) {
    normal,
    block,
    raw: []const u8,
};

const Comment = struct {
    start: usize,
    end: usize,
    opener: []const u8,
    content: []const u8,
    processable: bool,
};

pub const SplitRun = struct {
    first: usize,
    last: usize,
    cols: []usize,
    col: usize,
    over: []usize,
    excess: usize,
};

fn trimAscii(s: []const u8) []const u8 {
    return std.mem.trim(u8, s, " \t\r\n");
}

fn classify(text: []const u8) struct { opener: []const u8, content: []const u8, processable: bool } {
    if (text.len < 4) return .{ .opener = "/*", .content = "", .processable = false };
    const inner = text[2 .. text.len - 2];
    if (trimAscii(inner).len == 0) return .{ .opener = "/*", .content = inner, .processable = false };
    if (std.mem.indexOfScalar(u8, inner, '\t') != null) return .{ .opener = "/*", .content = inner, .processable = false };

    var opener: []const u8 = "/*";
    var rest: []const u8 = inner;
    if (std.mem.startsWith(u8, inner, "*<")) {
        opener = "/**<";
        rest = inner[2..];
    } else if (std.mem.startsWith(u8, inner, "!<")) {
        opener = "/*!<";
        rest = inner[2..];
    } else if (std.mem.startsWith(u8, inner, "**")) {
        return .{ .opener = "/*", .content = inner, .processable = false };
    } else if (std.mem.startsWith(u8, inner, "*")) {
        opener = "/**";
        rest = inner[1..];
    } else if (std.mem.startsWith(u8, inner, "!")) {
        opener = "/*!";
        rest = inner[1..];
    }

    const content = trimAscii(rest);
    if (content.len == 0) return .{ .opener = opener, .content = content, .processable = false };
    if (content[0] == '*' or content[content.len - 1] == '*') return .{ .opener = opener, .content = content, .processable = false };
    return .{ .opener = opener, .content = content, .processable = true };
}

fn rawStringDelim(line: []const u8, quote_idx: usize) ?[]const u8 {
    if (quote_idx == 0 or line[quote_idx - 1] != 'R') return null;
    var prefix_start = quote_idx - 1;
    while (prefix_start > 0) {
        const ch = line[prefix_start - 1];
        if (ch == 'u' or ch == 'U' or ch == 'L' or ch == '8') {
            prefix_start -= 1;
        } else break;
    }
    if (prefix_start > 0) {
        const prev = line[prefix_start - 1];
        if (std.ascii.isAlphanumeric(prev) or prev == '_') return null;
    }
    const open_paren = std.mem.indexOfScalarPos(u8, line, quote_idx + 1, '(') orelse return null;
    return line[quote_idx + 1 .. open_paren];
}

fn skipQuoted(line: []const u8, i: usize, quote: u8) usize {
    var j = i + 1;
    while (j < line.len) {
        if (line[j] == '\\') {
            j += 2;
            continue;
        }
        if (line[j] == quote) return j + 1;
        j += 1;
    }
    return line.len;
}

fn scanLine(
    alloc: std.mem.Allocator,
    line: []const u8,
    state_in: ScanState,
) !struct { comments: []Comment, state: ScanState } {
    var comments: std.ArrayList(Comment) = .empty;
    var i: usize = 0;

    switch (state_in) {
        .block => {
            const end = std.mem.indexOf(u8, line, "*/") orelse {
                return .{ .comments = comments.items, .state = .block };
            };
            i = end + 2;
        },
        .raw => |delim| {
            const close = try std.fmt.allocPrint(alloc, "){s}\"", .{delim});
            const end = std.mem.indexOf(u8, line, close) orelse {
                return .{ .comments = comments.items, .state = .{ .raw = delim } };
            };
            i = end + close.len;
        },
        .normal => {},
    }

    while (i < line.len) {
        const c = line[i];
        const nxt: u8 = if (i + 1 < line.len) line[i + 1] else 0;
        if (c == '/' and nxt == '/') break;
        if (c == '/' and nxt == '*') {
            const close = std.mem.indexOfPos(u8, line, i + 2, "*/") orelse {
                return .{ .comments = comments.items, .state = .block };
            };
            const text = line[i .. close + 2];
            const cls = classify(text);
            try comments.append(alloc, .{
                .start = i,
                .end = close + 2,
                .opener = cls.opener,
                .content = cls.content,
                .processable = cls.processable,
            });
            i = close + 2;
            continue;
        }
        if (c == '"') {
            if (rawStringDelim(line, i)) |delim| {
                const close = try std.fmt.allocPrint(alloc, "){s}\"", .{delim});
                const start_search = i + 2 + delim.len;
                const end = if (start_search <= line.len) std.mem.indexOfPos(u8, line, start_search, close) else null;
                if (end) |e| {
                    i = e + close.len;
                    continue;
                }
                return .{ .comments = comments.items, .state = .{ .raw = delim } };
            }
            i = skipQuoted(line, i, '"');
            continue;
        }
        if (c == '\'') {
            i = skipQuoted(line, i, '\'');
            continue;
        }
        i += 1;
    }
    return .{ .comments = comments.items, .state = .normal };
}

fn renderComment(alloc: std.mem.Allocator, opener: []const u8, content: []const u8, pad: usize) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(alloc, opener);
    try out.append(alloc, ' ');
    try out.appendSlice(alloc, content);
    try out.appendNTimes(alloc, ' ', pad);
    try out.appendSlice(alloc, "*/");
    return out.items;
}

fn bodyLen(c: Comment) usize {
    return c.opener.len + 1 + c.content.len + 1 + 2;
}

const TrailingScan = struct {
    lines: [][]const u8,
    trailing: []?Comment,
    prefix: [][]const u8,
    start_col: []isize,
    standalone_idx: []usize,
    standalone_rendered: [][]const u8,
    had_trailing_nl: bool,
};

fn splitLinesBody(alloc: std.mem.Allocator, text: []const u8) !struct { lines: [][]const u8, had_nl: bool } {
    const had_nl = std.mem.endsWith(u8, text, "\n");
    const body = if (had_nl) text[0 .. text.len - 1] else text;
    var lines: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, body, '\n');
    while (it.next()) |line| {
        try lines.append(alloc, line);
    }
    return .{ .lines = lines.items, .had_nl = had_nl };
}

fn scanTrailing(alloc: std.mem.Allocator, text: []const u8) !TrailingScan {
    const split = try splitLinesBody(alloc, text);
    const n = split.lines.len;
    const trailing = try alloc.alloc(?Comment, n);
    @memset(trailing, null);
    const prefix = try alloc.alloc([]const u8, n);
    @memset(prefix, "");
    const start_col = try alloc.alloc(isize, n);
    @memset(start_col, -1);
    var standalone_idx: std.ArrayList(usize) = .empty;
    var standalone_rendered: std.ArrayList([]const u8) = .empty;

    var state: ScanState = .normal;
    for (split.lines, 0..) |line, i| {
        const res = try scanLine(alloc, line, state);
        state = res.state;
        if (res.comments.len == 0) continue;
        const last = res.comments[res.comments.len - 1];
        if (!last.processable or trimAscii(line[last.end..]).len != 0) continue;
        var before = line[0..last.start];
        if (trimAscii(before).len == 0) {
            try standalone_idx.append(alloc, i);
            try standalone_rendered.append(alloc, try std.fmt.allocPrint(alloc, "{s}{s}", .{
                before, try renderComment(alloc, last.opener, last.content, 1),
            }));
        } else {
            if (!std.ascii.isWhitespace(before[before.len - 1])) {
                before = try std.fmt.allocPrint(alloc, "{s} ", .{before});
            }
            trailing[i] = last;
            prefix[i] = before;
            start_col[i] = @intCast(before.len);
        }
    }
    return .{
        .lines = split.lines,
        .trailing = trailing,
        .prefix = prefix,
        .start_col = start_col,
        .standalone_idx = standalone_idx.items,
        .standalone_rendered = standalone_rendered.items,
        .had_trailing_nl = split.had_nl,
    };
}

fn fmtToggle(line: []const u8) ?enum { off, on } {
    const stripped = trimAscii(line);
    var body: []const u8 = "";
    if (std.mem.startsWith(u8, stripped, "//")) {
        body = trimAscii(stripped[2..]);
    } else if (stripped.len >= 4 and std.mem.startsWith(u8, stripped, "/*") and std.mem.endsWith(u8, stripped, "*/")) {
        body = trimAscii(stripped[2 .. stripped.len - 2]);
    } else return null;
    if (std.mem.eql(u8, body, "clang-format off") or std.mem.startsWith(u8, body, "clang-format off:")) return .off;
    if (std.mem.eql(u8, body, "clang-format on") or std.mem.startsWith(u8, body, "clang-format on:")) return .on;
    return null;
}

fn clangFormatOffSet(alloc: std.mem.Allocator, lines: []const []const u8) ![]bool {
    const off = try alloc.alloc(bool, lines.len);
    @memset(off, false);
    var active = false;
    for (lines, 0..) |line, i| {
        if (fmtToggle(line)) |t| {
            switch (t) {
                .off => active = true,
                .on => {
                    active = false;
                    continue;
                },
            }
        }
        if (active) off[i] = true;
    }
    return off;
}

fn alignmentRuns(alloc: std.mem.Allocator, lines: []const []const u8, trailing: []const ?Comment) ![][]usize {
    var runs: std.ArrayList([]usize) = .empty;
    var cur: std.ArrayList(usize) = .empty;
    var indent: usize = 0;

    for (lines, 0..) |line, i| {
        const stripped = std.mem.trimStart(u8, line, " \t");
        const cur_indent = line.len - stripped.len;
        const out_of_seq = stripped.len > 0 and (stripped[0] == '}' or stripped[0] == '#');
        const breaks = (trailing[i] == null) or out_of_seq or (cur.items.len > 0 and cur_indent != indent);
        if (breaks) {
            if (cur.items.len >= min_run) {
                try runs.append(alloc, try cur.toOwnedSlice(alloc));
            } else {
                cur.clearRetainingCapacity();
            }
            if (trailing[i] == null or out_of_seq) continue;
        }
        if (cur.items.len == 0) indent = cur_indent;
        try cur.append(alloc, i);
    }
    if (cur.items.len >= min_run) try runs.append(alloc, cur.items);
    return runs.items;
}

pub fn findSplitRuns(alloc: std.mem.Allocator, text: []const u8) ![]SplitRun {
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const tmp = arena_state.allocator();

    const scan = try scanTrailing(tmp, text);
    const off = try clangFormatOffSet(tmp, scan.lines);
    for (off, 0..) |is_off, i| {
        if (is_off) scan.trailing[i] = null;
    }

    var found: std.ArrayList(SplitRun) = .empty;
    errdefer {
        for (found.items) |r| {
            alloc.free(r.cols);
            alloc.free(r.over);
        }
        found.deinit(alloc);
    }
    const runs = try alignmentRuns(tmp, scan.lines, scan.trailing);
    for (runs) |blk_run| {
        var col_set = std.AutoHashMap(usize, void).init(tmp);
        var cols: std.ArrayList(usize) = .empty;
        for (blk_run) |k| {
            if (scan.start_col[k] < 0) continue;
            const sc: usize = @intCast(scan.start_col[k]);
            if (!col_set.contains(sc)) {
                try col_set.put(sc, {});
                try cols.append(tmp, sc);
            }
        }
        if (cols.items.len == 0) continue;
        std.mem.sort(usize, cols.items, {}, std.sort.asc(usize));
        const col = cols.items[cols.items.len - 1];
        var over: std.ArrayList(usize) = .empty;
        var widest: usize = 0;
        for (blk_run) |k| {
            const tc = scan.trailing[k] orelse continue;
            const bl = bodyLen(tc);
            if (bl > widest) widest = bl;
            if (col + bl > column_limit) try over.append(tmp, k + 1);
        }
        if (cols.items.len > 1 or over.items.len > 0) {
            const cols_1 = try alloc.alloc(usize, cols.items.len);
            for (cols.items, 0..) |c, idx| cols_1[idx] = c + 1;
            const over_out = try alloc.dupe(usize, over.items);
            const excess = if (col + widest > column_limit) col + widest - column_limit else 0;
            try found.append(alloc, .{
                .first = blk_run[0] + 1,
                .last = blk_run[blk_run.len - 1] + 1,
                .cols = cols_1,
                .col = col + 1,
                .over = over_out,
                .excess = excess,
            });
        }
    }
    return found.toOwnedSlice(alloc);
}

pub fn fixText(alloc: std.mem.Allocator, text: []const u8) ![]u8 {
    var arena_state = std.heap.ArenaAllocator.init(alloc);
    defer arena_state.deinit();
    const tmp = arena_state.allocator();

    const scan = try scanTrailing(tmp, text);
    const out = try tmp.alloc([]const u8, scan.lines.len);
    @memcpy(out, scan.lines);
    for (scan.standalone_idx, 0..) |idx, pos| {
        out[idx] = scan.standalone_rendered[pos];
    }

    const cemented_runs = try findSplitRuns(tmp, text);
    const cemented = try tmp.alloc(bool, scan.lines.len);
    @memset(cemented, false);
    for (cemented_runs) |sr| {
        var k = sr.first - 1;
        while (k < sr.last and k < cemented.len) : (k += 1) {
            cemented[k] = true;
        }
    }

    var i: usize = 0;
    while (i < scan.lines.len) {
        const first_c = scan.trailing[i] orelse {
            i += 1;
            continue;
        };
        if (cemented[i]) {
            out[i] = try std.fmt.allocPrint(tmp, "{s}{s}", .{ scan.prefix[i], try renderComment(tmp, first_c.opener, first_c.content, 1) });
            i += 1;
            continue;
        }
        if (scan.start_col[i] < 0) {
            i += 1;
            continue;
        }
        var j = i;
        var body_hi = bodyLen(first_c);
        const start_i: usize = @intCast(scan.start_col[i]);
        while (j + 1 < scan.lines.len and scan.start_col[j + 1] == scan.start_col[i]) {
            const next_c = scan.trailing[j + 1] orelse break;
            const nbody = @max(body_hi, bodyLen(next_c));
            if (start_i + nbody > column_limit) break;
            body_hi = nbody;
            j += 1;
        }
        var k = i;
        while (k <= j) : (k += 1) {
            const c = scan.trailing[k] orelse continue;
            const pad = body_hi - bodyLen(c) + 1;
            out[k] = try std.fmt.allocPrint(tmp, "{s}{s}", .{ scan.prefix[k], try renderComment(tmp, c.opener, c.content, pad) });
        }
        i = j + 1;
    }

    var res: std.ArrayList(u8) = .empty;
    errdefer res.deinit(alloc);
    for (out, 0..) |line, idx| {
        if (idx > 0) try res.append(alloc, '\n');
        try res.appendSlice(alloc, line);
    }
    if (scan.had_trailing_nl) try res.append(alloc, '\n');
    return res.toOwnedSlice(alloc);
}

fn isSourcePath(path: []const u8) bool {
    for (source_suffixes) |s| {
        if (std.mem.endsWith(u8, path, s)) return true;
    }
    return false;
}

fn isExcluded(repo_root: []const u8, path: []const u8) bool {
    if (lint_targets.isBuildOutputPath(repo_root, path)) return true;
    for (exclude_fragments) |frag| {
        if (std.mem.indexOf(u8, path, frag) != null) return true;
    }
    return false;
}

fn collectTargets(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, paths: []const []const u8) ![][]const u8 {
    var raw_files: std.ArrayList([]const u8) = .empty;
    if (paths.len > 0) {
        for (paths) |raw| {
            const full = if (std.fs.path.isAbsolute(raw))
                try alloc.dupe(u8, raw)
            else
                try std.fs.path.join(alloc, &.{ repo_root, raw });
            if (fs_util.dirExists(io, full)) {
                var sub: std.ArrayList([]const u8) = .empty;
                try fs_util.collectFilesRecursive(alloc, io, full, &.{ "build", ".zig-cache" }, &sub);
                for (sub.items) |p| {
                    if (isSourcePath(p) and !isExcluded(repo_root, p)) try raw_files.append(alloc, p);
                }
            } else if (fs_util.fileExists(io, full) and isSourcePath(full) and !isExcluded(repo_root, full)) {
                try raw_files.append(alloc, try fs_util.normalizeSlashes(alloc, full));
            }
        }
    } else {
        for (scan_roots) |r| {
            const base = try std.fs.path.join(alloc, &.{ repo_root, r });
            var sub: std.ArrayList([]const u8) = .empty;
            try fs_util.collectFilesRecursive(alloc, io, base, &.{ "build", ".zig-cache" }, &sub);
            for (sub.items) |p| {
                if (isSourcePath(p) and !isExcluded(repo_root, p)) try raw_files.append(alloc, p);
            }
        }
    }
    fs_util.sortStrings(raw_files.items);
    return raw_files.items;
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    var do_fix = false;
    var paths: std.ArrayList([]const u8) = .empty;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--selftest")) return try runSelftest(alloc, stdout, stderr);
        if (std.mem.eql(u8, arg, "--fix")) {
            do_fix = true;
        } else if (!std.mem.startsWith(u8, arg, "--")) {
            try paths.append(alloc, arg);
        }
    }

    const targets = try collectTargets(alloc, io, repo_root, paths.items);
    if (paths.items.len == 0 and targets.len < file_floor) {
        try stderr.print("comment-format: FATAL -- only {d} file(s) in scope, floor is {d}.\n", .{ targets.len, file_floor });
        try stderr.flush();
        return 2;
    }
    if (targets.len == 0) {
        try stdout.writeAll("comment-format: no files to scan\n");
        try stdout.flush();
        return 0;
    }

    var bad_count: usize = 0;
    var fixed_count: usize = 0;
    var split_count: usize = 0;
    for (targets) |p| {
        const original = fs_util.readFileAlloc(alloc, io, p, 4 * 1024 * 1024) catch continue;
        const updated = try fixText(alloc, original);
        if (!std.mem.eql(u8, updated, original)) {
            if (do_fix) {
                try fs_util.writeFile(io, p, updated);
                fixed_count += 1;
            } else {
                bad_count += 1;
                try stderr.print("comment-format finding: {s}\n", .{p});
            }
        }
        const splits = try findSplitRuns(alloc, updated);
        for (splits) |sr| {
            split_count += 1;
            try stderr.print("comment-format split run: {s}:{d}-{d} (excess {d}, max {d} named)\n", .{
                p, sr.first, sr.last, sr.excess, max_named_lines,
            });
        }
    }
    if (do_fix) {
        try stdout.print("comment-format: reformatted {d} file(s).\n", .{fixed_count});
    } else if (bad_count == 0 and split_count == 0) {
        try stdout.print("comment-format: {d} file(s) scanned, comments well-formed.\n", .{targets.len});
    }
    try stdout.flush();
    try stderr.flush();
    return if (bad_count > 0 or split_count > 0) 1 else 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const cases = [_]struct { name: []const u8, src: []const u8, want: []const u8 }{
        .{ .name = "opener and closer spaces", .src = "int a; /*foo.*/\n", .want = "int a; /* foo. */\n" },
        .{ .name = "doxygen align", .src = "  uint32_t a; /**< short. */\n  uint32_t b; /**< longer text. */\n", .want = "  uint32_t a; /**< short.       */\n  uint32_t b; /**< longer text. */\n" },
        .{ .name = "string literal untouched", .src = "const char *s = \"/*not a comment*/\";\n", .want = "const char *s = \"/*not a comment*/\";\n" },
        .{ .name = "banner untouched", .src = "/* *** banner *** */\n", .want = "/* *** banner *** */\n" },
    };
    for (cases) |c| {
        const got = try fixText(alloc, c.src);
        if (!std.mem.eql(u8, got, c.want)) {
            try stderr.print("[FAIL] {s}\n  want: {s}\n  got:  {s}\n", .{ c.name, c.want, got });
            try stderr.flush();
            return 2;
        }
        const again = try fixText(alloc, got);
        if (!std.mem.eql(u8, again, got)) {
            try stderr.print("[FAIL] {s}: not idempotent\n", .{c.name});
            try stderr.flush();
            return 2;
        }
    }
    const split_src = "  k_a = 1,   /**< x. */\n  k_bb = 2, /**< yy. */\n";
    if ((try findSplitRuns(alloc, split_src)).len != 1) {
        try stderr.writeAll("[FAIL] split run not detected\n");
        try stderr.flush();
        return 2;
    }
    const quiet_src = "// clang-format off\n" ++ split_src ++ "// clang-format on\n";
    if ((try findSplitRuns(alloc, quiet_src)).len != 0) {
        try stderr.writeAll("[FAIL] clang-format off block triggered split run\n");
        try stderr.flush();
        return 2;
    }
    if (fmtToggle("/*/") != null) {
        try stderr.writeAll("[FAIL] malformed /*/ toggle did not return null\n");
        try stderr.flush();
        return 2;
    }
    try stdout.writeAll("ra8_dev comment-format --selftest: PASS (7 cases)\n");
    try stdout.flush();
    return 0;
}
