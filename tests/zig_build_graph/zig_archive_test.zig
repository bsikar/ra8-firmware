//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The archive optimisation rules, held against the REAL
//! cmake/ra8_app/zig_libs.cmake and the REAL cross-image wiring in
//! tests/zig_build_graph/cross_image.zig (part of RA8FW-339).
//!
//! Both files arrive as anonymous imports declared in build.zig, so they are
//! read at COMPILE time from the paths the build graph itself names. A test
//! that opened them through std.fs would be asserting something about the
//! working directory it happened to run in, and would pass vacuously wherever
//! that guess was wrong.

const std = @import("std");
const graph = @import("build_graph");
const zig_archive = graph.zig_archive;
const build_type = graph.build_type;

const cross_image_source = @embedFile("cross_image_source");

test "the cross-build asks for the selected configuration, not a fixed mode" {
    const argument = zig_archive.archiveOptimizeArgument(cross_image_source) orelse {
        std.debug.print(
            "cross_image.zig has no .optimize on the archive request in its" ++
                " for (app.zig_libraries) loop; nothing pins what a migrated" ++
                " archive is built at\n",
            .{},
        );
        return error.NoArchiveRequestInGraph;
    };
    if (!zig_archive.isConfigurationDriven(argument)) {
        std.debug.print(
            "cross_image.zig asks for a migrated archive at `{s}`, a mode pinned regardless of" ++
                " -Dbuild-type; at two of CMake's three configurations that is the wrong artifact\n",
            .{argument},
        );
        return error.ArchiveOptimizationPinned;
    }
}

test "an app in the table actually names a migrated library" {
    // Without one, every rule above is about a code path no app reaches, and
    // the zig_libraries hook reads as wiring that is never exercised (which is
    // exactly what it was, until the unwind-table link failure was fixed).
    var apps_with_archives: usize = 0;
    for (graph.cross_apps) |app| {
        if (app.zig_libraries.len == 0) continue;
        apps_with_archives += 1;
        for (app.zig_libraries) |lib_name| {
            // A migrated library named in `zig_libraries` is either declared in
            // `libraries` (LIBS -> zig_libs.cmake) or linked explicitly via
            // ra8_link_zig_library_for_cpu() with its inc/ dir on local.include_dirs.
            var declared = false;
            for (app.libraries) |library| {
                if (std.mem.eql(u8, library, lib_name)) declared = true;
            }
            const expected_inc = std.fmt.allocPrint(std.testing.allocator, "libs/{s}/inc", .{lib_name}) catch @panic("OOM");
            defer std.testing.allocator.free(expected_inc);
            const common_inc = "examples/ek_ra8d2/common/network_provision/inc";
            for (app.local.include_dirs) |dir| {
                if (std.mem.eql(u8, dir, expected_inc)) declared = true;
                if (std.mem.eql(u8, lib_name, "ra8_net_provision") and std.mem.eql(u8, dir, common_inc)) declared = true;
            }
            if (!declared) {
                std.debug.print(
                    "{s} cross-builds the {s} archive but does not name it in LIBS or local.include_dirs\n",
                    .{ app.name, lib_name },
                );
                return error.ArchiveNotInLibs;
            }
        }
    }
    try std.testing.expect(apps_with_archives >= 1);
}
