//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Enforce the 1000-line maintainability cap on first-party source files.
//! For `.zig` files, enforces the strict column-0 `// --- tests ---` section
//! marker (optional `\r`, no leading/trailing spaces or extra text, and no
//! top-level `pub ` declarations below it) and excludes top-level inline
//! `test` blocks from production line counts.

const std = @import("std");

pub const threshold_lines: usize = 1000;
pub const tests_marker = "// --- tests ---";
const head_scan_lines: usize = 30;

pub fn isCheckedPath(rel_path: []const u8) bool {
    const exts = [_][]const u8{ ".c", ".h", ".cpp", ".hpp", ".cc", ".S", ".s", ".zig", ".py", ".sh" };
    for (exts) |ext| {
        if (std.mem.endsWith(u8, rel_path, ext)) return true;
    }
    return false;
}

const Grandfathered = struct { path: []const u8, max_lines: usize };
const legacy_ratchet = [_]Grandfathered{
    .{ .path = "apps/shared_libs/fw_jof/src/jof_abi.zig", .max_lines = 2269 },
    .{ .path = "apps/shared_libs/xml/src/xml_abi.zig", .max_lines = 1403 },
    .{ .path = "libs/fw_fs/tests/check_abi_test.zig", .max_lines = 1133 },
    .{ .path = "tests/zig_build_graph/build_graph_test.zig", .max_lines = 1125 },
    .{ .path = "libs/fw_ota/tests/orchestration_test.zig", .max_lines = 1050 },
    .{ .path = "scripts/checks/check_freestanding_runtime.py", .max_lines = 1060 },
};

fn capFor(rel_path: []const u8) usize {
    for (legacy_ratchet) |entry| {
        if (std.mem.eql(u8, rel_path, entry.path)) return entry.max_lines;
    }
    return threshold_lines;
}

pub fn isVendoredOrIgnored(rel_path: []const u8) bool {
    const skips = [_][]const u8{
        "third_party/",
        "/third_party/",
        "tools/ra8_emulator/",
        "libs/fw_fonts/",
        "tools/vela/generated/",
        "zig-pkg/",
        ".zig-cache/",
        "zig-out/",
        ".git/",
        "/build/",
        "/build-",
    };
    for (skips) |s| {
        if (std.mem.indexOf(u8, rel_path, s) != null) return true;
    }
    return false;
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

fn isZigTestStart(line: []const u8) ?[]const u8 {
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
    pub_below_tests_marker: bool,
};

pub fn countZigProductionLines(content: []const u8) ZigCount {
    if (content.len == 0) return .{ .lines = 0, .pub_below_tests_marker = false };
    const trimmed_end = if (content[content.len - 1] == '\n') content[0 .. content.len - 1] else content;

    var prod_slice: []const u8 = trimmed_end;
    var found_marker = false;
    var offset: usize = 0;
    var it = std.mem.splitScalar(u8, trimmed_end, '\n');
    while (it.next()) |raw| {
        const line = stripOneCr(raw);
        if (std.mem.eql(u8, line, tests_marker)) {
            found_marker = true;
            var tail_it = it;
            while (tail_it.next()) |tail_raw| {
                const tail_line = stripOneCr(tail_raw);
                if (std.mem.startsWith(u8, tail_line, "pub ")) {
                    return .{ .lines = countLines(content), .pub_below_tests_marker = true };
                }
            }
            prod_slice = if (offset == 0) "" else trimmed_end[0 .. offset - 1];
            break;
        }
        offset += raw.len + 1;
    }

    if (found_marker and prod_slice.len == 0) {
        return .{ .lines = 0, .pub_below_tests_marker = false };
    }

    var count: usize = 0;
    var in_test_block = false;
    var pit = std.mem.splitScalar(u8, prod_slice, '\n');
    while (pit.next()) |raw| {
        const line = stripOneCr(raw);
        if (in_test_block) {
            if (line.len > 0 and line[0] == '}') in_test_block = false;
            continue;
        }
        if (isZigTestStart(line)) |rest| {
            if (std.mem.indexOfScalar(u8, rest, '}') == null) {
                in_test_block = true;
            }
            continue;
        }
        count += 1;
    }
    return .{ .lines = count, .pub_below_tests_marker = false };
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

pub fn checkContent(rel_path: []const u8, content: []const u8) ?usize {
    if (!isCheckedPath(rel_path) or isVendoredOrIgnored(rel_path)) return null;
    if (hasHeadWaiver(content)) return null;
    if (std.mem.endsWith(u8, rel_path, ".zig")) {
        const z = countZigProductionLines(content);
        if (z.pub_below_tests_marker) return z.lines;
        if (z.lines > capFor(rel_path)) return z.lines;
        return null;
    }
    const n = countLines(content);
    if (n > capFor(rel_path)) return n;
    return null;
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
        if (checkContent(entry.path, content)) |n| {
            try err.print("file-size: {s}: {d} lines (cap {d})\n", .{ entry.path, n, threshold_lines });
            violations += 1;
        }
    }
    try out.print("file-size: {d} file(s) scanned, {d} over {d}-line cap\n", .{ scanned, violations, threshold_lines });
    return if (violations == 0) 0 else 1;
}

// --- tests ---

test "strict column-0 tests marker excludes trailing lines" {
    const ok = "const a: u32 = 1;\n// --- tests ---\nconst h: u32 = 2;\nconst k: u32 = 3;\n";
    const r = countZigProductionLines(ok);
    try std.testing.expectEqual(@as(usize, 1), r.lines);
    try std.testing.expect(!r.pub_below_tests_marker);

    const crlf = "const a: u32 = 1;\r\n// --- tests ---\r\nconst h: u32 = 2;\r\n";
    const rc = countZigProductionLines(crlf);
    try std.testing.expectEqual(@as(usize, 1), rc.lines);
    try std.testing.expect(!rc.pub_below_tests_marker);
}

test "non-strict marker variants do not trigger exclusion" {
    const lead = "const a: u32 = 1;\n // --- tests ---\nconst h: u32 = 2;\n";
    try std.testing.expectEqual(@as(usize, 3), countZigProductionLines(lead).lines);

    const trail = "const a: u32 = 1;\n// --- tests --- \nconst h: u32 = 2;\n";
    try std.testing.expectEqual(@as(usize, 3), countZigProductionLines(trail).lines);

    const extra = "const a: u32 = 1;\n// --- tests --- extra\nconst h: u32 = 2;\n";
    try std.testing.expectEqual(@as(usize, 3), countZigProductionLines(extra).lines);
}

test "top-level pub below tests marker is rejected" {
    const bad = "const a: u32 = 1;\n// --- tests ---\npub fn leaked() void {}\n";
    const r = countZigProductionLines(bad);
    try std.testing.expect(r.pub_below_tests_marker);
    try std.testing.expect(checkContent("libs/foo/src/bar.zig", bad) != null);
}

test "inline zig test blocks are excluded from production line count" {
    const src =
        \\const a: u32 = 1;
        \\test "named" {
        \\    _ = a;
        \\}
        \\test {
        \\    _ = a;
        \\}
        \\test my_decl {
        \\    _ = a;
        \\}
        \\test { _ = a; }
        \\
    ;
    const r = countZigProductionLines(src);
    try std.testing.expectEqual(@as(usize, 1), r.lines);
    try std.testing.expect(!r.pub_below_tests_marker);
}
