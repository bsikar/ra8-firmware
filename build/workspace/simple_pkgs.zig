//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Declarative workspace registry for single-module packages
//! and external leaf adapters (`fw_rpc`, `ra8_target_model`).

const std = @import("std");
const ws = @import("workspace.zig");

const DepImport = struct {
    dep: []const u8,
    mod: []const u8,
    as: ?[]const u8 = null,
};

const ExtraMod = struct {
    name: []const u8,
    src: []const u8,
    target_bound: bool = true,
    wire_into_mod: bool = false,
};

const SimpleSpec = struct {
    name: []const u8,
    root: []const u8,
    mod_name: ?[]const u8 = null,
    mod_src: []const u8,
    mod_target_bound: bool = false,
    mod_deps: []const DepImport = &.{},
    extra_mod: ?ExtraMod = null,
    free_unwind_none: bool = false,
    off_target_opt: bool = false,
    insecure_stub_opt: bool = false,
    freestanding_check: bool = false,
};

const simple_table = [_]SimpleSpec{
    // Core
    .{
        .name = "fw_mem",
        .root = "libs/core/fw_mem",
        .mod_src = "src/fw_mem.zig",
        .mod_target_bound = true,
    },
    .{
        .name = "fw_xml",
        .root = "libs/core/fw_xml",
        .mod_src = "src/xml.zig",
        .mod_target_bound = true,
        .mod_deps = &.{.{ .dep = "fw_core", .mod = "fw_core" }},
    },
    .{
        .name = "fw_box",
        .root = "libs/core/fw_box",
        .mod_src = "src/fw_box.zig",
        .extra_mod = .{
            .name = "core",
            .src = "src/internal/root.zig",
            .wire_into_mod = true,
        },
    },
    .{
        .name = "fw_rpc_rtos",
        .root = "libs/os/fw_rpc_rtos",
        .mod_src = "src/fw_rpc_rtos.zig",
        .mod_deps = &.{.{ .dep = "fw_rpc", .mod = "fw_rpc" }},
    },
    .{
        .name = "if",
        .root = "libs/core/if",
        .mod_name = "fw_if",
        .mod_src = "src/facade.zig",
        .extra_mod = .{
            .name = "fw_if_api",
            .src = "src/fw_if_api.zig",
            .target_bound = false,
            .wire_into_mod = true,
        },
    },
    .{
        .name = "if_ra8_vfs",
        .root = "libs/hal/if_ra8_vfs",
        .mod_src = "src/fw_if_fs_ra8_vfs.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "if", .mod = "fw_if_api" },
            .{ .dep = "fw_fs", .mod = "fw_fs" },
            .{ .dep = "ra8_io", .mod = "ra8_io" },
        },
    },
    // Firmware / OS / Security / Drivers / Net
    .{
        .name = "fw_batt",
        .root = "libs/drivers/fw_batt",
        .mod_src = "src/fw_batt.zig",
        .mod_target_bound = true,
        .mod_deps = &.{.{ .dep = "fw_core", .mod = "fw_core" }},
    },
    .{
        .name = "fw_cache_store",
        .root = "libs/core/fw_cache_store",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "ra8_wear_level", .mod = "ra8_wear_level_nor", .as = "fw_wl_nor" },
        },
    },
    .{
        .name = "fw_crypto",
        .root = "libs/security/fw_crypto",
        .mod_src = "src/fw_crypto.zig",
        .mod_target_bound = true,
        .mod_deps = &.{.{ .dep = "fw_tls", .mod = "fw_tls" }},
        .off_target_opt = true,
    },
    .{
        .name = "fw_fs",
        .root = "libs/core/fw_fs",
        .mod_src = "src/fw_fs.zig",
        .free_unwind_none = true,
    },
    .{
        .name = "fw_ftl",
        .root = "libs/core/fw_ftl",
        .mod_src = "src/fw_ftl.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "if", .mod = "fw_if" },
        },
    },
    .{
        .name = "fw_lsm6dso",
        .root = "libs/drivers/fw_lsm6dso",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "if", .mod = "fw_if" },
        },
    },
    .{
        .name = "fw_ov5640",
        .root = "libs/drivers/fw_ov5640",
        .mod_src = "src/fw_ov5640.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "if", .mod = "fw_if" },
        },
    },
    .{
        .name = "fw_power_profile",
        .root = "libs/drivers/fw_power_profile",
        .mod_src = "src/fw_power_profile.zig",
        .mod_target_bound = true,
        .mod_deps = &.{.{ .dep = "fw_core", .mod = "fw_core" }},
    },
    .{
        .name = "fw_secure_app",
        .root = "libs/security/fw_secure_app",
        .mod_src = "src/fw_secure_app.zig",
        .mod_target_bound = true,
        .off_target_opt = true,
        .insecure_stub_opt = true,
    },
    .{
        .name = "fw_touch_cal",
        .root = "libs/drivers/fw_touch_cal",
        .mod_src = "src/fw_touch_cal.zig",
        .mod_target_bound = true,
    },
    .{
        .name = "fw_wdt_supervisor",
        .root = "libs/os/fw_wdt_supervisor",
        .mod_src = "src/fw_wdt_supervisor.zig",
        .mod_target_bound = true,
    },
    // Media / UI / Codecs / Host
    .{
        .name = "fw_audio",
        .root = "libs/drivers/fw_audio",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .mod_deps = &.{.{ .dep = "fw_core", .mod = "fw_core" }},
        .extra_mod = .{ .name = "audio_abi_types", .src = "src/abi_types.zig", .target_bound = false, .wire_into_mod = true },
    },
    .{
        .name = "fw_camera_io",
        .root = "libs/drivers/fw_camera_io",
        .mod_src = "src/fw_camera_io.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_camera", .mod = "fw_camera" },
            .{ .dep = "if", .mod = "fw_if" },
        },
    },
    .{
        .name = "fw_fonts",
        .root = "libs/os/fw_fonts",
        .mod_src = "src/fonts.zig",
        .extra_mod = .{ .name = "literata_latin1", .src = "literata_latin1.zig", .target_bound = false },
    },
    .{
        .name = "fw_gfx",
        .root = "libs/os/fw_gfx",
        .mod_src = "src/fw_gfx.zig",
    },
    .{
        .name = "fw_layout",
        .root = "libs/codecs/fw_layout",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .freestanding_check = true,
    },
    .{
        .name = "fw_ui",
        .root = "libs/os/fw_ui",
        .mod_src = "src/fw_ui.zig",
        .extra_mod = .{
            .name = "core",
            .src = "src/internal/root.zig",
            .wire_into_mod = true,
        },
    },
    .{
        .name = "fw_net_policy",
        .root = "libs/net/fw_net_policy",
        .mod_src = "src/urlguard.zig",
        .mod_target_bound = true,
    },
    // Core logging & diagnostics
    .{
        .name = "fw_log",
        .root = "libs/core/fw_log",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
    },
    .{
        .name = "fw_diag",
        .root = "libs/core/fw_diag",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .mod_deps = &.{.{ .dep = "fw_log", .mod = "fw_log" }},
    },
    // OS services
    .{
        .name = "fw_os",
        .root = "libs/os/fw_os",
        .mod_src = "src/fw_os.zig",
        .freestanding_check = true,
    },
    .{
        .name = "fw_os_diagnostics",
        .root = "libs/os/fw_os_diagnostics",
        .mod_src = "src/root.zig",
        .freestanding_check = true,
    },
    .{
        .name = "fw_os_security",
        .root = "libs/os/fw_os_security",
        .mod_src = "src/root.zig",
        .freestanding_check = true,
    },
    .{
        .name = "fw_os_sync",
        .root = "libs/os/fw_os_sync",
        .mod_src = "src/root.zig",
        .freestanding_check = true,
    },
    // External IC drivers
    .{
        .name = "fw_drv_audio",
        .root = "libs/drivers/fw_drv_audio",
        .mod_src = "src/root.zig",
        .mod_deps = &.{.{ .dep = "if", .mod = "fw_if" }},
        .freestanding_check = true,
    },
    .{
        .name = "fw_drv_camera",
        .root = "libs/drivers/fw_drv_camera",
        .mod_src = "src/root.zig",
        .mod_deps = &.{.{ .dep = "if", .mod = "fw_if" }},
        .freestanding_check = true,
    },
    .{
        .name = "fw_drv_comms",
        .root = "libs/drivers/fw_drv_comms",
        .mod_src = "src/root.zig",
        .mod_deps = &.{.{ .dep = "if", .mod = "fw_if" }},
        .freestanding_check = true,
    },
    .{
        .name = "fw_drv_display",
        .root = "libs/drivers/fw_drv_display",
        .mod_src = "src/root.zig",
        .mod_deps = &.{
            .{ .dep = "if", .mod = "fw_if" },
            .{ .dep = "fw_drv_sensors", .mod = "fw_drv_sensors" },
        },
        .freestanding_check = true,
    },
    .{
        .name = "fw_drv_ext",
        .root = "libs/drivers/fw_drv_ext",
        .mod_src = "src/root.zig",
        .freestanding_check = true,
    },
    .{
        .name = "fw_drv_power",
        .root = "libs/drivers/fw_drv_power",
        .mod_src = "src/root.zig",
        .mod_deps = &.{.{ .dep = "if", .mod = "fw_if" }},
        .freestanding_check = true,
    },
    .{
        .name = "fw_drv_rtc",
        .root = "libs/drivers/fw_drv_rtc",
        .mod_src = "src/root.zig",
        .mod_deps = &.{.{ .dep = "if", .mod = "fw_if" }},
        .freestanding_check = true,
    },
    .{
        .name = "fw_drv_sensors",
        .root = "libs/drivers/fw_drv_sensors",
        .mod_src = "src/root.zig",
        .mod_deps = &.{.{ .dep = "if", .mod = "fw_if" }},
        .freestanding_check = true,
    },
    // Boards
    .{
        .name = "fw_board_rp2350",
        .root = "libs/boards/fw_board_rp2350",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "if", .mod = "fw_if_api" },
            .{ .dep = "if", .mod = "fw_if" },
        },
    },
    // RA8 platform & example helpers
    .{
        .name = "ra8_mpu",
        .root = "libs/hal/ra8_mpu",
        .mod_src = "src/ra8_mpu.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "ra8_hal", .mod = "ra8_hal" },
        },
        .off_target_opt = true,
    },
    .{
        .name = "ra8_usb_pal",
        .root = "libs/drivers/ra8_usb_pal",
        .mod_src = "src/ra8_usb_pal.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "ra8_hal", .mod = "ra8_hal" },
        },
    },
    .{
        .name = "ra8_net_pal",
        .root = "libs/net/ra8_net_pal",
        .mod_src = "src/ra8_net_pal.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "ra8_hal", .mod = "ra8_hal" },
        },
        .off_target_opt = true,
    },
    .{
        .name = "ra8_sdmmc_spi",
        .root = "libs/drivers/ra8_sdmmc_spi",
        .mod_src = "src/ra8_sdmmc_spi.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "fw_core", .mod = "fw_core" },
            .{ .dep = "ra8_hal", .mod = "ra8_hal" },
        },
    },
    .{
        .name = "ra8_sdfont",
        .root = "libs/drivers/ra8_sdfont",
        .mod_src = "src/ra8_sdfont.zig",
        .mod_target_bound = true,
        .mod_deps = &.{
            .{ .dep = "ra8_hal", .mod = "ra8_hal" },
            .{ .dep = "ra8_sdmmc_spi", .mod = "ra8_sdmmc_spi" },
            .{ .dep = "fw_fs", .mod = "fw_fs" },
        },
    },
    .{
        .name = "ra8_net_provision",
        .root = "examples/ek_ra8d2/common/network_provision",
        .mod_name = "network_provision",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .free_unwind_none = true,
    },
    .{
        .name = "ra8_example_helpers",
        .root = "examples/ek_ra8d2/common/example_helpers",
        .mod_name = "example_helpers",
        .mod_src = "src/root.zig",
        .mod_target_bound = true,
        .mod_deps = &.{.{ .dep = "fw_box", .mod = "fw_box" }},
        .free_unwind_none = true,
    },
};

