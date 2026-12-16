//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package providing:
//!   - First-party BLE host stack (`ra8_ble_host`)
//!   - Apache NimBLE C-ABI compatibility layer + static SRAM pool (`ra8_ble_host_compat`)
//!   - ESP32-C6 SPI HCI bridge (`ra8_nimble_c6link`)
//!   - Host off-target `ble_hci_ra8_ble` port archive (`ra8_nimble_host_port`)
//!   - Generated header directories (`ble_headers`, `ble_threadx_os_headers`) from `.h.in`

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const HeaderCopy = struct { src: []const u8, dst: []const u8 };

const ble_header_copies = [_]HeaderCopy{
    .{ .src = "inc/ble_hci_c6link.h.in", .dst = "ble_hci_c6link.h" },
    .{ .src = "inc/ble_hci_ra8_ble.h.in", .dst = "ble_hci_ra8_ble.h" },
    .{ .src = "inc/nimble_npl_threadx.h.in", .dst = "nimble_npl_threadx.h" },
    .{ .src = "inc/nimble_port_alloc.h.in", .dst = "nimble_port_alloc.h" },
    .{ .src = "inc/nimble/nimble_npl.h.in", .dst = "nimble/nimble_npl.h" },
    .{ .src = "inc/nimble/nimble_npl_os_log.h.in", .dst = "nimble/nimble_npl_os_log.h" },
    .{ .src = "inc/nimble/nimble_port.h.in", .dst = "nimble/nimble_port.h" },
    .{ .src = "inc/nimble/transport.h.in", .dst = "nimble/transport.h" },
    .{ .src = "inc/os/os_mbuf.h.in", .dst = "os/os_mbuf.h" },
    .{ .src = "inc/syscfg/syscfg.h.in", .dst = "syscfg/syscfg.h" },
    .{ .src = "inc/host/ble_hs.h.in", .dst = "host/ble_hs.h" },
    .{ .src = "inc/services/gap/ble_svc_gap.h.in", .dst = "services/gap/ble_svc_gap.h" },
    .{ .src = "inc/services/gatt/ble_svc_gatt.h.in", .dst = "services/gatt/ble_svc_gatt.h" },
    .{ .src = "inc/services/bas/ble_svc_bas.h.in", .dst = "services/bas/ble_svc_bas.h" },
    .{ .src = "inc/store/config/ble_store_config.h.in", .dst = "store/config/ble_store_config.h" },
};

fn registerHeaders(b: *std.Build) void {
    const ble_hdr_wf = b.addNamedWriteFiles("ble_headers");
    for (ble_header_copies) |h| {
        _ = ble_hdr_wf.addCopyFile(b.path(h.src), h.dst);
    }
    const tx_os_wf = b.addNamedWriteFiles("ble_threadx_os_headers");
    _ = tx_os_wf.addCopyFile(b.path("inc/nimble/nimble_npl_os.h.in"), "nimble/nimble_npl_os.h");
}

fn installStaticLib(
    b: *std.Build,
    name: []const u8,
    mod: *std.Build.Module,
    is_freestanding: bool,
) void {
    const lib = b.addLibrary(.{
        .name = name,
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = !is_freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);
}

fn registerFreestandingCheck(b: *std.Build) void {
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_ble_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    cm85_compat_mod.addImport("ra8_ble_host", cm85_ble_mod);
    const check_freestanding = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation with zero OS/heap dependencies",
    );
    const checks = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "ra8_ble_hci_cm85_check", .path = "src/ble_hci_ra8_ble.zig" },
        .{ .name = "ra8_ble_npl_cm85_check", .path = "src/nimble_npl_threadx.zig" },
        .{ .name = "ra8_ble_c6link_cm85_check", .path = "src/ble_hci_c6link.zig" },
    };
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_ble_host_cm85_check", .root_module = cm85_ble_mod }).step);
    check_freestanding.dependOn(&b.addObject(.{ .name = "ra8_ble_host_compat_cm85_check", .root_module = cm85_compat_mod }).step);
    for (checks) |chk| {
        const mod = b.createModule(.{
            .root_source_file = b.path(chk.path),
            .target = cm85_target,
            .optimize = .ReleaseSmall,
        });
        check_freestanding.dependOn(&b.addObject(.{ .name = chk.name, .root_module = mod }).step);
    }
}

