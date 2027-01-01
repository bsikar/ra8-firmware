//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig project skeleton generator for `app`, `host`, `lib`, `example`,
//! and `shared_lib`.

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub const scaffold_types = [_][]const u8{ "app", "host", "lib", "example", "shared_lib" };
pub const valid_boards = [_][]const u8{ "ek_ra8d2", "fpb_ra8e1", "fpb_ra4t1", "ra8p1_foundation" };
pub const valid_lib_domains = [_][]const u8{ "boards", "codecs", "core", "drivers", "hal", "net", "os", "security" };

// lib(4) + shared_lib(4) + host(4) + example(5) + app(5) = 22 files
const generated_file_count: usize = 22;

pub const ScaffoldOptions = struct {
    board: []const u8 = "ek_ra8d2",
    domain: []const u8 = "core",
};

pub fn isValidProjectName(value: []const u8) bool {
    if (value.len == 0) return false;
    if (value[0] < 'a' or value[0] > 'z') return false;
    for (value[1..]) |c| {
        const ok = (c >= 'a' and c <= 'z') or (c >= '0' and c <= '9') or c == '_';
        if (!ok) return false;
    }
    return true;
}

pub fn isValidBoard(value: []const u8) bool {
    for (valid_boards) |b| if (std.mem.eql(u8, b, value)) return true;
    return false;
}

pub fn isValidLibDomain(value: []const u8) bool {
    for (valid_lib_domains) |d| if (std.mem.eql(u8, d, value)) return true;
    return false;
}

fn boardLaneName(board: []const u8) []const u8 {
    if (std.mem.eql(u8, board, "fpb_ra8e1")) return "fpb-ra8e1";
    if (std.mem.eql(u8, board, "fpb_ra4t1")) return "fpb-ra4t1";
    if (std.mem.eql(u8, board, "ra8p1_foundation")) return "ra8p1";
    return "ek-ra8d2";
}

fn boardManifestName(board: []const u8) []const u8 {
    if (std.mem.eql(u8, board, "ra8p1_foundation")) return "ra8p1";
    return board;
}

fn formatLibSrc(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! {s}
        \\
        \\/// Initialize {s} state.
        \\pub fn init() void {{}}
        \\
    , .{ desc, name });
}

fn formatSharedBuildZig(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\const std = @import("std");
        \\
        \\pub fn build(b: *std.Build) void {{
        \\    _ = b.addModule("{s}", .{{
        \\        .root_source_file = b.path("src/{s}.zig"),
        \\    }});
        \\}}
        \\
    , .{ name, name });
}

fn formatLibBuildZigZon(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\.{{
        \\    .name = .{s},
        \\    .version = "0.1.0",
        \\    .minimum_zig_version = "0.17.0",
        \\    .paths = .{{
        \\        "build.zig",
        \\        "build.zig.zon",
        \\        "src",
        \\    }},
        \\}}
        \\
    , .{name});
}

fn formatHostBuildZig(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\const std = @import("std");
        \\
        \\pub fn build(b: *std.Build) void {{
        \\    const exe = b.addExecutable(.{{
        \\        .name = "{s}",
        \\        .root_module = b.createModule(.{{
        \\            .root_source_file = b.path("src/main.zig"),
        \\            .target = b.graph.host,
        \\            .optimize = b.standardOptimizeOption(.{{}}),
        \\        }}),
        \\    }});
        \\    b.installArtifact(exe);
        \\}}
        \\
    , .{name});
}

fn formatHostMain(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! {s}
        \\
        \\const std = @import("std");
        \\const lib = @import("{s}.zig");
        \\
        \\pub fn main() !void {{
        \\    lib.init();
        \\    std.debug.print("Hello from {s}!\n", .{{}});
        \\}}
        \\
    , .{ desc, name, name });
}

fn formatHostTest(alloc: std.mem.Allocator, name: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! Unit tests for {s}
        \\
        \\const std = @import("std");
        \\const lib = @import("../src/{s}.zig");
        \\
        \\test "{s} init runs" {{
        \\    lib.init();
        \\    try std.testing.expect(true);
        \\}}
        \\
    , .{ name, name, name });
}

fn formatFwAppZon(alloc: std.mem.Allocator, name: []const u8, board: []const u8, desc: []const u8) ![]u8 {
    const manifest_board = boardManifestName(board);
    if (std.mem.eql(u8, manifest_board, "ek_ra8d2")) {
        return std.fmt.allocPrint(alloc,
            \\.{{
            \\    .name = "{s}",
            \\    .stack_bytes = 2200,
            \\    .description = "{s}",
            \\    // .libs = .{{"ra8_board_ek_ra8d2"}},
            \\}}
            \\
        , .{ name, desc });
    }
    return std.fmt.allocPrint(alloc,
        \\.{{
        \\    .name = "{s}",
        \\    .board = "{s}",
        \\    .stack_bytes = 2200,
        \\    .description = "{s}",
        \\}}
        \\
    , .{ name, manifest_board, desc });
}