fn buildSimple(comptime s: SimpleSpec) ws.BuildFn {
    return struct {
        fn build(pb: *ws.PkgBuilder) void {
            const extra: ?*std.Build.Module = if (s.extra_mod) |em| pb.addModule(em.name, .{
                .root_source_file = pb.path(em.src),
                .target = if (em.target_bound) pb.target else null,
                .optimize = if (em.target_bound) pb.optimize else null,
            }) else null;

            const primary_mod = pb.addModule(s.mod_name orelse s.name, .{
                .root_source_file = pb.path(s.mod_src),
                .target = if (s.mod_target_bound) pb.target else null,
                .optimize = if (s.mod_target_bound) pb.optimize else null,
                .unwind_tables = if (s.free_unwind_none and pb.isFreestanding()) .none else null,
            });
            if (s.extra_mod) |em| {
                if (em.wire_into_mod) primary_mod.addImport(em.name, extra.?);
            }
            for (s.mod_deps) |d| {
                primary_mod.addImport(d.as orelse d.mod, pb.depMod(d.dep, d.mod));
            }
            if (s.off_target_opt or s.insecure_stub_opt) {
                const mod_opts = pb.b.addOptions();
                mod_opts.addOption([]const u8, "pkg_id", s.name);
                if (s.off_target_opt) {
                    mod_opts.addOption(bool, "off_target", pb.opts.off_target orelse !pb.isFreestanding());
                    mod_opts.addOption(bool, "use_fake_bus", false);
                }
                if (s.insecure_stub_opt) {
                    mod_opts.addOption(bool, "insecure_stub_crypto", pb.opts.insecure_stub_crypto orelse false);
                }
                primary_mod.addOptions("build_config", mod_opts);
            }

            if (s.freestanding_check) {
                pb.addPkgCmdStep("freestanding-check", "freestanding-check");
            }
        }
    }.build;
}

