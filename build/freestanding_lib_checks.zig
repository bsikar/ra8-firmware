//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-lazy `thumb-freestanding-eabihf` Cortex-M85 compile verification for
//! every workspace library under `libs/`. Each library is compiled into an
//! ARMv8.1-M object via a probe that walks public declarations and takes the
//! address of every non-generic function so Zig performs full semantic
//! analysis and Thumb-2 codegen (unlike `std.testing.refAllDecls`, which is a
//! no-op outside `zig test`).

const std = @import("std");
const workspace = @import("workspace/all.zig");

pub const step_description = "Compile-check all workspace libs/* packages for thumb-freestanding Cortex-M85";

pub const CheckSpec = struct {
    pkg: []const u8,
    mod: ?[]const u8 = null,
};

pub const checks = [_]CheckSpec{
    // Core
    .{ .pkg = "fw_arch_armv8m" },
    .{ .pkg = "fw_box" },
    .{ .pkg = "fw_cache_store" },
    .{ .pkg = "fw_core" },
    .{ .pkg = "fw_diag" },
    .{ .pkg = "fw_fault_record", .mod = "fault_record" },
    .{ .pkg = "fw_fs" },
    .{ .pkg = "fw_ftl" },
    .{ .pkg = "fw_log" },
    .{ .pkg = "fw_mem" },
    .{ .pkg = "fw_npu" },
    .{ .pkg = "fw_xml" },
    .{ .pkg = "if", .mod = "fw_if" },
    .{ .pkg = "ra8_io" },
    .{ .pkg = "ra8_posix" },
    // HAL
    .{ .pkg = "if_ra8_cgc" },
    .{ .pkg = "if_ra8_gpt" },
    .{ .pkg = "if_ra8_vfs" },
    .{ .pkg = "ra8_hal" },
    .{ .pkg = "ra8_mpu" },
    // Boards
    .{ .pkg = "fw_board_rp2350" },
    .{ .pkg = "ra8_board_ek_ra8d2" },
    .{ .pkg = "ra8_board_fpb_ra4t1" },
    .{ .pkg = "ra8_board_fpb_ra8e1" },
    .{ .pkg = "ra8_board_ra8p1" },
    // Drivers
    .{ .pkg = "fw_audio" },
    .{ .pkg = "fw_batt" },
    .{ .pkg = "fw_camera" },
    .{ .pkg = "fw_camera_io" },
    .{ .pkg = "fw_drv_audio" },
    .{ .pkg = "fw_drv_camera" },
    .{ .pkg = "fw_drv_comms" },
    .{ .pkg = "fw_drv_display" },
    .{ .pkg = "fw_drv_ext" },
    .{ .pkg = "fw_drv_power" },
    .{ .pkg = "fw_drv_rtc" },
    .{ .pkg = "fw_drv_sensors" },
    .{ .pkg = "fw_epd_cal" },
    .{ .pkg = "fw_lsm6dso" },
    .{ .pkg = "fw_ov5640" },
    .{ .pkg = "fw_power_profile" },
    .{ .pkg = "fw_touch_cal" },
    .{ .pkg = "ra8_devcfg" },
    .{ .pkg = "ra8_display_pal" },
    .{ .pkg = "ra8_ext_ic" },
    .{ .pkg = "ra8_sdfont" },
    .{ .pkg = "ra8_sdmmc_spi" },
    .{ .pkg = "ra8_usb_core" },
    .{ .pkg = "ra8_usb_pal" },
    .{ .pkg = "ra8_wear_level" },
    // Net
    .{ .pkg = "fw_c6link" },
    .{ .pkg = "fw_modem_at" },
    .{ .pkg = "fw_net_policy" },
    .{ .pkg = "fw_wifi" },
    .{ .pkg = "ra8_ble_host" },
    .{ .pkg = "ra8_c6proto" },
    .{ .pkg = "ra8_net_pal" },
    .{ .pkg = "ra8_tcpip" },
    // OS & UI
    .{ .pkg = "fw_app" },
    .{ .pkg = "fw_fonts" },
    .{ .pkg = "fw_gfx" },
    .{ .pkg = "fw_keyboard" },
    .{ .pkg = "fw_os" },
    .{ .pkg = "fw_os_audio" },
    .{ .pkg = "fw_os_diagnostics" },
    .{ .pkg = "fw_os_security" },
    .{ .pkg = "fw_os_sync" },
    .{ .pkg = "fw_ota" },
    .{ .pkg = "fw_rpc_rtos" },
    .{ .pkg = "fw_rtos" },
    .{ .pkg = "fw_ui" },
    .{ .pkg = "fw_update" },
    .{ .pkg = "fw_wdt_supervisor" },
    .{ .pkg = "fw_widget" },
    // Codecs
    .{ .pkg = "fw_compress" },
    .{ .pkg = "fw_deflate" },
    .{ .pkg = "fw_imgdec" },
    .{ .pkg = "fw_jpeg" },
    .{ .pkg = "fw_layout" },
    .{ .pkg = "fw_ttf" },
    .{ .pkg = "fw_unarch" },
    .{ .pkg = "fw_webp" },
    .{ .pkg = "fw_xz" },
    // Security
    .{ .pkg = "fw_crypto" },
    .{ .pkg = "fw_secure_app" },
    .{ .pkg = "fw_tls" },
    .{ .pkg = "ra8_dfu" },
    .{ .pkg = "ra8_dfu_device" },
    .{ .pkg = "ra8_nsc" },
    .{ .pkg = "ra8_rot" },
    .{ .pkg = "ra8_rot_launch" },
    .{ .pkg = "ra8_tz_secure_boot" },
};

