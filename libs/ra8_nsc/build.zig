//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig NSC veneer package (`ra8_nsc`, `ra8_nsc_appimg`,
//! and `ra8_nsc_appimg_pubkey`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub const all_modules = [_][]const u8{
    "cgc",
    "comms",
    "drw",
    "dualcore",
    "eth",
    "io",
    "key_vault",
    "log",
    "lpm",
    "ota",
    "panel",
    "periph_init",
    "wdt",
    "xspi",
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const trust_zone = b.option(bool, "trust-zone", "Emit ARMv8.1-M CMSE SG veneers") orelse false;
    const app_uart_log = b.option(bool, "app-uart-log", "Mirror ra8_log onto SCI8 UART console") orelse false;
    const has_ek_ra8d2_panel = b.option(bool, "has-ek-ra8d2-panel", "Enable EK-RA8D2 board panel/touch backend") orelse true;
    const full_nsc_surface = b.option(bool, "full-nsc-surface", "Export all RA8 platform NSC veneers instead of minimal per-consumer veneers") orelse true;

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const board_mod = b.dependency("ra8_board_ek_ra8d2", .{ .target = target, .optimize = optimize }).module("ra8_board_ek_ra8d2");
    const net_pal_mod = b.dependency("ra8_net_pal", .{ .target = target, .optimize = optimize }).module("ra8_net_pal");
    const secure_app_mod = b.dependency("fw_secure_app", .{ .target = target, .optimize = optimize }).module("fw_secure_app");
    const wdt_sup_mod = b.dependency("fw_wdt_supervisor", .{ .target = target, .optimize = optimize }).module("fw_wdt_supervisor");
    const nsc_imports = &[_]std.Build.Module.Import{
        .{ .name = "fw_core", .module = core_mod },
        .{ .name = "ra8_hal", .module = hal_mod },
        .{ .name = "ra8_board_ek_ra8d2", .module = board_mod },
        .{ .name = "ra8_net_pal", .module = net_pal_mod },
        .{ .name = "fw_secure_app", .module = secure_app_mod },
        .{ .name = "fw_wdt_supervisor", .module = wdt_sup_mod },
    };
    const nsc_opts = b.addOptions();
    nsc_opts.addOption(bool, "trust_zone", trust_zone);
    nsc_opts.addOption(bool, "app_uart_log", app_uart_log);
    nsc_opts.addOption(bool, "has_ek_ra8d2_panel", has_ek_ra8d2_panel);
    nsc_opts.addOption(bool, "full_nsc_surface", full_nsc_surface);
    nsc_opts.addOption([]const []const u8, "modules", &all_modules);

    const nsc_module = b.createModule(.{
        .imports = nsc_imports,
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = if (target.result.os.tag == .freestanding) null else true,
        .unwind_tables = if (target.result.os.tag == .freestanding) .none else null,
    });
    nsc_module.addOptions("nsc_options", nsc_opts);

    const nsc_library = b.addLibrary(.{
        .name = "ra8_nsc",
        .linkage = .static,
        .root_module = nsc_module,
    });
    nsc_library.bundle_compiler_rt = target.result.os.tag != .freestanding;
    nsc_library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(nsc_library);

    _ = b.addModule("ra8_nsc_appimg_pubkey", .{
        .root_source_file = b.path("src/ra8_nsc_appimg_pubkey.zig"),
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_nsc_appimg_verify.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const library = b.addLibrary(.{
        .name = "ra8_nsc_appimg",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const pubkey_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_nsc_appimg_pubkey.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const pubkey_library = b.addLibrary(.{
        .name = "ra8_nsc_appimg_pubkey",
        .linkage = .static,
        .root_module = pubkey_module,
    });
    pubkey_library.bundle_compiler_rt = pubkey_library.root_module.resolved_target.?.result.os.tag != .freestanding;
    pubkey_library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(pubkey_library);

    const verify_subject = b.createModule(.{
        .root_source_file = b.path("src/ra8_nsc_appimg_verify.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/appimg_verify_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("verify", verify_subject);
    const tests = b.addTest(.{ .root_module = test_module });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run the package tests");
    test_step.dependOn(&run_tests.step);

    const pubkey_subject = b.createModule(.{
        .root_source_file = b.path("src/ra8_nsc_appimg_pubkey.zig"),
        .target = target,
        .optimize = optimize,
    });
    const pubkey_test_module = b.createModule(.{
        .root_source_file = b.path("tests/appimg_pubkey_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    pubkey_test_module.addImport("pubkey", pubkey_subject);
    const pubkey_tests = b.addTest(.{ .root_module = pubkey_test_module });
    const run_pubkey_tests = b.addRunArtifact(pubkey_tests);
    test_step.dependOn(&run_pubkey_tests.step);

    const cmse_opts = b.addOptions();
    cmse_opts.addOption(bool, "trust_zone", false);
    cmse_opts.addOption(bool, "app_uart_log", false);
    cmse_opts.addOption(bool, "has_ek_ra8d2_panel", true);
    cmse_opts.addOption(bool, "full_nsc_surface", true);
    cmse_opts.addOption([]const []const u8, "modules", &all_modules);

    const cmse_subject = b.createModule(.{
        .root_source_file = b.path("src/internal/cmse.zig"),
        .target = target,
        .optimize = optimize,
    });
    cmse_subject.addOptions("nsc_options", cmse_opts);
    const cmse_test_module = b.createModule(.{
        .root_source_file = b.path("tests/cmse_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    cmse_test_module.addImport("cmse", cmse_subject);
    const cmse_tests = b.addTest(.{ .root_module = cmse_test_module });
    const run_cmse_tests = b.addRunArtifact(cmse_tests);
    test_step.dependOn(&run_cmse_tests.step);
}
