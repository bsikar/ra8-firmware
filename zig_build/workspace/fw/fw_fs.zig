//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `fw_fs`.

const std = @import("std");
const ws = @import("../workspace.zig");

pub fn build(pb: *ws.PkgBuilder) void {
    const b = pb.b;
    const target = pb.target;
    const optimize = pb.optimize;
    // No unwind tables in a freestanding archive, as in ra8_hal's (RA8FW-571).
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    _ = pb.addModule("fw_fs", .{
        .root_source_file = pb.path("src/fw_fs.zig"),
    });

    const root = b.createModule(.{
        .root_source_file = pb.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    const library = pb.addLibrary(.{ .name = "fw_fs", .linkage = .static, .root_module = root });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = false;

    const test_step = pb.addStep("test", "Run Zig fw_fs tests");
    const inline_tests = b.addTest(.{ .root_module = root });
    test_step.dependOn(&b.addRunArtifact(inline_tests).step);
    const roots = [_][]const u8{
        "tests/lock.zig",
        "tests/exfat_label.zig",
        "tests/attr.zig",
        "tests/utime.zig",
        "tests/space.zig",
        "tests/gpt.zig",
        "tests/lfn.zig",
        "tests/lfn_find.zig",
        "tests/utf.zig",
        "tests/upcase.zig",
        "tests/exfat_openw.zig",
        "tests/free_chain.zig",
        "tests/exfat_read.zig",
        "tests/alloc.zig",
        "tests/dirmk.zig",
        "tests/exfat_write.zig",
        "tests/exfat_stream.zig",
        "tests/exfat_fmt.zig",
        "tests/exfat_mutate.zig",
        "tests/exfat_dir.zig",
        "tests/fat_dir.zig",
        "tests/fat_state.zig",
        "tests/fat_mount.zig",
        "tests/fat_bytes.zig",
        "tests/fat_fileio.zig",
        "tests/stat.zig",
        "tests/file.zig",
        "tests/resolve.zig",
        "tests/label.zig",
        "tests/fat_core.zig",
        "tests/fat_entry.zig",
        "tests/dir_run.zig",
        "tests/dir_erase.zig",
        "tests/dir_write.zig",
        "tests/prim.zig",
        "tests/time.zig",
        "tests/fmt.zig",
        "tests/check.zig",
    };
    for (roots) |path| {
        const test_module = b.createModule(.{
            .root_source_file = pb.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("fw_fs", root);
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
}
