//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Determines which library named in an app's `libraries` contributes a static
//! Zig archive (`lib<name>.a`) to the final link.
//!
//! A package qualifies when it ships a `build.zig` alongside at least one
//! `src/**/*.zig` source file. Pure-Zig module imports are wired separately by
//! `cross_image_zig.addFirmwareImports`; these static archives remain linked
//! for `export fn` backing symbols during Stage-2 migration and C-ABI seams.

const std = @import("std");
const src_tree = @import("src_tree.zig");

/// Resolve a library name to its repository directory (`libs/<name>` first,
/// then `apps/shared_libs/<name>`). Returns null for virtual aliases such as
/// `ra8_io_bus` or middleware names without a library directory.
pub fn pathFor(b: *std.Build, name: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, name, "ra8_nimble_c6link")) return "libs/net/ra8_ble_host";
    const domains = [_][]const u8{ "core", "os", "drivers", "boards", "hal", "codecs", "net", "security" };
    for (domains) |dom| {
        const candidate = b.fmt("libs/{s}/{s}", .{ dom, name });
        if (src_tree.exists(b, candidate)) return candidate;
    }
    return null;
}

fn dirHasZigSources(b: *std.Build, rel: []const u8) bool {
    var dir = src_tree.openDir(b, rel) catch return false;
    defer dir.close(b.graph.io);

    var it = dir.iterate();
    while (it.next(b.graph.io) catch return false) |entry| {
        switch (entry.kind) {
            .file => if (std.mem.endsWith(u8, entry.name, ".zig")) return true,
            .directory => {
                const sub = b.fmt("{s}/{s}", .{ rel, entry.name });
                if (dirHasZigSources(b, sub)) return true;
            },
            else => {},
        }
    }
    return false;
}

/// True when the package ships `build.zig` alongside at least one `src/**/*.zig`.
pub fn contributesArchive(b: *std.Build, name: []const u8) bool {
    const path = pathFor(b, name) orelse return false;
    const build_file = b.fmt("{s}/build.zig", .{path});
    if (!src_tree.exists(b, build_file)) return false;
    const src_dir = b.fmt("{s}/src", .{path});
    return dirHasZigSources(b, src_dir);
}