fn buildFwRpc(pb: *ws.PkgBuilder) void {
    const dep = pb.b.dependency("fw_rpc", .{});
    pb.exportModule("fw_rpc", dep.module("fw_rpc"));
    _ = pb.addStep("test", "fw_rpc unit tests run in bsikar/fw-rpc");
}

fn buildRa8TargetModel(pb: *ws.PkgBuilder) void {
    const dep = pb.b.dependency("ra8_target_model", .{});
    pb.exportModule("ra8_target_model", dep.module("ra8_target_model"));
    _ = pb.addStep("test", "ra8_target_model unit tests run in bsikar/ra8-target-model");
}

const simple_specs: [simple_table.len]ws.Spec = blk: {
    var out: [simple_table.len]ws.Spec = undefined;
    for (simple_table, 0..) |s, i| {
        out[i] = .{ .name = s.name, .root = s.root, .build_fn = buildSimple(s) };
    }
    break :blk out;
};

pub const package_names: []const []const u8 = blk: {
    var out: [simple_table.len + 2][]const u8 = undefined;
    for (simple_table, 0..) |s, i| out[i] = s.name;
    out[simple_table.len] = "fw_rpc";
    out[simple_table.len + 1] = "ra8_target_model";
    const final = out;
    break :blk &final;
};

pub const specs: []const ws.Spec = &simple_specs ++ &[_]ws.Spec{
    .{ .name = "fw_rpc", .root = "", .build_fn = buildFwRpc },
    .{ .name = "ra8_target_model", .root = "", .build_fn = buildRa8TargetModel },
};
