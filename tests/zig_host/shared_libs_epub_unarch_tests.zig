//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig-native host unit tests for `libs/codecs/fw_unarch`.

const std = @import("std");
const repo = @import("repo.zig");
const special = @import("special_tests.zig");

const UnarchSuiteSpec = struct {
    name: []const u8,
    suite_name: []const u8,
    root_source_file: []const u8,
    is_fuzz: bool = false,
};

const unarch_suites = [_]UnarchSuiteSpec{
    .{ .name = "fuzz_unarch_gzip", .suite_name = "app_unarch", .root_source_file = "../libs/codecs/fw_unarch/tests/fuzz_unarch_gzip.zig", .is_fuzz = true },
    .{ .name = "fuzz_unarch_tar", .suite_name = "app_unarch", .root_source_file = "../libs/codecs/fw_unarch/tests/fuzz_unarch_tar.zig", .is_fuzz = true },
    .{ .name = "fuzz_unarch_xz", .suite_name = "app_unarch", .root_source_file = "../libs/codecs/fw_unarch/tests/fuzz_unarch_xz.zig", .is_fuzz = true },
    .{ .name = "test_unarch_gzip", .suite_name = "app_unarch", .root_source_file = "../libs/codecs/fw_unarch/tests/unarch_gzip.zig" },
    .{ .name = "test_unarch_tar", .suite_name = "app_unarch", .root_source_file = "../libs/codecs/fw_unarch/tests/unarch_tar.zig" },
    .{ .name = "test_unarch_xz", .suite_name = "app_unarch", .root_source_file = "../libs/codecs/fw_unarch/tests/unarch_xz.zig" },
};

pub fn wireEpubAndUnarchTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    for (unarch_suites) |spec| {
        const matched = if (spec.is_fuzz)
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name, "fuzz" })
        else
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name });
        if (!matched) continue;

        const mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
        mod.addImport("fw_unarch", ctx.bundle.zig_archives.unarch_mod);
        mod.addImport("fw_imgdec", ctx.bundle.zig_archives.imgdec_mod);

        const exe = b.addTest(.{ .name = spec.name, .root_module = mod });
        exe.use_llvm = true;
        exe.use_lld = true;
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        const suite_label = if (spec.is_fuzz) "fuzz" else spec.suite_name;
        special.recordTest(b, ctx.manifest, suite_label, spec.name);
        count += 1;
    }
    return count;
}
