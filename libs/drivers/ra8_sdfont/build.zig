//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_sdfont`: Zig SD font loader module (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const sdmmc_mod = b.dependency("ra8_sdmmc_spi", .{ .target = target, .optimize = optimize }).module("ra8_sdmmc_spi");
    const fs_mod = b.dependency("fw_fs", .{ .target = target, .optimize = optimize }).module("fw_fs");

    const root_mod = b.addModule("ra8_sdfont", .{
        .imports = &.{
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod },
            .{ .name = "fw_fs", .module = fs_mod },
        },
        .root_source_file = b.path("src/ra8_sdfont.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig ra8_sdfont tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root_mod })).step);

    const bus_test_mod = b.createModule(.{
        .imports = &.{
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod },
            .{ .name = "fw_fs", .module = fs_mod },
        },
        .root_source_file = b.path("src/internal/bus.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bus_test_mod })).step);

    for ([_][]const u8{
        "src/internal/root.zig",
        "src/internal/policy.zig",
        "src/internal/abi_types.zig",
    }) |source| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(source),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
    }
    const fs_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });
    const fs_sdmmc_mod = b.dependency("ra8_sdmmc_spi", .{ .target = fs_target, .optimize = .ReleaseSmall }).module("ra8_sdmmc_spi");
    const fs_hal_mod = fs_sdmmc_mod.import_table.get("ra8_hal").?;
    const fs_fw_fs_mod = b.dependency("fw_fs", .{ .target = fs_target, .optimize = .ReleaseSmall }).module("fw_fs");
    const fs_root_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_sdfont.zig"),
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "ra8_hal", .module = fs_hal_mod },
            .{ .name = "ra8_sdmmc_spi", .module = fs_sdmmc_mod },
            .{ .name = "fw_fs", .module = fs_fw_fs_mod },
        },
    });
    addFreestandingCheck(b, "ra8_sdfont", fs_target, fs_root_mod);
}

fn addFreestandingCheck(
    b: *std.Build,
    name: []const u8,
    fs_target: std.Build.ResolvedTarget,
    target_mod: *std.Build.Module,
) void {
    const wf = b.addWriteFiles();
    const probe_src = wf.add("freestanding_probe.zig",
        \\const target_lib = @import("target_lib");
        \\
        \\fn isRuntimeType(comptime T: type) bool {
        \\    return switch (@typeInfo(T)) {
        \\        .type, .comptime_int, .comptime_float, .enum_literal, .undefined, .null => false,
        \\        else => true,
        \\    };
        \\}
        \\
        \\fn isRuntimeFn(comptime fn_info: @TypeOf(@typeInfo(fn () void).@"fn")) bool {
        \\    if (fn_info.is_generic) return false;
        \\    if (fn_info.attrs.@"callconv" == .@"inline") return false;
        \\    const ret = fn_info.return_type orelse return false;
        \\    if (!isRuntimeType(ret)) return false;
        \\    inline for (fn_info.param_types) |maybe_pt| {
        \\        const pt = maybe_pt orelse return false;
        \\        if (!isRuntimeType(pt)) return false;
        \\    }
        \\    return true;
        \\}
        \\
        \\fn refContainer(comptime T: type, comptime depth: usize) usize {
        \\    if (depth == 0) return 0;
        \\    const decls = switch (@typeInfo(T)) {
        \\        .@"struct" => |s| s.decl_names,
        \\        .@"union" => |u| u.decl_names,
        \\        .@"enum" => |e| e.decl_names,
        \\        .@"opaque" => |o| o.decl_names,
        \\        else => return 0,
        \\    };
        \\    var acc: usize = 0;
        \\    inline for (decls) |decl_name| {
        \\        const val = @field(T, decl_name);
        \\        const V = @TypeOf(val);
        \\        if (V == type) {
        \\            acc +%= refContainer(val, depth - 1);
        \\        } else {
        \\            switch (@typeInfo(V)) {
        \\                .@"fn" => |fn_info| {
        \\                    if (comptime isRuntimeFn(fn_info)) {
        \\                        acc ^= @intFromPtr(&@field(T, decl_name));
        \\                    }
        \\                },
        \\                else => {
        \\                    _ = &@field(T, decl_name);
        \\                },
        \\            }
        \\        }
        \\    }
        \\    return acc;
        \\}
        \\
        \\export fn _freestanding_probe() callconv(.c) usize {
        \\    @setEvalBranchQuota(500_000);
        \\    return refContainer(target_lib, 4);
        \\}
        \\
    );
    const probe_mod = b.createModule(.{
        .root_source_file = probe_src,
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
        .imports = &.{.{ .name = "target_lib", .module = target_mod }},
    });
    const obj = b.addObject(.{
        .name = b.fmt("{s}_freestanding_check", .{name}),
        .root_module = probe_mod,
    });
    obj.bundle_compiler_rt = false;
    _ = obj.getEmittedBin();
    const fs_step = b.step("freestanding-check", b.fmt("Verify {s} freestanding Cortex-M85 compilation", .{name}));
    fs_step.dependOn(&obj.step);
}
