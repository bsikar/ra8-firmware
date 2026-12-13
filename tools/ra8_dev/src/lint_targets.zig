//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Port of scripts/checks/lint_targets.py: derive first-party code files
//! from git tracked + untracked-non-ignored paths, classify language by
//! suffix/basename/shebang, and apply SOUP / build-output exemptions.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const tracked_floor: usize = 1000;

pub const languages = [_][]const u8{ "c", "python", "shell", "cmake", "yaml", "just", "ld", "zig", "go" };

const excluded_prefixes = [_][]const u8{
    "libs/third_party/",
    "apps/shared_libs/third_party/",
    "libs/ra8_fonts/",
    "tools/vela/generated/",
};

const build_tree_roots = [_][]const u8{
    "docs", "examples", "local-poc", "port", "tests", "tools", "apps",
};

const tool_output_dir_names = [_][]const u8{
    ".zig-cache", "CMakeFiles", "_deps", "__pycache__", "node_modules",
};

fn isBuildDirName(name: []const u8) bool {
    return std.mem.eql(u8, name, "build") or
        std.mem.startsWith(u8, name, "build-") or
        std.mem.startsWith(u8, name, "build_") or
        std.mem.startsWith(u8, name, "cmake-build-");
}

pub fn isBuildOutput(rel: []const u8) bool {
    var parts: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, rel, '/');
    while (it.next()) |p| parts.append(std.heap.page_allocator, p) catch return false;
    defer parts.deinit(std.heap.page_allocator);
    if (parts.items.len <= 1) return false;

    const top = parts.items[0];
    var top_is_root = false;
    for (build_tree_roots) |r| {
        if (std.mem.eql(u8, top, r)) {
            top_is_root = true;
            break;
        }
    }
    for (parts.items[0 .. parts.items.len - 1], 0..) |part, idx| {
        for (tool_output_dir_names) |td| {
            if (std.mem.eql(u8, part, td)) return true;
        }
        if (isBuildDirName(part) and (idx == 0 or top_is_root)) return true;
    }
    return false;
}

pub fn isBuildOutputPath(repo_root: []const u8, path: []const u8) bool {
    var clean = path;
    if (std.mem.startsWith(u8, clean, repo_root)) {
        clean = std.mem.trimStart(u8, clean[repo_root.len..], "/\\");
    } else if (std.mem.startsWith(u8, clean, "./")) {
        clean = clean[2..];
    }
    clean = std.mem.trim(u8, clean, "/\\");
    return isBuildOutput(clean);
}

pub fn isExcluded(rel: []const u8, lang: ?[]const u8) bool {
    for (excluded_prefixes) |p| {
        if (std.mem.startsWith(u8, rel, p)) return true;
    }
    if (isBuildOutput(rel)) return true;
    if (lang) |l| {
        if (std.mem.eql(u8, l, "c") and std.mem.startsWith(u8, rel, "port/threadx/")) return true;
    }
    return false;
}

pub fn languageOf(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8, rel: []const u8) ?[]const u8 {
    const base = std.fs.path.basename(rel);
    if (std.mem.eql(u8, base, "CMakeLists.txt")) return "cmake";
    if (std.mem.eql(u8, base, "justfile") or std.mem.eql(u8, base, "Justfile")) return "just";

    const suffix_map = [_]struct { sfx: []const u8, lang: []const u8 }{
        .{ .sfx = ".c", .lang = "c" },
        .{ .sfx = ".h", .lang = "c" },
        .{ .sfx = ".cpp", .lang = "c" },
        .{ .sfx = ".hpp", .lang = "c" },
        .{ .sfx = ".cc", .lang = "c" },
        .{ .sfx = ".cxx", .lang = "c" },
        .{ .sfx = ".hh", .lang = "c" },
        .{ .sfx = ".hxx", .lang = "c" },
        .{ .sfx = ".py", .lang = "python" },
        .{ .sfx = ".sh", .lang = "shell" },
        .{ .sfx = ".bash", .lang = "shell" },
        .{ .sfx = ".cmake", .lang = "cmake" },
        .{ .sfx = ".yml", .lang = "yaml" },
        .{ .sfx = ".yaml", .lang = "yaml" },
        .{ .sfx = ".go", .lang = "go" },
        .{ .sfx = ".just", .lang = "just" },
        .{ .sfx = ".ld", .lang = "ld" },
        .{ .sfx = ".zig", .lang = "zig" },
    };
    for (suffix_map) |entry| {
        if (std.mem.endsWith(u8, rel, entry.sfx)) return entry.lang;
    }

    // Fall back to shebang inspection on extensionless files.
    if (std.mem.indexOfScalar(u8, base, '.') != null) return null;
    const full = std.fs.path.join(alloc, &.{ repo_root, rel }) catch return null;
    const text = fs_util.readFileAlloc(alloc, io, full, 256) catch return null;
    if (!std.mem.startsWith(u8, text, "#!")) return null;
    const nl = std.mem.indexOfScalar(u8, text, '\n') orelse text.len;
    const first_line = std.mem.trim(u8, text[2..nl], " \t\r");
    var tok_it = std.mem.tokenizeAny(u8, first_line, " \t");
    const first_tok = tok_it.next() orelse return null;
    var interp = std.fs.path.basename(first_tok);
    if (std.mem.eql(u8, interp, "env")) {
        while (tok_it.next()) |nxt| {
            if (!std.mem.startsWith(u8, nxt, "-") and std.mem.indexOfScalar(u8, nxt, '=') == null) {
                interp = std.fs.path.basename(nxt);
                break;
            }
        }
    }
    if (std.mem.eql(u8, interp, "sh") or std.mem.eql(u8, interp, "bash") or
        std.mem.eql(u8, interp, "zsh") or std.mem.eql(u8, interp, "dash")) return "shell";
    if (std.mem.startsWith(u8, interp, "python")) return "python";
    return null;
}

