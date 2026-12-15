//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Which library named in an app's `LIBS` contributes a Zig ARCHIVE, decided
//! by the rule rather than by a hand-kept list.
//!
//! `cmake/ra8_app/sources.cmake` holds the whole rule, and it runs over every
//! `LIBS` entry:
//!
//!     file(GLOB_RECURSE _ra8_lib_zig_srcs CONFIGURE_DEPENDS "${_ra8_lib_path}/src/*.zig")
//!     if(EXISTS "${_ra8_lib_path}/build.zig" AND _ra8_lib_zig_srcs)
//!       list(APPEND _ra8_lib_zig "${_ra8_lib}|${_ra8_lib_path}")
//!
//! Pure-C libraries whose `build.zig` exists only for host unit tests or C
//! header smoke checks (`comic`, `rabook_compile`, `rabook_import`) have no
//! `src/*.zig` sources, so CMake compiles their `src/*.c` directly into the
//! app instead of linking a Zig archive.
//!
//! `zig_libraries` stays as the explicit escape hatch for a library this rule
//! cannot see; it is unioned with what this returns.

const std = @import("std");
const src_tree = @import("src_tree.zig");

/// Where a `LIBS` name resolves on disk, in the order sources.cmake tries:
/// `libs/<name>` first, then `apps/shared_libs/<name>`. Null when neither
/// exists, which is the `ra8_io_bus` / `threadx` case: a LIBS name with no
/// directory of its own, handled elsewhere and contributing no archive.
pub fn pathFor(b: *std.Build, name: []const u8) ?[]const u8 {
    if (std.mem.eql(u8, name, "ra8_nimble_c6link")) return "libs/ra8_ble_host";
    const candidates = [_][]const u8{
        b.fmt("libs/{s}", .{name}),
        b.fmt("apps/shared_libs/{s}", .{name}),
    };
    for (candidates) |candidate| {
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

/// The rule itself: `build.zig` present alongside at least one `src/**/*.zig`.
pub fn contributesArchive(b: *std.Build, name: []const u8) bool {
    const path = pathFor(b, name) orelse return false;
    const build_file = b.fmt("{s}/build.zig", .{path});
    if (!src_tree.exists(b, build_file)) return false;
    const src_dir = b.fmt("{s}/src", .{path});
    return dirHasZigSources(b, src_dir);
}
