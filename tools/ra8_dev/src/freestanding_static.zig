//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/checks/freestanding_static_checks.py (+ selftest_assert):
//! checks target linker scripts for forbidden heap anchors (`end`/`_end`,
//! `.heap`) and target C/H sources for forbidden `<assert.h>` / `assert()`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

fn isIdentChar(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9') or c == '_';
}

pub fn stripComments(alloc: std.mem.Allocator, content: []const u8, strip_line_comments: bool) ![]u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < content.len) {
        if (i + 1 < content.len and content[i] == '/' and content[i + 1] == '*') {
            i += 2;
            while (i + 1 < content.len and !(content[i] == '*' and content[i + 1] == '/')) {
                if (content[i] == '\n') try out.append(alloc, '\n');
                i += 1;
            }
            if (i + 1 < content.len) {
                i += 2;
            } else {
                i = content.len;
            }
            try out.append(alloc, ' ');
            continue;
        }
        if (strip_line_comments and i + 1 < content.len and content[i] == '/' and content[i + 1] == '/') {
            while (i < content.len and content[i] != '\n') : (i += 1) {}
            try out.append(alloc, ' ');
            continue;
        }
        try out.append(alloc, content[i]);
        i += 1;
    }
    return out.items;
}

pub fn checkLinkerScript(alloc: std.mem.Allocator, content: []const u8, path: []const u8) ![]const []const u8 {
    const stripped = try stripComments(alloc, content, false);
    var violations: std.ArrayList([]const u8) = .empty;

    const needles = [_][]const u8{ "end", "_end" };
    for (needles) |sym| {
        var pos: usize = 0;
        while (std.mem.indexOfPos(u8, stripped, pos, sym)) |idx| {
            pos = idx + sym.len;
            if (idx > 0 and isIdentChar(stripped[idx - 1])) continue;
            if (idx + sym.len < stripped.len and isIdentChar(stripped[idx + sym.len])) continue;
            var cur = idx + sym.len;
            while (cur < stripped.len and (stripped[cur] == ' ' or stripped[cur] == '\t' or stripped[cur] == ')')) : (cur += 1) {}
            if (cur < stripped.len and stripped[cur] == '=' and (cur + 1 >= stripped.len or stripped[cur + 1] != '=')) {
                try violations.append(alloc, try std.fmt.allocPrint(alloc, "{s}: defines forbidden heap anchor '{s}'", .{ path, sym }));
            }
        }
    }

    var hpos: usize = 0;
    while (std.mem.indexOfPos(u8, stripped, hpos, ".heap")) |idx| {
        hpos = idx + ".heap".len;
        if (idx > 0 and isIdentChar(stripped[idx - 1])) continue;
        if (hpos < stripped.len and isIdentChar(stripped[hpos])) continue;
        try violations.append(alloc, try std.fmt.allocPrint(alloc, "{s}: defines forbidden '.heap' output section", .{path}));
        break;
    }
    return violations.items;
}

pub fn checkSourceAsserts(alloc: std.mem.Allocator, content: []const u8, path: []const u8) ![]const []const u8 {
    var violations: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, content, '\n');
    var in_block = false;
    var lineno: usize = 0;
    while (lines.next()) |raw| {
        lineno += 1;
        if (std.mem.indexOf(u8, raw, "<assert.h>") != null and std.mem.indexOf(u8, raw, "#") != null and std.mem.indexOf(u8, raw, "include") != null) {
            try violations.append(alloc, try std.fmt.allocPrint(alloc, "{s}: includes forbidden libc <assert.h>", .{path}));
        }
        const trimmed = std.mem.trimStart(u8, raw, " \t");
        const is_macro = trimmed.len > 0 and trimmed[0] == '#' and std.mem.indexOf(u8, trimmed, "define") != null;
        var i: usize = 0;
        var in_str = false;
        var str_ch: u8 = 0;
        while (i < raw.len) : (i += 1) {
            if (in_block) {
                if (i + 1 < raw.len and raw[i] == '*' and raw[i + 1] == '/') {
                    in_block = false;
                    i += 1;
                }
                continue;
            }
            if (in_str) {
                if (raw[i] == '\\') {
                    i += 1;
                    continue;
                }
                if (raw[i] == str_ch) in_str = false;
                continue;
            }
            if (i + 1 < raw.len and raw[i] == '/' and raw[i + 1] == '/') break;
            if (i + 1 < raw.len and raw[i] == '/' and raw[i + 1] == '*') {
                in_block = true;
                i += 1;
                continue;
            }
            if (raw[i] == '"' or raw[i] == '\'') {
                in_str = true;
                str_ch = raw[i];
                continue;
            }
            if (!is_macro and raw.len - i > 6 and std.mem.eql(u8, raw[i .. i + 6], "assert")) {
                if (i > 0 and isIdentChar(raw[i - 1])) continue;
                var j = i + 6;
                while (j < raw.len and (raw[j] == ' ' or raw[j] == '\t')) : (j += 1) {}
                if (j < raw.len and raw[j] == '(') {
                    try violations.append(alloc, try std.fmt.allocPrint(alloc, "{s}:{d}: uses forbidden standard assert()", .{ path, lineno }));
                    break;
                }
            }
        }
    }
    return violations.items;
}

