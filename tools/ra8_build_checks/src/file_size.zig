//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Enforce the 1000-line maintainability cap on first-party source files.
//! For `.zig` files, the first column-0 `test` block (`test "..." {`,
//! `test {`, or `test ident {`) marks the test-tail boundary: production code
//! lives above it, every `test` block and private helper at or below it is
//! excluded from production line counts, and any top-level `pub ` declaration
//! below the first `test` block fails the gate.

const std = @import("std");

pub const threshold_lines: usize = 1000;
const head_scan_lines: usize = 40;

pub fn isCheckedPath(rel_path: []const u8) bool {
    const exts = [_][]const u8{ ".c", ".h", ".cpp", ".hpp", ".cc", ".S", ".s", ".zig", ".py", ".sh" };
    for (exts) |ext| {
        if (std.mem.endsWith(u8, rel_path, ext)) return true;
    }
    return false;
}

// Aligned with scripts/checks/lint_targets.py (BUILD_TREE_ROOTS & TOOL_OUTPUT_DIR_NAMES).
const build_tree_roots = [_][]const u8{
    "docs",
    "examples",
    "local-poc",
    "tests",
    "tools",
    "apps",
};

const tool_output_dir_names = [_][]const u8{
    ".zig-cache",
    "CMakeFiles",
    "_deps",
    "__pycache__",
    "node_modules",
};

const ignored_prefixes = [_][]const u8{
    "libs/os/fw_fonts/",
    "tools/vela/generated/",
    "zig-pkg/",
    "zig-out/",
    ".git/",
};

fn isBuildDirName(name: []const u8) bool {
    return std.mem.eql(u8, name, "build") or
        std.mem.startsWith(u8, name, "build-") or
        std.mem.startsWith(u8, name, "build_") or
        std.mem.startsWith(u8, name, "cmake-build-");
}

fn containsStr(haystack: []const []const u8, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item, needle)) return true;
    }
    return false;
}

fn isBuildOutput(rel_path: []const u8) bool {
    var it = std.mem.splitAny(u8, rel_path, "/\\");
    const first = it.next() orelse return false;
    var curr = first;
    var index: usize = 0;
    while (it.next()) |next| {
        // Only inspect directory components (next != null means curr is not the basename).
        if (containsStr(&tool_output_dir_names, curr)) return true;
        if (index == 0 and (std.mem.startsWith(u8, curr, "build-") or
            std.mem.startsWith(u8, curr, "build_") or
            std.mem.startsWith(u8, curr, "cmake-build-"))) return true;
        if (index > 0 and isBuildDirName(curr) and containsStr(&build_tree_roots, first)) return true;
        curr = next;
        index += 1;
    }
    return false;
}

pub fn isVendoredOrIgnored(rel_path: []const u8) bool {
    for (ignored_prefixes) |prefix| {
        if (std.mem.startsWith(u8, rel_path, prefix)) return true;
    }
    return isBuildOutput(rel_path);
}

fn stripOneCr(raw: []const u8) []const u8 {
    if (raw.len > 0 and raw[raw.len - 1] == '\r') return raw[0 .. raw.len - 1];
    return raw;
}

pub fn countLines(content: []const u8) usize {
    if (content.len == 0) return 0;
    var lines: usize = 1;
    for (content) |c| {
        if (c == '\n') lines += 1;
    }
    if (content[content.len - 1] == '\n') lines -= 1;
    return lines;
}

pub fn isZigTestStart(line: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, line, "test")) return null;
    var i: usize = 4;
    while (i < line.len and (line[i] == ' ' or line[i] == '\t')) : (i += 1) {}
    if (i == line.len) return null;
    if (line[i] == '"') {
        i += 1;
        while (i < line.len) : (i += 1) {
            if (line[i] == '\\' and i + 1 < line.len) {
                i += 1;
                continue;
            }
            if (line[i] == '"') {
                i += 1;
                break;
            }
        }
        while (i < line.len and (line[i] == ' ' or line[i] == '\t')) : (i += 1) {}
    } else if (line[i] != '{') {
        if (i == 4) return null; // e.g. `testing`
        if (!(std.ascii.isAlphabetic(line[i]) or line[i] == '_')) return null;
        while (i < line.len and (std.ascii.isAlphanumeric(line[i]) or line[i] == '_')) : (i += 1) {}
        while (i < line.len and (line[i] == ' ' or line[i] == '\t')) : (i += 1) {}
    }
    if (i < line.len and line[i] == '{') return line[i + 1 ..];
    return null;
}

