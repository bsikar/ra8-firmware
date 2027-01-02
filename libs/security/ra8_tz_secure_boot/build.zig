//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `ra8_tz_secure_boot`.
//!
//! Static archive and host tests for `ra8_tz_secure_boot`. The root
//! (`src/tz_secure_boot.zig`) provides the TrustZone secure-boot API consumed
//! by both host tests and ARM cross builds.
//!
//! One build option, `enable-root-of-trust`, carries the C's
//! `RA8_ENABLE_ROOT_OF_TRUST` switch: whether the NS image must authenticate
//! before BLXNS. It defaults off, exactly as the C did.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const rot_mod = b.dependency("ra8_rot", .{ .target = target, .optimize = optimize }).module("ra8_rot");

    const regs_module = b.addModule("tz_regs", .{
        .root_source_file = b.path("src/internal/regs.zig"),
    });
    _ = b.addModule("ns_rot_header", .{
        .root_source_file = b.path("ns/ra8_ns_rot_header.zig"),
        .imports = &.{.{ .name = "tz_regs", .module = regs_module }},
    });

    const root_of_trust = b.option(
        bool,
        "enable-root-of-trust",
        "Require the NS image to authenticate before BLXNS (RA8_ENABLE_ROOT_OF_TRUST)",
    ) orelse false;

    // The installed archive reaches its registers by address on every build;
    // the host test suites back those addresses with the fake MMIO map. The
    // Zig unit tests below have no map, so they record into a capture.
    const host_capture = b.option(
        bool,
        "host-capture",
        "Record host register accesses instead of performing them",
    ) orelse false;

    const options = b.addOptions();
    options.addOption(bool, "root_of_trust", root_of_trust);
    options.addOption(bool, "host_capture", host_capture);

    const test_options = b.addOptions();
    test_options.addOption(bool, "root_of_trust", root_of_trust);
    test_options.addOption(bool, "host_capture", true);

    const tz_mod = b.addModule("ra8_tz_secure_boot", .{
        .imports = &.{
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "ra8_rot", .module = rot_mod },
        },
        .root_source_file = b.path("src/ra8_tz_secure_boot.zig"),
        .target = target,
        .optimize = optimize,
    });
    tz_mod.addOptions("build_options", options);

    const implementation_module = b.createModule(.{
        .imports = &.{.{ .name = "ra8_hal", .module = hal_mod }},
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    implementation_module.addOptions("build_options", test_options);

    const internal_tests = b.addTest(.{ .root_module = implementation_module });
    const run_internal_tests = b.addRunArtifact(internal_tests);

    const abi_module = b.createModule(.{
        .imports = &.{
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "ra8_rot", .module = rot_mod },
        },
        .root_source_file = b.path("src/tz_secure_boot.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_module.addOptions("build_options", test_options);

    const abi_tests = b.addTest(.{ .root_module = abi_module });
    const run_abi_tests = b.addRunArtifact(abi_tests);

    const test_step = b.step("test", "Run Zig ra8_tz_secure_boot tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    const fs_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });
    const fs_rot_mod = b.dependency("ra8_rot", .{ .target = fs_target, .optimize = .ReleaseSmall }).module("ra8_rot");
    const fs_hal_mod = fs_rot_mod.import_table.get("rot_api").?.import_table.get("ra8_hal").?;
    const fs_opts = b.addOptions();
    fs_opts.addOption(bool, "root_of_trust", false);
    fs_opts.addOption(bool, "host_capture", false);
    const fs_mod = b.createModule(.{
        .root_source_file = b.path("src/ra8_tz_secure_boot.zig"),
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "ra8_hal", .module = fs_hal_mod },
            .{ .name = "ra8_rot", .module = fs_rot_mod },
        },
    });
    fs_mod.addOptions("build_options", fs_opts);
    addFreestandingCheck(b, "ra8_tz_secure_boot", fs_target, fs_mod);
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