fn formatVerifyZon(alloc: std.mem.Allocator, name: []const u8, board: []const u8) ![]u8 {
    const lane = boardLaneName(board);
    return std.fmt.allocPrint(alloc,
        \\.{{
        \\    .schema_version = 1,
        \\    .shared = .{{
        \\        .lanes = .{{"{s}"}},
        \\        .mode = .uart_scrape,
        \\        .expect = "{s}: PASS",
        \\        .expect_negative = .{{
        \\            "FAIL",
        \\            "HardFault",
        \\            "TIMEOUT",
        \\        }},
        \\        .hil_timeout_s = 10,
        \\    }},
        \\}}
        \\
    , .{ lane, name });
}

fn formatExampleReadme(alloc: std.mem.Allocator, name: []const u8, board: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\# {s}
        \\
        \\{s}
        \\
        \\## Board
        \\
        \\- Target board: `{s}`
        \\- Build: `zig build arm -Dapp={s}`
        \\- Verify shapes ledger: `zig build shapes`
        \\
    , .{ name, desc, board, name });
}

fn formatFwMain(alloc: std.mem.Allocator, name: []const u8, desc: []const u8) ![]u8 {
    return std.fmt.allocPrint(alloc,
        \\//! SPDX-License-Identifier: MIT
        \\//! Copyright (c) 2026 Brighton Sikarskie
        \\//!
        \\//! {s}
        \\
        \\const app = @import("{s}.zig");
        \\
        \\pub fn main() void {{
        \\    app.init();
        \\    while (true) {{
        \\        asm volatile ("wfi");
        \\    }}
        \\}}
        \\
    , .{ desc, name });
}

fn maybeZigFormat(io: std.Io, path: []const u8) void {
    if (!std.mem.endsWith(u8, path, ".zig")) return;
    var child = std.process.spawn(io, .{
        .argv = &.{ "zig", "fmt", path },
        .stdin = .ignore,
        .stdout = .ignore,
        .stderr = .ignore,
    }) catch return;
    _ = child.wait(io) catch return;
}

fn createFile(io: std.Io, path: []const u8, content: []const u8, stdout: *std.Io.Writer) !void {
    if (fs_util.fileExists(io, path)) {
        try stdout.print("Skipped: {s} (already exists)\n", .{path});
        return;
    }
    const trimmed = std.mem.trimStart(u8, content, " \t\r\n");
    try fs_util.writeFile(io, path, trimmed);
    maybeZigFormat(io, path);
    try stdout.print("Created: {s}\n", .{path});
}