pub const ZigCount = struct {
    lines: usize,
    pub_below_first_test: bool,
};

pub fn countZigProductionLines(content: []const u8) ZigCount {
    if (content.len == 0) return .{ .lines = 0, .pub_below_first_test = false };
    const trimmed_end = if (content[content.len - 1] == '\n') content[0 .. content.len - 1] else content;

    var prod_lines: usize = 0;
    var it = std.mem.splitScalar(u8, trimmed_end, '\n');
    while (it.next()) |raw| {
        const line = stripOneCr(raw);
        if (isZigTestStart(line) != null) {
            var tail_it = it;
            while (tail_it.next()) |tail_raw| {
                const tail_line = stripOneCr(tail_raw);
                if (std.mem.startsWith(u8, tail_line, "pub ") or std.mem.startsWith(u8, tail_line, "pub\t")) {
                    return .{ .lines = countLines(content), .pub_below_first_test = true };
                }
            }
            return .{ .lines = prod_lines, .pub_below_first_test = false };
        }
        prod_lines += 1;
    }
    return .{ .lines = prod_lines, .pub_below_first_test = false };
}

pub fn hasHeadWaiver(content: []const u8) bool {
    var it = std.mem.splitScalar(u8, content, '\n');
    var idx: usize = 0;
    var found_generated = false;
    var saw_code_after_gen = false;
    while (it.next()) |raw| : (idx += 1) {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (idx < head_scan_lines) {
            if (std.mem.indexOf(u8, line, "FILE-SIZE-OK:") != null) return true;
            if (std.mem.indexOf(u8, line, "@generated by ") != null) found_generated = true;
        }
        if (found_generated and line.len > 0 and line[0] != '#' and !std.mem.startsWith(u8, line, "//")) {
            saw_code_after_gen = true;
            break;
        }
    }
    return found_generated and saw_code_after_gen;
}

pub const CheckIssue = union(enum) {
    over_cap: usize,
    pub_below_first_test: usize,
};

pub fn checkContentDetailed(rel_path: []const u8, content: []const u8) ?CheckIssue {
    if (!isCheckedPath(rel_path) or isVendoredOrIgnored(rel_path)) return null;
    if (hasHeadWaiver(content)) return null;
    if (std.mem.endsWith(u8, rel_path, ".zig")) {
        const z = countZigProductionLines(content);
        if (z.pub_below_first_test) return .{ .pub_below_first_test = z.lines };
        if (z.lines > threshold_lines) return .{ .over_cap = z.lines };
        return null;
    }
    const n = countLines(content);
    if (n > threshold_lines) return .{ .over_cap = n };
    return null;
}

pub fn checkContent(rel_path: []const u8, content: []const u8) ?usize {
    const issue = checkContentDetailed(rel_path, content) orelse return null;
    return switch (issue) {
        .over_cap => |n| n,
        .pub_below_first_test => |n| n,
    };
}

pub fn runRepo(
    allocator: std.mem.Allocator,
    io: std.Io,
    root: std.Io.Dir,
    out: *std.Io.Writer,
    err: *std.Io.Writer,
) !u8 {
    var walker = try root.walk(allocator);
    defer walker.deinit();

    var scanned: usize = 0;
    var violations: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (isVendoredOrIgnored(entry.path) or !isCheckedPath(entry.path)) continue;
        scanned += 1;
        const content = root.readFileAlloc(io, entry.path, allocator, .limited(4 * 1024 * 1024)) catch continue;
        defer allocator.free(content);
        if (checkContentDetailed(entry.path, content)) |issue| {
            switch (issue) {
                .pub_below_first_test => try err.print("file-size: {s}: pub declaration below first test block\n", .{entry.path}),
                .over_cap => |n| try err.print("file-size: {s}: {d} lines (cap {d})\n", .{ entry.path, n, threshold_lines }),
            }
            violations += 1;
        }
    }
    try out.print("file-size: {d} file(s) scanned, {d} violation(s) (cap {d})\n", .{ scanned, violations, threshold_lines });
    return if (violations == 0) 0 else 1;
}

