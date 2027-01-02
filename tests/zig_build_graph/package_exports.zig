//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Contract tests for root `ra8_firmware` package exports, workspace
//! registration completeness, and consumer HAL option scoping.

const std = @import("std");
const graph = @import("build_graph");
const ws = graph.workspace;

fn hasExport(name: []const u8) bool {
    for (graph.exported_modules) |spec| {
        if (std.mem.eql(u8, spec.name, name)) return true;
    }
    return false;
}

fn hasWorkspacePkg(name: []const u8) bool {
    for (ws.package_names) |pkg| {
        if (std.mem.eql(u8, pkg, name)) return true;
    }
    return false;
}

test "exported_modules has no duplicate names and every pkg is registered" {
    for (graph.exported_modules, 0..) |spec, i| {
        try std.testing.expect(hasWorkspacePkg(spec.pkg));
        for (graph.exported_modules[i + 1 ..]) |other| {
            try std.testing.expect(!std.mem.eql(u8, spec.name, other.name));
        }
    }
}

test "workspace registries have no duplicate package names and include all 17 added libs" {
    const required_new_pkgs = [_][]const u8{
        "fw_os",
        "fw_os_audio",
        "fw_os_diagnostics",
        "fw_os_security",
        "fw_os_sync",
        "fw_drv_audio",
        "fw_drv_camera",
        "fw_drv_comms",
        "fw_drv_display",
        "fw_drv_power",
        "fw_drv_rtc",
        "fw_drv_sensors",
        "fw_diag",
        "fw_log",
        "fw_board_rp2350",
        "ra8_board_fpb_ra4t1",
        "ra8_board_fpb_ra8e1",
    };
    for (required_new_pkgs) |pkg| {
        try std.testing.expect(hasWorkspacePkg(pkg));
    }

    var seen = std.StringHashMap(void).init(std.testing.allocator);
    defer seen.deinit();
    for (ws.package_names) |pkg| {
        const gop = try seen.getOrPut(pkg);
        try std.testing.expect(!gop.found_existing);
    }
}

test "all required consumer modules are exported by build.zig" {
    const required_exports = [_][]const u8{
        "ra8_hal",
        "ra8_hal_options",
        "ra8_regs",
        "ra8_target_model",
        "ra8_mpu",
        "fw_rpc",
        "fw_core",
        "fw_arch_armv8m",
        "fw_wdt_supervisor",
        "ra8_board_ek_ra8d2",
        "ra8_board_ra8p1",
        "ra8_board_fpb_ra8e1",
        "ra8_board_fpb_ra4t1",
        "fw_c6link",
        "ra8_c6proto",
        "ra8_ble_host",
        "ra8_tcpip",
        "fw_wifi",
        "fw_tls",
        "fw_crypto",
        "fw_ota",
        "fw_update",
        "ra8_dfu",
        "ra8_rot",
        "ra8_display_pal",
        "ra8_ext_ic",
        "ra8_io",
        "ra8_usb_core",
        "ra8_wear_level",
        "fw_fs",
        "fw_audio",
        "fw_app",
        "fw_ttf",
        "fw_gfx",
        "fw_ui",
        "fw_widget",
        "panel_paint",
        "fw_widget_host",
        "fw_fonts",
        "fw_deflate",
        "fw_jpeg",
        "fw_webp",
        "fw_imgdec",
        "fw_npu",
        "fw_os",
        "fw_os_audio",
        "fw_os_diagnostics",
        "fw_os_security",
        "fw_os_sync",
        "fw_drv_audio",
        "fw_drv_camera",
        "fw_drv_comms",
        "fw_drv_display",
        "fw_drv_ext",
        "fw_drv_power",
        "fw_drv_rtc",
        "fw_drv_sensors",
        "fw_diag",
        "fw_log",
    };
    for (required_exports) |name| {
        try std.testing.expect(hasExport(name));
    }
}

test "defaultOffTarget is false for freestanding MCU targets and true for hosts" {
    const m85_query: std.Target.Query = .{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    };
    const m33_query: std.Target.Query = .{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m33 },
    };
    const linux_query: std.Target.Query = .{
        .cpu_arch = .x86_64,
        .os_tag = .linux,
        .abi = .gnu,
    };
    const m85: std.Build.ResolvedTarget = .{ .query = m85_query, .result = try std.zig.system.resolveTargetQuery(std.testing.io, m85_query) };
    const m33: std.Build.ResolvedTarget = .{ .query = m33_query, .result = try std.zig.system.resolveTargetQuery(std.testing.io, m33_query) };
    const linux: std.Build.ResolvedTarget = .{ .query = linux_query, .result = try std.zig.system.resolveTargetQuery(std.testing.io, linux_query) };

    try std.testing.expect(!graph.defaultOffTarget(m85));
    try std.testing.expect(!graph.defaultOffTarget(m33));
    try std.testing.expect(graph.defaultOffTarget(linux));
}

test "scopedOpts forwards HAL options only to HAL-dependent packages" {
    const full: ws.Options = .{
        .off_target = false,
        .periph_ns_alias = true,
        .ofs1 = "0xFFFFFFF0",
        .ofs1_sec = "0xFFFFFFF1",
        .dlm_lockdown_opt_in = true,
    };

    for ([_][]const u8{ "ra8_hal", "ra8_mpu", "ra8_board_fpb_ra8e1", "ra8_board_fpb_ra4t1", "ra8_c6proto", "ra8_ble_host", "ra8_tcpip", "ra8_dfu", "ra8_rot", "ra8_io", "ra8_display_pal" }) |pkg| {
        const s = ws.scopedOpts(pkg, full);
        try std.testing.expectEqual(@as(?bool, false), s.off_target);
        try std.testing.expectEqual(@as(?bool, true), s.periph_ns_alias);
        try std.testing.expectEqualStrings("0xFFFFFFF0", s.ofs1.?);
        try std.testing.expectEqualStrings("0xFFFFFFF1", s.ofs1_sec.?);
        try std.testing.expectEqual(@as(?bool, true), s.dlm_lockdown_opt_in);
    }

    for ([_][]const u8{ "fw_tls", "fw_crypto" }) |pkg| {
        const s = ws.scopedOpts(pkg, full);
        try std.testing.expectEqual(@as(?bool, false), s.off_target);
        try std.testing.expectEqual(@as(?bool, null), s.periph_ns_alias);
        try std.testing.expectEqual(@as(?[]const u8, null), s.ofs1);
        try std.testing.expectEqual(@as(?bool, null), s.dlm_lockdown_opt_in);
    }

    for ([_][]const u8{ "fw_core", "fw_os", "fw_drv_audio", "fw_c6link", "fw_ota" }) |pkg| {
        const s = ws.scopedOpts(pkg, full);
        try std.testing.expectEqual(@as(?bool, null), s.off_target);
        try std.testing.expectEqual(@as(?bool, null), s.periph_ns_alias);
        try std.testing.expectEqual(@as(?[]const u8, null), s.ofs1);
        try std.testing.expectEqual(@as(?bool, null), s.dlm_lockdown_opt_in);
    }
}
