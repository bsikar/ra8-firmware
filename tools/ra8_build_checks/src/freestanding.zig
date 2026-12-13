//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig static checks for freestanding runtime rules:
//! no unauthorized libc <assert.h>/assert() and no heap anchor `end`/`.heap`.

const std = @import("std");

pub fn checkLinkerScript(rel_path: []const u8, content: []const u8) bool {
    _ = rel_path;
    var i: usize = 0;
    var in_comment = false;
    var prev_word: [32]u8 = undefined;
    var plen: usize = 0;
    while (i < content.len) : (i += 1) {
        if (!in_comment and i + 1 < content.len and content[i] == '/' and content[i + 1] == '*') {
            in_comment = true;
            i += 1;
            continue;
        }
        if (in_comment) {
            if (i + 1 < content.len and content[i] == '*' and content[i + 1] == '/') {
                in_comment = false;
                i += 1;
            }
            continue;
        }
        const c = content[i];
        if (std.ascii.isAlphanumeric(c) or c == '_' or c == '.') {
            if (plen < prev_word.len) {
                prev_word[plen] = c;
                plen += 1;
            }
        } else {
            if (plen > 0) {
                const tok = prev_word[0..plen];
                if (std.mem.eql(u8, tok, ".heap")) return false;
                if ((std.mem.eql(u8, tok, "end") or std.mem.eql(u8, tok, "_end")) and isEqSoon(content[i..])) {
                    return false;
                }
                plen = 0;
            }
        }
    }
    return true;
}

fn isEqSoon(rest: []const u8) bool {
    for (rest) |c| {
        if (c == ' ' or c == '\t') continue;
        return c == '=';
    }
    return false;
}

pub fn checkSourceAsserts(content: []const u8) bool {
    if (std.mem.indexOf(u8, content, "<assert.h>") != null) {
        var lines = std.mem.splitScalar(u8, content, '\n');
        while (lines.next()) |line| {
            const t = std.mem.trim(u8, line, " \t\r");
            if (std.mem.startsWith(u8, t, "#") and std.mem.indexOf(u8, t, "include") != null and std.mem.indexOf(u8, t, "<assert.h>") != null) {
                return false;
            }
        }
    }
    var lines = std.mem.splitScalar(u8, content, '\n');
    var in_block = false;
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (in_block) {
            if (std.mem.indexOf(u8, line, "*/") != null) in_block = false;
            continue;
        }
        if (std.mem.startsWith(u8, line, "/*") and std.mem.indexOf(u8, line, "*/") == null) {
            in_block = true;
            continue;
        }
        if (std.mem.startsWith(u8, line, "//") or std.mem.startsWith(u8, line, "#define")) continue;
        if (hasStandaloneAssertCall(line)) return false;
    }
    return true;
}

fn hasStandaloneAssertCall(line: []const u8) bool {
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, line, pos, "assert(")) |hit| {
        const before_ok = (hit == 0) or (!std.ascii.isAlphanumeric(line[hit - 1]) and line[hit - 1] != '_');
        if (before_ok and !insideQuotes(line[0..hit])) return true;
        pos = hit + 7;
    }
    return false;
}

fn insideQuotes(prefix: []const u8) bool {
    var in_dq = false;
    var i: usize = 0;
    while (i < prefix.len) : (i += 1) {
        if (prefix[i] == '\\') {
            i += 1;
            continue;
        }
        if (prefix[i] == '"') in_dq = !in_dq;
    }
    return in_dq;
}

fn isExemptSource(path: []const u8) bool {
    const exempt = [_][]const u8{ "third_party/", "/third_party/", "/tests/", "tests/", "apps/host/", "port/posix/", ".pb-c.", "zig-pkg/", ".zig-cache/" };
    for (exempt) |e| {
        if (std.mem.indexOf(u8, path, e) != null) return true;
    }
    return !(std.mem.endsWith(u8, path, ".c") or std.mem.endsWith(u8, path, ".cpp") or std.mem.endsWith(u8, path, ".h"));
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

    var bad: usize = 0;
    var ld_count: usize = 0;
    var src_count: usize = 0;
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file) continue;
        if (std.mem.indexOf(u8, entry.path, "third_party") != null or std.mem.indexOf(u8, entry.path, ".zig-cache") != null or std.mem.indexOf(u8, entry.path, "zig-pkg") != null) continue;
        if (std.mem.endsWith(u8, entry.path, ".ld") and (std.mem.startsWith(u8, entry.path, "libs/") or std.mem.startsWith(u8, entry.path, "examples/") or std.mem.startsWith(u8, entry.path, "apps/"))) {
            ld_count += 1;
            const c = root.readFileAlloc(io, entry.path, allocator, .limited(1024 * 1024)) catch continue;
            defer allocator.free(c);
            if (!checkLinkerScript(entry.path, c)) {
                try err.print("freestanding: {s}: forbidden end/_end or .heap\n", .{entry.path});
                bad += 1;
            }
        } else if (!isExemptSource(entry.path) and (std.mem.startsWith(u8, entry.path, "libs/") or std.mem.startsWith(u8, entry.path, "examples/") or std.mem.startsWith(u8, entry.path, "apps/") or std.mem.startsWith(u8, entry.path, "port/"))) {
            src_count += 1;
            const c = root.readFileAlloc(io, entry.path, allocator, .limited(2 * 1024 * 1024)) catch continue;
            defer allocator.free(c);
            if (!checkSourceAsserts(c)) {
                try err.print("freestanding: {s}: forbidden <assert.h> or assert()\n", .{entry.path});
                bad += 1;
            }
        }
    }
    try out.print("freestanding: {d} linker scripts, {d} sources checked, {d} violation(s)\n", .{ ld_count, src_count, bad });
    return if (bad == 0) 0 else 1;
}
