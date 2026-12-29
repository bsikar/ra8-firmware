//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package for the first-party bounded-memory
//! XZ/LZMA2 decoder (`libs/codecs/fw_xz`), replacing `xz_embedded`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    // Public Zig module (`@import("fw_xz")`) for direct freestanding Zig callers.
    const fw_xz_mod = b.addModule("fw_xz", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Host test suite: unit, corpus, unarch_xz fixture parity, ARM/Thumb BCJ,
    // header/index/footer/LZMA2 edge cases, budget limits, and fuzzing.
    const test_step = b.step("test", "Run fw_xz unit, corpus, parity, BCJ, edge, and fuzz tests");

    const unarch_fixtures_mod = b.createModule(.{
        .root_source_file = b.path("../fw_unarch/tests/unarch_xz_fixture.zig"),
        .target = target,
        .optimize = optimize,
    });

    _ = fw_xz_mod;
    const inline_test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    inline_test_mod.addImport("unarch_fixtures", unarch_fixtures_mod);
    const fx_files = [_][]const u8{
        "arm_bcj",         "arm_bcj_off",  "thumb_bcj",   "thumb_bcj_off", "bcj_chain",
        "multi_block",     "uncomp_chunk", "check_none",  "empty",         "concat",
        "small_dict_wrap", "lc0_lp4_pb4",  "lc4_lp0_pb0",
    };
    for (fx_files) |fx| {
        inline_test_mod.addAnonymousImport(
            b.fmt("fx_{s}", .{fx}),
            .{ .root_source_file = b.path(b.fmt("tests/fixtures/{s}.xz", .{fx})) },
        );
    }
    const inline_tests = b.addTest(.{ .root_module = inline_test_mod });
    test_step.dependOn(&b.addRunArtifact(inline_tests).step);
}