pub fn scaffoldProjectWithOptions(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    target_root: []const u8,
    project_type: []const u8,
    name: []const u8,
    opts: ScaffoldOptions,
    stdout: *std.Io.Writer,
) !void {
    _ = repo_root;
    if (std.mem.eql(u8, project_type, "lib")) {
        const dir = try std.fs.path.join(alloc, &.{ target_root, "libs", opts.domain, name });
        const desc = try std.fmt.allocPrint(alloc, "Library: {s}", .{name});
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "build.zig" }), try formatSharedBuildZig(alloc, name), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "build.zig.zon" }), try formatLibBuildZigZon(alloc, name), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "src", try std.fmt.allocPrint(alloc, "{s}.zig", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "tests", try std.fmt.allocPrint(alloc, "{s}.zig", .{name}) }), try formatHostTest(alloc, name), stdout);
        try stdout.print("\nLibrary {s} scaffolded at {s}! You can now depend on it via .libs in an app's app.zon.\n", .{ name, dir });
    } else if (std.mem.eql(u8, project_type, "shared_lib")) {
        const dir = try std.fs.path.join(alloc, &.{ target_root, "apps/shared_libs", name });
        const desc = try std.fmt.allocPrint(alloc, "Shared Library: {s}", .{name});
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "build.zig" }), try formatSharedBuildZig(alloc, name), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "build.zig.zon" }), try formatLibBuildZigZon(alloc, name), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "src", try std.fmt.allocPrint(alloc, "{s}.zig", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "tests", try std.fmt.allocPrint(alloc, "{s}.zig", .{name}) }), try formatHostTest(alloc, name), stdout);
        try stdout.print("\nProject {s} scaffolded at {s}!\n", .{ name, dir });
    } else if (std.mem.eql(u8, project_type, "host")) {
        const dir = try std.fs.path.join(alloc, &.{ target_root, "apps/host", name });
        const desc = try std.fmt.allocPrint(alloc, "Host App: {s}", .{name});
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "build.zig" }), try formatHostBuildZig(alloc, name), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "src/main.zig" }), try formatHostMain(alloc, name, desc), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "src", try std.fmt.allocPrint(alloc, "{s}.zig", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "tests", try std.fmt.allocPrint(alloc, "{s}.zig", .{name}) }), try formatHostTest(alloc, name), stdout);
        try stdout.print("\nProject {s} scaffolded at {s}!\n", .{ name, dir });
    } else {
        const is_ex = std.mem.eql(u8, project_type, "example");
        const dir = try std.fs.path.join(alloc, &.{ target_root, "examples", opts.board, name });
        const desc = try std.fmt.allocPrint(alloc, "{s}: {s}", .{ if (is_ex) "Example" else "App", name });
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "app.zon" }), try formatFwAppZon(alloc, name, opts.board, desc), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "verify.zon" }), try formatVerifyZon(alloc, name, opts.board), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "README.md" }), try formatExampleReadme(alloc, name, opts.board, desc), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "src/main.zig" }), try formatFwMain(alloc, name, desc), stdout);
        try createFile(io, try std.fs.path.join(alloc, &.{ dir, "src", try std.fmt.allocPrint(alloc, "{s}.zig", .{name}) }), try formatLibSrc(alloc, name, desc), stdout);
        try stdout.print("\nProject {s} scaffolded at {s}!\n", .{ name, dir });
    }
}

pub fn scaffoldProject(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    target_root: []const u8,
    project_type: []const u8,
    name: []const u8,
    stdout: *std.Io.Writer,
) !void {
    return scaffoldProjectWithOptions(alloc, io, repo_root, target_root, project_type, name, .{}, stdout);
}

pub fn run(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    env: ?*const std.process.Environ.Map,
    args: []const []const u8,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--selftest")) return try runSelftest(alloc, io, repo_root, env, stdout, stderr);
    }
    var opts: ScaffoldOptions = .{};
    var positional: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        if (std.mem.eql(u8, args[i], "--board") and i + 1 < args.len) {
            i += 1;
            opts.board = args[i];
        } else if (std.mem.eql(u8, args[i], "--domain") and i + 1 < args.len) {
            i += 1;
            opts.domain = args[i];
        } else if (std.mem.startsWith(u8, args[i], "--")) {
            try stderr.print("error: unknown option '{s}'\n", .{args[i]});
            try stderr.flush();
            return 2;
        } else {
            try positional.append(alloc, args[i]);
        }
    }
    if (positional.items.len < 2) {
        try stderr.writeAll("usage: ra8_dev scaffold <app|host|lib|example|shared_lib> <name> [--board <board>] [--domain <domain>]\n");
        try stderr.flush();
        return 2;
    }
    const kind = positional.items[0];
    const name = positional.items[1];
    var valid_kind = false;
    for (scaffold_types) |t| {
        if (std.mem.eql(u8, t, kind)) {
            valid_kind = true;
            break;
        }
    }
    if (!valid_kind) {
        try stderr.print("error: unknown scaffold type '{s}'\n", .{kind});
        try stderr.flush();
        return 2;
    }
    if (!isValidProjectName(name)) {
        try stderr.print("error: invalid project name '{s}' (must match [a-z][a-z0-9_]*)\n", .{name});
        try stderr.flush();
        return 2;
    }
    if (!isValidBoard(opts.board)) {
        try stderr.print("error: invalid --board '{s}' (expected ek_ra8d2|fpb_ra8e1|fpb_ra4t1|ra8p1_foundation)\n", .{opts.board});
        try stderr.flush();
        return 2;
    }
    if (!isValidLibDomain(opts.domain)) {
        try stderr.print("error: invalid --domain '{s}' (expected boards|codecs|core|drivers|hal|net|os|security)\n", .{opts.domain});
        try stderr.flush();
        return 2;
    }
    try scaffoldProjectWithOptions(alloc, io, repo_root, repo_root, kind, name, opts, stdout);
    try stdout.flush();
    return 0;
}

