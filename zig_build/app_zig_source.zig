//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compile a first-party `.zig` source listed in an app's `app_sources`,
//! `extra_sources`, or `NsImage.zig_sources` using `translate-c` over the
//! target's exact `-I`, `-isystem`, and `-D` view.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const cross_image_zig = @import("cross_image_zig.zig");
const middleware = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");

fn hasDefine(defines: []const []const u8, name: []const u8) bool {
    for (defines) |flag| {
        if (middleware.splitDefine(flag)) |d| {
            if (std.mem.eql(u8, d.name, name)) return true;
        }
    }
    return false;
}

fn addPureZigImports(
    b: *std.Build,
    module: *std.Build.Module,
    source: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    defines: []const []const u8,
) void {
    const root = @import("root");
    if (!comptime @hasDecl(root, "dependencies")) return;
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };

    if (std.mem.endsWith(u8, source, "lx_fs_backend.zig")) {
        module.addImport("fw_core", workspace.dependency(b, "fw_core", dep_args).module("fw_core"));
        module.addImport("fw_fs", workspace.dependency(b, "fw_fs", dep_args).module("fw_fs"));
        return;
    }
    if (std.mem.endsWith(u8, source, "ux_dcd_ra8_usb.zig")) {
        module.addImport("fw_core", workspace.dependency(b, "fw_core", dep_args).module("fw_core"));
        module.addImport("ra8_hal", workspace.dependency(b, "ra8_hal", dep_args).module("ra8_hal"));
        module.addImport("ra8_regs", workspace.dependency(b, "ra8_hal", dep_args).module("ra8_regs"));
        module.addImport("ra8_usb_pal", workspace.dependency(b, "ra8_usb_pal", dep_args).module("ra8_usb_pal"));
        module.addImport("usb_types", workspace.dependency(b, "ra8_usb_core", dep_args).module("usb_types"));
        const opts = b.addOptions();
        opts.addOption(bool, "polled_only", hasDefine(defines, "RA8_USB_POLLED_ONLY"));
        opts.addOption(bool, "ns_alias", hasDefine(defines, "RA8_PERIPH_NS_ALIAS"));
        opts.addOption(bool, "log_info", hasDefine(defines, "RA8_LOG_INFO"));
        module.addImport("usb_dcd_options", opts.createModule());
        return;
    }
    if (std.mem.endsWith(u8, source, "ux_device_class_storage_inquiry.zig")) {
        module.addImport("usb_types", workspace.dependency(b, "ra8_usb_core", dep_args).module("usb_types"));
        return;
    }
    if (std.mem.startsWith(u8, source, "libs/net/ra8_tcpip/src/")) {
        const tcpip_dep = workspace.dependency(b, "ra8_tcpip", dep_args);
        module.addImport("fw_core", workspace.dependency(b, "fw_core", dep_args).module("fw_core"));
        module.addImport("fw_wifi", workspace.dependency(b, "fw_wifi", dep_args).module("fw_wifi"));
        module.addImport("fw_c6link", workspace.dependency(b, "fw_c6link", dep_args).module("fw_c6link"));
        module.addImport("ra8_hal", workspace.dependency(b, "ra8_hal", dep_args).module("ra8_hal"));
        module.addImport("ra8_io", workspace.dependency(b, "ra8_io", dep_args).module("ra8_io"));
        module.addImport("ra8_net_pal", workspace.dependency(b, "ra8_net_pal", dep_args).module("ra8_net_pal"));
        module.addImport("net_types", tcpip_dep.module("net_types"));
        module.addImport("nx_ether_common", tcpip_dep.module("nx_ether_common"));
        return;
    }
    if (std.mem.startsWith(u8, source, "examples/") or std.mem.startsWith(u8, source, "apps/")) {
        const board_dir: []const u8 = if (std.mem.indexOf(u8, source, "ra8p1") != null)
            "libs/boards/ra8_board_ra8p1"
        else
            "libs/boards/ra8_board_ek_ra8d2";
        cross_image_zig.addFirmwareImports(b, module, board_dir, &.{}, &.{}, &.{}, target, optimize);
    }
}

/// Compile one `.zig` file inside an ARM cross image's own preprocessor view.
pub fn build(
    b: *std.Build,
    app_name: []const u8,
    source: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    gcc_path: []const u8,
    include_dirs: []const []const u8,
    middleware_system_dirs: []const []const u8,
    local_system_dirs: []const []const u8,
    defines: []const []const u8,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = pkg_path.lazy(b, source),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .single_threaded = true,
    });
    addPureZigImports(b, module, source, target, optimize, defines);
    _ = .{ gcc_path, include_dirs, middleware_system_dirs, local_system_dirs };
    const obj = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app_name, std.fs.path.stem(source) }),
        .root_module = module,
    });
    obj.bundle_compiler_rt = false;
    obj.link_function_sections = true;
    obj.link_data_sections = true;
    return obj.getEmittedBin();
}
