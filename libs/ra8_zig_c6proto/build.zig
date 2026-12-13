//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package for the ESP-Hosted SPI
//! transport framing and fixed-schema RPC protobuf codec (RA8FW-1613).

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;
    const unwind: ?std.lang.UnwindTables = if (is_freestanding) .none else null;

    const mod = b.addModule("ra8_zig_c6proto", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .unwind_tables = unwind,
    });

    const lib = b.addLibrary(.{
        .name = "ra8_zig_c6proto",
        .linkage = .static,
        .root_module = mod,
    });
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    lib.bundle_compiler_rt = false;
    b.installArtifact(lib);

    // Freestanding Cortex-M85 compile check step (usable from host).
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const m85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
    const m85_lib = b.addLibrary(.{
        .name = "ra8_zig_c6proto_m85",
        .linkage = .static,
        .root_module = m85_mod,
    });
    m85_lib.link_function_sections = true;
    m85_lib.link_data_sections = true;
    m85_lib.bundle_compiler_rt = false;
    const check_m85 = b.step("check-freestanding", "Verify freestanding thumb/cortex_m85 compilation");
    check_m85.dependOn(&m85_lib.step);

    if (!is_freestanding) {
        const test_step = b.step("test", "Run ra8_zig_c6proto unit, round-trip, and fuzz tests");
        const test_files = [_][]const u8{
            "tests/spi_frame_test.zig",
            "tests/wire_test.zig",
            "tests/rpc_codec_test.zig",
            "tests/fuzz_test.zig",
        };
        for (test_files) |path| {
            const test_mod = b.createModule(.{
                .root_source_file = b.path(path),
                .target = target,
                .optimize = optimize,
            });
            test_mod.addImport("ra8_zig_c6proto", mod);
            const tests = b.addTest(.{ .root_module = test_mod });
            test_step.dependOn(&b.addRunArtifact(tests).step);
        }
    }
}
