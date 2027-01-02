//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_rpc_rtos`. Like `fw_rpc` it is a Zig module and
//! nothing else: it exports no symbol, so there is no archive to install.
//! A consumer adds the `fw_rpc_rtos` module to its own root.
//!
//! The tests run on the host against fake `fw_rtos` queue entry points. The real
//! ones are named in `src/kernel.zig` and resolve only in an image that
//! links the `fw_rtos` kernel.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const rpc = b.dependency("fw_rpc", .{});
    const module = b.addModule("fw_rpc_rtos", .{
        .root_source_file = b.path("src/fw_rpc_rtos.zig"),
    });
    module.addImport("fw_rpc", rpc.module("fw_rpc"));

    const test_step = b.step("test", "Run Zig fw_rpc_rtos tests");

    const roots = [_][]const u8{
        "src/queue.zig",
        "src/module.zig",
        "src/fw_rpc_rtos.zig",
    };
    for (roots) |root| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("fw_rpc", rpc.module("fw_rpc"));
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
    const fs_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });
    const fs_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_rpc_rtos.zig"),
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "fw_rpc", .module = rpc.module("fw_rpc") }},
    });
    addFreestandingCheck(b, "fw_rpc_rtos", fs_target, fs_mod);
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