pub fn repoFiles(alloc: std.mem.Allocator, io: std.Io, repo_root: []const u8) ![]const []const u8 {
    const res = try fs_util.runCmd(alloc, io, &.{
        "git", "ls-files", "-z", "--cached", "--others", "--exclude-standard",
    }, repo_root);
    if (res.term != .exited or res.term.exited != 0) {
        return error.GitLsFilesFailed;
    }
    var seen = std.StringHashMap(void).init(alloc);
    var out: std.ArrayList([]const u8) = .empty;
    var it = std.mem.splitScalar(u8, res.stdout, 0);
    while (it.next()) |rel| {
        if (rel.len == 0 or seen.contains(rel)) continue;
        const full = try std.fs.path.join(alloc, &.{ repo_root, rel });
        if (!fs_util.fileExists(io, full)) continue;
        try seen.put(rel, {});
        try out.append(alloc, rel);
    }
    fs_util.sortStrings(out.items);
    return out.items;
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
            return try runSelftest(alloc, io, stdout, stderr);
        }
        if (std.mem.eql(u8, arg, "--list")) {
            for (languages) |l| try stdout.print("{s}\n", .{l});
            try stdout.flush();
            return 0;
        }
        if (std.mem.startsWith(u8, arg, "-")) {
            try stderr.writeAll("usage: ra8_dev lint-targets [--list|--selftest|LANGUAGE ...]\n");
            try stderr.flush();
            return 2;
        }
    }

    var requested: std.ArrayList([]const u8) = .empty;
    if (args.len == 0) {
        try requested.appendSlice(alloc, &languages);
    } else {
        for (args) |req| {
            var known = false;
            for (languages) |l| {
                if (std.mem.eql(u8, req, l)) {
                    known = true;
                    break;
                }
            }
            if (!known) {
                try stderr.print("lint-targets: unknown language '{s}'\n", .{req});
                try stderr.flush();
                return 2;
            }
            try requested.append(alloc, req);
        }
    }

    const tracked = try repoFiles(alloc, io, repo_root);
    if (tracked.len < tracked_floor) {
        try stderr.print("lint-targets: FATAL -- only {d} tracked path(s), floor is {d}.\n", .{ tracked.len, tracked_floor });
        try stderr.flush();
        return 2;
    }

    for (requested.items) |want_lang| {
        var count: usize = 0;
        for (tracked) |rel| {
            const lang = languageOf(alloc, io, repo_root, rel) orelse continue;
            if (!std.mem.eql(u8, lang, want_lang)) continue;
            if (isExcluded(rel, lang)) continue;
            try stdout.print("{s}\n", .{rel});
            count += 1;
        }
        if (count == 0) {
            try stderr.print("lint-targets: FATAL -- language '{s}' resolved to zero files.\n", .{want_lang});
            try stderr.flush();
            return 2;
        }
    }
    try stdout.flush();
    return 0;
}

pub fn runSelftest(alloc: std.mem.Allocator, io: std.Io, stdout: *std.Io.Writer, stderr: *std.Io.Writer) !u8 {
    const tmp_base = "/tmp/ra8-dev-lint-targets-selftest";
    _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};
    defer _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};

    const hook = try std.fs.path.join(alloc, &.{ tmp_base, "scripts/git/commit-msg" });
    try fs_util.writeFile(io, hook, "#!/usr/bin/env bash\nexit 0\n");

    const l1 = languageOf(alloc, io, tmp_base, "scripts/git/commit-msg");
    if (l1 == null or !std.mem.eql(u8, l1.?, "shell")) {
        try stderr.writeAll("FAIL lint-targets selftest: shebang-only hook not classified as shell\n");
        try stderr.flush();
        return 1;
    }
    if (!isBuildOutput("tools/demo/build/object.o") or
        !isBuildOutput("apps/host/reg/.zig-cache/cache.zig") or
        isBuildOutput("scripts/build/helper.sh"))
    {
        try stderr.writeAll("FAIL lint-targets selftest: build-output classification failed\n");
        try stderr.flush();
        return 1;
    }
    try stdout.writeAll("ra8_dev lint-targets --selftest: PASS (shebang, build-output, exclusions)\n");
    try stdout.flush();
    return 0;
}
