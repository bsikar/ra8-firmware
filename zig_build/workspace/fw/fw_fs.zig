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
        "tests/lock_test.zig",
        "tests/exfat_label_test.zig",
        "tests/attr_test.zig",
        "tests/utime_test.zig",
        "tests/space_test.zig",
        "tests/gpt_test.zig",
        "tests/lfn_test.zig",
        "tests/lfn_find_test.zig",
        "tests/utf_test.zig",
        "tests/upcase_test.zig",
        "tests/exfat_openw_test.zig",
        "tests/free_chain_test.zig",
        "tests/exfat_read_test.zig",
        "tests/alloc_test.zig",
        "tests/dirmk_test.zig",
        "tests/exfat_write_test.zig",
        "tests/exfat_stream_test.zig",
        "tests/exfat_fmt_test.zig",
        "tests/exfat_mutate_test.zig",
        "tests/exfat_dir_test.zig",
        "tests/fat_dir_test.zig",
        "tests/fat_state_test.zig",
        "tests/fat_mount_test.zig",
        "tests/fat_bytes_test.zig",
        "tests/fat_fileio_test.zig",
        "tests/stat_test.zig",
        "tests/file_test.zig",
        "tests/resolve_test.zig",
        "tests/label_test.zig",
        "tests/fat_core_test.zig",
        "tests/fat_entry_test.zig",
        "tests/dir_run_test.zig",
        "tests/dir_erase_test.zig",
        "tests/dir_write_test.zig",
        "tests/prim_test.zig",
        "tests/time_test.zig",
        "tests/fmt_test.zig",
        "tests/check_test.zig",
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
