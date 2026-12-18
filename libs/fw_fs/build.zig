//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `fw_fs`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    // No unwind tables in a freestanding archive, as in ra8_hal's (RA8FW-571).
    const unwind: ?std.lang.UnwindTables = if (target.result.os.tag == .freestanding) .none else null;

    _ = b.addModule("fw_fs", .{
        .root_source_file = b.path("src/fw_fs.zig"),
    });

    const root = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });
    const library = b.addLibrary(.{ .name = "fw_fs", .linkage = .static, .root_module = root });
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.bundle_compiler_rt = false;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_fs tests");
    const roots = [_][]const u8{
        "tests/lock_abi_test.zig",
        "tests/exfat_label_abi_test.zig",
        "tests/attr_abi_test.zig",
        "tests/utime_abi_test.zig",
        "tests/space_abi_test.zig",
        "tests/gpt_abi_test.zig",
        "tests/lfn_abi_test.zig",
        "tests/lfn_find_abi_test.zig",
        "tests/utf_abi_test.zig",
        "tests/upcase_abi_test.zig",
        "tests/exfat_openw_abi_test.zig",
        "tests/free_chain_abi_test.zig",
        "tests/exfat_read_abi_test.zig",
        "tests/alloc_abi_test.zig",
        "tests/dirmk_abi_test.zig",
        "tests/exfat_write_abi_test.zig",
        "tests/exfat_stream_abi_test.zig",
        "tests/exfat_fmt_abi_test.zig",
        "tests/exfat_mutate_abi_test.zig",
        "tests/exfat_dir_abi_test.zig",
        "tests/fat_dir_abi_test.zig",
        "tests/fat_state_abi_test.zig",
        "tests/fat_mount_abi_test.zig",
        "tests/fat_bytes_abi_test.zig",
        "tests/fat_fileio_abi_test.zig",
        "tests/stat_abi_test.zig",
        "tests/file_abi_test.zig",
        "tests/resolve_abi_test.zig",
        "tests/label_abi_test.zig",
        "tests/fat_core_abi_test.zig",
        "tests/fat_entry_abi_test.zig",
        "tests/dir_run_abi_test.zig",
        "tests/dir_erase_abi_test.zig",
        "tests/dir_write_abi_test.zig",
        "tests/prim_abi_test.zig",
        "tests/time_abi_test.zig",
        "tests/fmt_abi_test.zig",
        "tests/check_abi_test.zig",
    };
    for (roots) |path| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("fw_fs", root);
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
}
