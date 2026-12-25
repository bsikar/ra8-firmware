//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `libs/boards/fw_board_rv32_virt` (QEMU `virt` RISC-V
//! RV32IMC port package + bootable freestanding ELF demo).

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const if_dep = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    });
    const fw_if_api_mod = if_dep.module("fw_if_api");
    const fw_if_mod = if_dep.module("fw_if");

    const board_mod = b.addModule("fw_board_rv32_virt", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_if_api", .module = fw_if_api_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
    });

    const test_step = b.step("test", "Run host unit tests for RV32IMC trap, CLINT, UART16550, and scheduler");
    const unit_tests = b.addTest(.{ .root_module = board_mod });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const rv32_target = b.resolveTargetQuery(.{
        .cpu_arch = .riscv32,
        .os_tag = .freestanding,
        .abi = .none,
        .cpu_model = .{ .explicit = &std.Target.riscv.cpu.generic_rv32 },
        .cpu_features_add = std.Target.riscv.featureSet(&.{ .m, .c }),
    });

    const if_rv32_dep = b.dependency("if", .{
        .target = rv32_target,
        .optimize = .ReleaseSmall,
    });
    const board_rv32_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = rv32_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "fw_if_api", .module = if_rv32_dep.module("fw_if_api") },
            .{ .name = "fw_if", .module = if_rv32_dep.module("fw_if") },
        },
    });
    const demo_mod = b.createModule(.{
        .root_source_file = b.path("src/demo_main.zig"),
        .target = rv32_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "fw_board_rv32_virt", .module = board_rv32_mod },
            .{ .name = "fw_if_api", .module = if_rv32_dep.module("fw_if_api") },
            .{ .name = "fw_if", .module = if_rv32_dep.module("fw_if") },
        },
    });

    const demo_elf = b.addExecutable(.{
        .name = "rv32_virt_demo.elf",
        .root_module = demo_mod,
    });
    demo_elf.setLinkerScript(b.path("ld/virt_rv32.ld"));
    demo_elf.entry = .{ .symbol_name = "_start" };
    demo_elf.link_gc_sections = true;
    demo_elf.link_function_sections = true;
    demo_elf.link_data_sections = true;

    const install_demo = b.addInstallArtifact(demo_elf, .{});
    b.getInstallStep().dependOn(&install_demo.step);

    const demo_step = b.step("demo", "Cross-compile bootable RISC-V RV32IMC freestanding ELF");
    demo_step.dependOn(&install_demo.step);
}
