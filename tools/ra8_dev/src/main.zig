//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified Zig CLI replacing scripts/dev CLIs (`ra8_apps`, `list_libs`,
//! `scaffold`, `search`) and scripts/checks gates (`audit_init_order`,
//! `check_comment_format`, `lint_targets`, `freestanding_static_checks`).

const std = @import("std");
const dev = @import("ra8_dev");

fn printUsage(w: *std.Io.Writer) !void {
    try w.writeAll(
        \\usage: ra8_dev <subcommand> [args...]
        \\subcommands:
        \\  apps                 Firmware app discovery and selector resolution
        \\  libs                 List/filter first-party, shared, and vendor libs
        \\  scaffold             Generate project skeletons (app/host/lib/example/shared_lib)
        \\  search               Search Just commands, apps, libs, tests, and tools
        \\  audit-init           Audit firmware init order across examples/
        \\  comment-format       Check/fix single-line C/C++ block comments
        \\  lint-targets         Derive first-party files from git ls-files
        \\  freestanding-static  Static linker-script & assert checks
        \\  --selftest           Run all built-in selftests
        \\
    );
    try w.flush();
}

pub fn main(init: std.process.Init) !u8 {
    const io = init.io;
    const alloc = init.arena.allocator();
    const argv = try init.minimal.args.toSlice(alloc);

    var stdout_buf: [4096]u8 = undefined;
    var stderr_buf: [4096]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(io, &stdout_buf);
    var stderr = std.Io.File.stderr().writer(io, &stderr_buf);

    const env_root = init.environ_map.get("RA8_REPO_ROOT");
    const repo_root = try dev.fs_util.resolveRepoRoot(alloc, io, env_root);

    if (argv.len < 2) {
        try printUsage(&stdout.interface);
        return 0;
    }

    const sub = argv[1];
    const rest = argv[2..];

    if (std.mem.eql(u8, sub, "--selftest")) {
        var rc: u8 = 0;
        rc = @max(rc, try dev.apps.runSelftest(alloc, io, &stdout.interface, &stderr.interface));
        rc = @max(rc, try dev.libs.runSelftest(alloc, io, repo_root, &stdout.interface));
        rc = @max(rc, try dev.scaffold.runSelftest(alloc, io, repo_root, init.environ_map, &stdout.interface, &stderr.interface));
        rc = @max(rc, try dev.search.runSelftest(alloc, io, repo_root, &stdout.interface, &stderr.interface));
        rc = @max(rc, try dev.audit_init.runSelftest(alloc, io, repo_root, &stdout.interface, &stderr.interface));
        rc = @max(rc, try dev.lint_targets.runSelftest(alloc, io, &stdout.interface, &stderr.interface));
        rc = @max(rc, try dev.comment_format.runSelftest(alloc, &stdout.interface, &stderr.interface));
        rc = @max(rc, try dev.freestanding_static.runSelftest(alloc, &stdout.interface, &stderr.interface));
        return rc;
    }

    if (std.mem.eql(u8, sub, "apps")) {
        return try dev.apps.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "libs")) {
        return try dev.libs.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "scaffold")) {
        return try dev.scaffold.run(alloc, io, repo_root, init.environ_map, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "search")) {
        return try dev.search.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "audit-init")) {
        return try dev.audit_init.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "lint-targets")) {
        return try dev.lint_targets.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "comment-format")) {
        return try dev.comment_format.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "freestanding-static")) {
        return try dev.freestanding_static.run(alloc, io, repo_root, rest, &stdout.interface, &stderr.interface);
    } else if (std.mem.eql(u8, sub, "-h") or std.mem.eql(u8, sub, "--help")) {
        try printUsage(&stdout.interface);
        return 0;
    }

    try stderr.interface.print("ra8_dev: unknown subcommand '{s}'\n", .{sub});
    try stderr.interface.flush();
    return 2;
}
