// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Repository-relative path helpers for the host test graph.
//!
//! The graph is wired into the root build (`zig build host-tests`), so the build
//! root is the repository root. Suite tables keep naming sources relative to
//! `tests/` (`hal/tests/x_test.zig`), with a leading `../` for files elsewhere in
//! the repository (`../libs/fw_box/src/x.zig`); these helpers translate that
//! convention into build-root paths.

const std = @import("std");

/// Translate a `tests/`-relative path (`../` reaches the repository root) into a
/// build-root-relative path.
pub fn resolve(b: *std.Build, rel: []const u8) []const u8 {
    if (std.mem.eql(u8, rel, "..")) return ".";
    if (std.mem.startsWith(u8, rel, "../")) return rel["../".len..];
    return b.fmt("tests/{s}", .{rel});
}

/// `LazyPath` for a `tests/`-relative source path.
pub fn path(b: *std.Build, rel: []const u8) std.Build.LazyPath {
    return b.path(resolve(b, rel));
}

/// Canonical absolute path of the repository root (the build root).
pub fn rootPath(b: *std.Build) []const u8 {
    const cwd = std.process.currentPathAlloc(b.graph.io, b.allocator) catch |err|
        std.debug.panic("host_tests: cannot read cwd: {s}", .{@errorName(err)});
    const joined = b.root.joinString(b.allocator, ".") catch @panic("OOM");
    return b.pathResolve(&.{ cwd, joined });
}