pub fn isCovered(pkg_name: []const u8) bool {
    for (checks) |spec| {
        if (std.mem.eql(u8, spec.pkg, pkg_name)) return true;
    }
    return false;
}

pub const probe_source =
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
    \\    const test_only_guards = [_][]const u8{
    \\        "alloc_state_reset",
    \\        "fat_cache_reset",
    \\        "setTestLogErrorHook",
    \\        "setTestSwEncodeHook",
    \\        "testOnlyTeardown",
    \\        "testRecord",
    \\        "testResetModule",
    \\        "testResetState",
    \\        "testState",
    \\        "testUsbEventHandler",
    \\        "testWipe",
    \\    };
    \\    inline for (decls) |decl_name| {
    \\        const skip = comptime blk: {
    \\            for (test_only_guards) |guard| {
    \\                if (guard.len == decl_name.len) {
    \\                    var eq = true;
    \\                    for (guard, decl_name) |a, b| {
    \\                        if (a != b) {
    \\                            eq = false;
    \\                            break;
    \\                        }
    \\                    }
    \\                    if (eq) break :blk true;
    \\                }
    \\            }
    \\            break :blk false;
    \\        };
    \\        if (skip) continue;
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
    \\export fn _ra8_freestanding_lib_probe() callconv(.c) usize {
    \\    @setEvalBranchQuota(500_000);
    \\    return refContainer(target_lib, 4);
    \\}
    \\
;

pub fn cortexM85Target(b: *std.Build) std.Build.ResolvedTarget {
    return b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });
}

pub fn wire(b: *std.Build, step: *std.Build.Step) void {
    const fs_target = cortexM85Target(b);
    const fs_opts: workspace.Options = .{
        .target = fs_target,
        .optimize = .ReleaseSmall,
        .off_target = false,
    };
    const wf = b.addWriteFiles();
    const probe_file = wf.add("freestanding_lib_probe.zig", probe_source);

    for (checks) |spec| {
        const dep = workspace.dependency(b, spec.pkg, workspace.scopedOpts(spec.pkg, fs_opts));
        const target_mod = dep.module(spec.mod orelse spec.pkg);
        const probe_mod = b.createModule(.{
            .root_source_file = probe_file,
            .target = fs_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
            .imports = &.{.{ .name = "target_lib", .module = target_mod }},
        });
        const obj = b.addObject(.{
            .name = b.fmt("fs_check_{s}", .{spec.pkg}),
            .root_module = probe_mod,
        });
        obj.bundle_compiler_rt = false;
        _ = obj.getEmittedBin();
        step.dependOn(&obj.step);
    }
}
