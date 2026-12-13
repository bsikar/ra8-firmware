//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fs_util = @import("fs_util.zig");
const sbom = @import("sbom.zig");

fn runGit(alloc: std.mem.Allocator, io: std.Io, cwd: []const u8, env: *const std.process.Environ.Map, args: []const []const u8) !void {
    const argv = try alloc.alloc([]const u8, 1 + args.len);
    argv[0] = "git";
    @memcpy(argv[1..], args);
    const res = try std.process.run(alloc, io, .{
        .argv = argv,
        .cwd = .{ .path = cwd },
        .environ_map = env,
        .stdout_limit = .limited(1024 * 1024),
        .stderr_limit = .limited(1024 * 1024),
    });
    if (res.term != .exited or res.term.exited != 0) return error.GitFailed;
}

pub fn runOnDir(alloc: std.mem.Allocator, io: std.Io, tmp_root: []const u8) !usize {
    var clean_env: std.process.Environ.Map = .init(alloc);
    try clean_env.put("PATH", "/usr/local/bin:/usr/bin:/bin");
    try clean_env.put("GIT_CONFIG_GLOBAL", "/dev/null");

    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "libs/third_party/demo/src.c"), "int x = 1;\n");
    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "libs/third_party/demo/hdr.h"), "#define DEMO_VERSION 1\n");
    try runGit(alloc, io, tmp_root, &clean_env, &.{ "init", "-q" });
    try runGit(alloc, io, tmp_root, &clean_env, &.{ "add", "libs" });

    var ctx = sbom.Context{ .alloc = alloc, .io = io, .root = tmp_root, .clean_env = &clean_env };
    const e1 = try sbom.gitLsFiles(&ctx, "libs/third_party/demo");
    const d1 = try sbom.digestEntries(&ctx, e1, "libs/third_party/demo");
    const e2 = try sbom.gitLsFiles(&ctx, "libs/third_party/demo");
    const d2 = try sbom.digestEntries(&ctx, e2, "libs/third_party/demo");

    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "libs/third_party/demo/src.c"), "int x = 2;\n");
    const e3 = try sbom.gitLsFiles(&ctx, "libs/third_party/demo");
    const d3 = try sbom.digestEntries(&ctx, e3, "libs/third_party/demo");

    try fs_util.writeFile(io, try fs_util.joinRel(alloc, tmp_root, "libs/third_party/demo/extra.c"), "int y = 0;\n");
    const e4 = try sbom.gitLsFiles(&ctx, "libs/third_party/demo");
    const d4 = try sbom.digestEntries(&ctx, e4, "libs/third_party/demo");

    var fails: usize = 0;
    if (!std.mem.eql(u8, &d1, &d2)) fails += 1;
    if (std.mem.eql(u8, &d1, &d3)) fails += 1;
    if (std.mem.eql(u8, &d3, &d4)) fails += 1;
    return fails;
}

pub fn runCli(alloc: std.mem.Allocator, io: std.Io, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var seed: [8]u8 = undefined;
    io.random(&seed);
    const tmp_dir = try std.fmt.allocPrint(alloc, "/tmp/ra8_gen_sbom_{x}", .{std.mem.readInt(u64, &seed, .little)});
    defer std.Io.Dir.cwd().deleteTree(io, tmp_dir) catch {};
    const fails = try runOnDir(alloc, io, tmp_dir);
    if (fails > 0) {
        try err_out.print("sbom --selftest: {d} check(s) failed\n", .{fails});
        return 1;
    }
    try out.print("sbom --selftest: all 3 digest checks pass.\n", .{});
    return 0;
}
