//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_os`: standalone pure-Zig OS library (App interface,
//! AppManager, E-Ink Compositor, ServiceBus, System Services, and Os runtime).
//! Zero external dependencies; target-agnostic module export with consumer
//! guard so external repositories (e.g. `bsikar/ra8-ereader`) can import
//! `fw_os` cleanly via `build.zig.zon`.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const module = b.addModule("fw_os", .{
        .root_source_file = b.path("src/fw_os.zig"),
    });

    // Consumer guard: when imported as a ZON dependency, stop after exporting `fw_os`.
    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run Zig fw_os unit and integration tests");

    const unit_module = b.createModule(.{
        .root_source_file = b.path("src/fw_os.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_module })).step);

    const roots = [_][]const u8{
        "tests/app_lifecycle_test.zig",
        "tests/compositor_test.zig",
        "tests/service_bus_test.zig",
        "tests/settings_test.zig",
        "tests/os_integration_test.zig",
        "tests/ui_primitives_test.zig",
        "tests/ui_layout_test.zig",
        "tests/state_store_test.zig",
        "tests/power_policy_test.zig",
        "tests/fwapp_test.zig",
        "tests/crash_recovery_test.zig",
        "tests/typography_test.zig",
        "tests/ipc_transport_test.zig",
        "tests/ota_manager_test.zig",
        "tests/fs_service_test.zig",
        "tests/scheduler_test.zig",
        "tests/input_buttons_test.zig",
        "tests/status_bar_test.zig",
        "tests/overlay_ctrl_test.zig",
        "tests/locale_test.zig",
    };
    for (roots) |root| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
        });
        test_module.addImport("fw_os", module);
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    // Freestanding Cortex-M85 compile check (`zig build check-m85` / `freestanding-check`).
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_module = b.createModule(.{
        .root_source_file = b.path("src/fw_os.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
    });
    const m85_obj = b.addObject(.{
        .name = "fw_os_m85_check",
        .root_module = m85_module,
    });
    const check_m85_step = b.step("check-m85", "Verify freestanding Cortex-M85 compilation");
    check_m85_step.dependOn(&m85_obj.step);

    const freestanding_step = b.step("freestanding-check", "Verify freestanding Cortex-M85 compilation");
    freestanding_step.dependOn(&m85_obj.step);
}