fn registerTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    ble_module: *std.Build.Module,
    c6link_mod: *std.Build.Module,
) void {
    const test_step = b.step("test", "Run all ra8_ble_host unit, loopback, port, and fuzz tests");
    const suites = [_]struct { name: []const u8, root: []const u8 }{
        .{ .name = "hci", .root = "tests/hci_test.zig" },
        .{ .name = "l2cap", .root = "tests/l2cap_test.zig" },
        .{ .name = "att_gatt", .root = "tests/att_gatt_test.zig" },
        .{ .name = "gap", .root = "tests/gap_test.zig" },
        .{ .name = "smp", .root = "tests/smp_test.zig" },
        .{ .name = "loopback", .root = "tests/loopback_test.zig" },
        .{ .name = "fuzz", .root = "tests/fuzz_test.zig" },
    };
    for (suites) |suite| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path(suite.root),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("ra8_ble_host", ble_module);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = suite.name, .root_module = test_mod })).step);
    }

    const alloc_mod = b.createModule(.{
        .root_source_file = b.path("src/nimble_port_alloc.zig"),
        .target = target,
        .optimize = optimize,
    });
    const port_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/nimble_port_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    port_test_mod.addImport("nimble_port_alloc", alloc_mod);
    port_test_mod.addImport("ble_hci_c6link", c6link_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "nimble_port", .root_module = port_test_mod })).step);

    const compat_raw_mod = b.createModule(.{
        .root_source_file = b.path("src/nimble_compat.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_raw_mod.addImport("ra8_ble_host", ble_module);
    const compat_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/nimble_compat_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_test_mod.addImport("nimble_compat", compat_raw_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "nimble_compat", .root_module = compat_test_mod })).step);

    const hci_ra8_mod = b.createModule(.{
        .root_source_file = b.path("src/ble_hci_ra8_ble.zig"),
        .target = target,
        .optimize = optimize,
    });
    const hci_ra8_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/ble_hci_ra8_ble_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    hci_ra8_test_mod.addImport("ble_hci_ra8_ble", hci_ra8_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .name = "ble_hci_ra8_ble", .root_module = hci_ra8_test_mod })).step);
}

fn addHostPortArtifact(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const mod = b.createModule(.{
        .root_source_file = b.path("src/ble_hci_ra8_ble.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const lib = b.addLibrary(.{
        .name = "ra8_nimble_host_port",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    b.installArtifact(lib);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;
    const pic: ?bool = if (!is_freestanding) true else null;
    const unwind: ?std.lang.UnwindTables = if (is_freestanding) .none else null;

    registerHeaders(b);

    const ble_module = b.addModule("ra8_ble_host", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const lib_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = pic,
    });
    installStaticLib(b, "ra8_ble_host", lib_module, is_freestanding);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("src/compat_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = pic,
        .unwind_tables = unwind,
    });
    compat_mod.addImport("ra8_ble_host", ble_module);
    installStaticLib(b, "ra8_ble_host_compat", compat_mod, is_freestanding);

    const c6link_mod = b.createModule(.{
        .root_source_file = b.path("src/ble_hci_c6link.zig"),
        .target = target,
        .optimize = optimize,
        .pic = pic,
        .unwind_tables = unwind,
    });
    installStaticLib(b, "ra8_nimble_c6link", c6link_mod, is_freestanding);

    if (!is_freestanding) {
        addHostPortArtifact(b, target, optimize);
    }

    registerFreestandingCheck(b);
    registerTests(b, target, optimize, ble_module, c6link_mod);
}