pub fn runSelftest(
    alloc: std.mem.Allocator,
    io: std.Io,
    repo_root: []const u8,
    env: ?*const std.process.Environ.Map,
    stdout: *std.Io.Writer,
    stderr: *std.Io.Writer,
) !u8 {
    const good = [_][]const u8{ "reader", "ra8_demo", "app2" };
    const bad = [_][]const u8{ "", "../escape", "two-words", "Upper", "2fast", "name/path", "space name" };
    for (good) |g| {
        if (!isValidProjectName(g)) {
            try stderr.print("FAIL valid name rejected: {s}\n", .{g});
            try stderr.flush();
            return 1;
        }
    }
    for (bad) |b| {
        if (isValidProjectName(b)) {
            try stderr.print("FAIL unsafe name accepted: {s}\n", .{b});
            try stderr.flush();
            return 1;
        }
    }
    const tmp_base = try fs_util.makeUniqueTempDir(alloc, io, env, "ra8-dev-scaffold-selftest");
    defer _ = std.Io.Dir.cwd().deleteTree(io, tmp_base) catch {};
    var sink_buf: [1024]u8 = undefined;
    var sink = std.Io.Writer.Discarding.init(&sink_buf);
    for (scaffold_types) |kind| {
        const pname = try std.fmt.allocPrint(alloc, "probe_{s}", .{kind});
        const opts: ScaffoldOptions = if (std.mem.eql(u8, kind, "example"))
            .{ .board = "fpb_ra8e1" }
        else if (std.mem.eql(u8, kind, "lib"))
            .{ .domain = "drivers" }
        else
            .{};
        try scaffoldProjectWithOptions(alloc, io, repo_root, tmp_base, kind, pname, opts, &sink.writer);
    }
    var files: std.ArrayList([]const u8) = .empty;
    try fs_util.collectFilesRecursive(alloc, io, tmp_base, &.{}, &files);
    if (files.items.len != generated_file_count) {
        try stderr.print("FAIL scaffold count: {d} != {d}\n", .{ files.items.len, generated_file_count });
        try stderr.flush();
        return 1;
    }
    var saw_lib_zon = false;
    var saw_example_verify = false;
    for (files.items) |f| {
        const norm = try fs_util.normalizeSlashes(alloc, f);
        if (std.mem.endsWith(u8, norm, ".c") or std.mem.endsWith(u8, norm, ".h")) {
            try stderr.print("FAIL scaffold generated C file: {s}\n", .{norm});
            try stderr.flush();
            return 1;
        }
        if (std.mem.indexOf(u8, norm, "hw_pending") != null or std.mem.indexOf(u8, norm, "apps/board/stand_alone") != null) {
            try stderr.print("FAIL scaffold emitted deleted legacy path: {s}\n", .{norm});
            try stderr.flush();
            return 1;
        }
        if (std.mem.endsWith(u8, norm, "libs/drivers/probe_lib/build.zig.zon")) saw_lib_zon = true;
        if (std.mem.endsWith(u8, norm, "examples/fpb_ra8e1/probe_example/verify.zon")) saw_example_verify = true;
        if (std.mem.endsWith(u8, norm, "libs/drivers/probe_lib/build.zig")) {
            const btxt = try fs_util.readFileAlloc(alloc, io, f, 64 * 1024);
            if (std.mem.indexOf(u8, btxt, ".target") != null or std.mem.indexOf(u8, btxt, ".optimize") != null) {
                try stderr.writeAll("FAIL scaffold lib build.zig sets target/optimize on b.addModule\n");
                try stderr.flush();
                return 1;
            }
        }
    }
    if (!saw_lib_zon or !saw_example_verify) {
        try stderr.writeAll("FAIL scaffold missing domain-grouped build.zig.zon or flattened example verify.zon\n");
        try stderr.flush();
        return 1;
    }
    try stdout.print("ra8_dev scaffold --selftest: PASS (3 valid names, 7 unsafe names, {d} generated Zig/zon/md files)\n", .{files.items.len});
    try stdout.flush();
    return 0;
}

test "ra8_dev scaffold validates lowercase snake_case project names, boards, and domains" {
    const testing = std.testing;
    try testing.expect(isValidProjectName("my_app_1"));
    try testing.expect(!isValidProjectName(""));
    try testing.expect(!isValidProjectName("1bad"));
    try testing.expect(!isValidProjectName("BadName"));
    try testing.expect(!isValidProjectName("bad-dash"));
    try testing.expect(isValidBoard("ek_ra8d2"));
    try testing.expect(isValidBoard("fpb_ra8e1"));
    try testing.expect(!isValidBoard("hw_pending"));
    try testing.expect(isValidLibDomain("drivers"));
    try testing.expect(!isValidLibDomain("invalid_domain"));
    try testing.expectEqual(@as(usize, 5), scaffold_types.len);
}
