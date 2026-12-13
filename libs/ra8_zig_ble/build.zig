//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package for the first-party RA8 BLE host
//! stack (HCI/H4, L2CAP, ATT, GATT, GAP, SMP LE Secure Connections).
//!
//! Zero heap allocation, zero external dependencies beyond `std`, extractable
//! to a standalone repository via `build.zig.zon`.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const ble_module = b.addModule("ra8_zig_ble", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "ra8_zig_ble",
        .linkage = .static,
        .root_module = lib_module,
    });
    library.bundle_compiler_rt = target.result.os.tag != .freestanding;
    b.installArtifact(library);

    // Freestanding Cortex-M85 compile check (proves zero OS / zero heap deps).
    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_obj = b.addObject(.{
        .name = "ra8_zig_ble_cm85_check",
        .root_module = cm85_mod,
    });
    const check_freestanding = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation with zero OS/heap dependencies",
    );
    check_freestanding.dependOn(&cm85_obj.step);

    // Host test suites.
    const test_step = b.step("test", "Run all ra8_zig_ble unit, loopback, and fuzz tests");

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
        test_mod.addImport("ra8_zig_ble", ble_module);
        const tests = b.addTest(.{
            .name = suite.name,
            .root_module = test_mod,
        });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
}