pub fn checkAllLinkerScripts(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]const []const u8 {
    var violations: std.ArrayList([]const u8) = .empty;
    const roots = [_][]const u8{ "libs", "examples", "apps" };
    for (roots) |r| {
        const base = try std.fs.path.join(alloc, &.{ repo_root, r });
        var files: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, base, &.{ "third_party", "build", ".zig-cache" }, &files);
        for (files.items) |p| {
            if (!std.mem.endsWith(u8, p, ".ld")) continue;
            if (std.mem.indexOf(u8, p, "third_party") != null) continue;
            const rel = if (std.mem.startsWith(u8, p, repo_root)) std.mem.trimStart(u8, p[repo_root.len..], "/") else p;
            const content = fs_util.readFileAlloc(alloc, io, p, 1024 * 1024) catch continue;
            try violations.appendSlice(alloc, try checkLinkerScript(alloc, content, rel));
        }
    }
    return violations.items;
}

pub fn checkAllSourceAsserts(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]const []const u8 {
    var violations: std.ArrayList([]const u8) = .empty;
    const roots = [_][]const u8{ "libs", "examples", "apps", "port" };
    const exempt = [_][]const u8{ "third_party", "tests", "apps/host", "libs/core/ra8_posix", ".pb-c." };
    for (roots) |r| {
        const base = try std.fs.path.join(alloc, &.{ repo_root, r });
        var files: std.ArrayList([]const u8) = .empty;
        try fs_util.collectFilesRecursive(alloc, io, base, &.{ "third_party", "build", ".zig-cache" }, &files);
        for (files.items) |p| {
            if (!std.mem.endsWith(u8, p, ".c") and !std.mem.endsWith(u8, p, ".h")) continue;
            const rel = if (std.mem.startsWith(u8, p, repo_root)) std.mem.trimStart(u8, p[repo_root.len..], "/") else p;
            var skip = false;
            for (exempt) |e| {
                if (std.mem.indexOf(u8, rel, e) != null) {
                    skip = true;
                    break;
                }
            }
            if (skip) continue;
            const content = fs_util.readFileAlloc(alloc, io, p, 2 * 1024 * 1024) catch continue;
            try violations.appendSlice(alloc, try checkSourceAsserts(alloc, content, rel));
        }
    }
    return violations.items;
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    var check_scripts = false;
    var check_asserts = false;
    var selftest = false;
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--selftest")) selftest = true;
        if (std.mem.eql(u8, arg, "--check-scripts")) check_scripts = true;
        if (std.mem.eql(u8, arg, "--check-asserts")) check_asserts = true;
    }
    if (selftest) return try runSelftest(alloc, stdout, stderr);
    if (!check_scripts and !check_asserts) {
        check_scripts = true;
        check_asserts = true;
    }

    var failed = false;
    if (check_scripts) {
        const v = try checkAllLinkerScripts(alloc, io, repo_root);
        for (v) |msg| {
            failed = true;
            try stderr.print("FAIL: {s}\n", .{msg});
        }
    }
    if (check_asserts) {
        const v = try checkAllSourceAsserts(alloc, io, repo_root);
        for (v) |msg| {
            failed = true;
            try stderr.print("FAIL: {s}\n", .{msg});
        }
    }
    try stderr.flush();
    if (failed) return 1;
    try stdout.writeAll("freestanding-static: PASS\n");
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const bad_ld = "SECTIONS { PROVIDE(end = .); .heap : { } }\n";
    const v_ld = try checkLinkerScript(alloc, bad_ld, "bad.ld");
    if (v_ld.len < 2) {
        try stderr.writeAll("FAIL freestanding-static selftest: bad.ld missed\n");
        try stderr.flush();
        return 1;
    }
    const ok_ld = "/* PROVIDE(end = .); .heap */\nSECTIONS { .text : { } }\n";
    if ((try checkLinkerScript(alloc, ok_ld, "ok.ld")).len != 0) {
        try stderr.writeAll("FAIL freestanding-static selftest: ok.ld false positive\n");
        try stderr.flush();
        return 1;
    }
    const bad_c = "#include <assert.h>\nvoid f(int x) { assert(x > 0); }\n";
    if ((try checkSourceAsserts(alloc, bad_c, "bad.c")).len < 2) {
        try stderr.writeAll("FAIL freestanding-static selftest: bad.c missed\n");
        try stderr.flush();
        return 1;
    }
    const ok_c = "#define assert(x) ((void)0)\nvoid f(void) { /* assert(0); */ }\n";
    if ((try checkSourceAsserts(alloc, ok_c, "ok.c")).len != 0) {
        try stderr.writeAll("FAIL freestanding-static selftest: ok.c false positive\n");
        try stderr.flush();
        return 1;
    }
    const unterminated = try stripComments(alloc, "/* unterminated comment X", false);
    if (std.mem.indexOfScalar(u8, unterminated, 'X') != null) {
        try stderr.writeAll("FAIL freestanding-static selftest: unterminated block comment leaked tail byte\n");
        try stderr.flush();
        return 1;
    }
    try stdout.writeAll("ra8_dev freestanding-static --selftest: PASS (5 cases)\n");
    try stdout.flush();
    return 0;
}