test "first column-0 test block excludes trailing tests and private helpers" {
    const src =
        \\const a: u32 = 1;
        \\test "named" {
        \\    _ = a;
        \\}
        \\fn helper() u32 {
        \\    return a;
        \\}
        \\test {
        \\    _ = helper();
        \\}
        \\test my_decl {
        \\    _ = a;
        \\}
        \\test { _ = a; }
        \\
    ;
    const r = countZigProductionLines(src);
    try std.testing.expectEqual(@as(usize, 1), r.lines);
    try std.testing.expect(!r.pub_below_first_test);

    const crlf = "const a: u32 = 1;\r\ntest \"crlf\" {\r\n    _ = a;\r\n}\r\nfn h() void {}\r\n";
    const rc = countZigProductionLines(crlf);
    try std.testing.expectEqual(@as(usize, 1), rc.lines);
    try std.testing.expect(!rc.pub_below_first_test);
}

test "comment marker no longer acts as test boundary" {
    const src = "const a: u32 = 1;\n// --- tests ---\nconst h: u32 = 2;\nconst k: u32 = 3;\n";
    const r = countZigProductionLines(src);
    try std.testing.expectEqual(@as(usize, 4), r.lines);
    try std.testing.expect(!r.pub_below_first_test);
}

test "non-column-0 test or test-prefixed identifiers do not start test tail" {
    const src =
        \\const testing = @import("std").testing;
        \\const test_val: u32 = 1;
        \\// test "commented" {
        \\    test "indented" {
        \\const after: u32 = 2;
        \\
    ;
    const r = countZigProductionLines(src);
    try std.testing.expectEqual(@as(usize, 5), r.lines);
    try std.testing.expect(!r.pub_below_first_test);
}

test "top-level pub below first test block is rejected" {
    const bad = "const a: u32 = 1;\ntest \"first\" {}\npub fn leaked() void {}\n";
    const r = countZigProductionLines(bad);
    try std.testing.expect(r.pub_below_first_test);
    try std.testing.expect(checkContent("libs/foo/src/bar.zig", bad) != null);
    try std.testing.expectEqual(CheckIssue{ .pub_below_first_test = 3 }, checkContentDetailed("libs/foo/src/bar.zig", bad).?);
}

test "production test-at-line-1 returns zero production lines" {
    const src = "test \"only\" {\n}\nconst helper: u32 = 1;\n";
    const r = countZigProductionLines(src);
    try std.testing.expectEqual(@as(usize, 0), r.lines);
    try std.testing.expect(!r.pub_below_first_test);
}

test "anchored build directory skips match lint_targets.py" {
    try std.testing.expect(!isVendoredOrIgnored("scripts/build/foo.sh"));
    try std.testing.expect(!isVendoredOrIgnored("scripts/builders/foo.sh"));
    try std.testing.expect(!isVendoredOrIgnored("libs/foo/build/bar.zig"));
    try std.testing.expect(isVendoredOrIgnored("examples/app/build/foo.zig"));
    try std.testing.expect(isVendoredOrIgnored("tools/x/build-out/a.py"));
    try std.testing.expect(isVendoredOrIgnored("tests/build-cov/x.zig"));
    try std.testing.expect(isVendoredOrIgnored("build-linux/x.zig"));
    try std.testing.expect(isVendoredOrIgnored("libs/foo/.zig-cache/x.zig"));
    try std.testing.expect(isVendoredOrIgnored("libs/os/fw_fonts/font.zig"));
    try std.testing.expect(isVendoredOrIgnored("tools/vela/generated/out.zig"));
}

test "pub tab below first test block is rejected and head scan is 40 lines" {
    const bad = "const a: u32 = 1;\ntest \"first\" {}\npub\tfn leaked() void {}\n";
    const r = countZigProductionLines(bad);
    try std.testing.expect(r.pub_below_first_test);

    const waiver = "# FILE-SIZE-OK: justified\n";
    var buf40: [39 * 4 + waiver.len + 4]u8 = undefined;
    var pos: usize = 0;
    for (0..39) |_| {
        @memcpy(buf40[pos .. pos + 4], "# x\n");
        pos += 4;
    }
    @memcpy(buf40[pos .. pos + waiver.len], waiver);
    pos += waiver.len;
    @memcpy(buf40[pos .. pos + 4], "x\nx\n");
    try std.testing.expect(hasHeadWaiver(&buf40));

    var buf41: [40 * 4 + waiver.len + 4]u8 = undefined;
    pos = 0;
    for (0..40) |_| {
        @memcpy(buf41[pos .. pos + 4], "# x\n");
        pos += 4;
    }
    @memcpy(buf41[pos .. pos + waiver.len], waiver);
    pos += waiver.len;
    @memcpy(buf41[pos .. pos + 4], "x\nx\n");
    try std.testing.expect(!hasHeadWaiver(&buf41));
}
