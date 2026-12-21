//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_arch_armv8m` (Armv8-M backend under `libs/fw_fw_arch_armv8m/`, RA8FW-300).
//!
//! Owns the CPU-core primitives extracted from `libs/fw_core/` (`ra8_scb`,
//! `ra8_systick`, `ra8_exception`, `ra8_boot_entry`) and the Armv8-M
//! implementation of the `arch/arch.h` MUST contract.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const image_build = target.result.os.tag == .freestanding;
    const unwind: ?std.lang.UnwindTables = if (image_build) .none else null;

    const fault_scb = b.createModule(.{
        .root_source_file = b.path("src/internal/scb.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fault_record = b.addModule("fault_record", .{
        .root_source_file = b.path("src/internal/fault/record.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fault_decode = b.createModule(.{
        .root_source_file = b.path("src/internal/fault/decode.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fault_halt = b.createModule(.{
        .root_source_file = b.path("src/internal/fault/halt.zig"),
        .target = target,
        .optimize = optimize,
    });
    const fault_classify = b.createModule(.{
        .root_source_file = b.path("src/internal/fault_classify.zig"),
        .target = target,
        .optimize = optimize,
    });
    fault_classify.addImport("fault_scb", fault_scb);

    const nvic = b.createModule(.{
        .root_source_file = b.path("src/internal/nvic.zig"),
        .target = target,
        .optimize = optimize,
    });

    const systick_reload = b.createModule(.{
        .root_source_file = b.path("src/internal/systick/reload.zig"),
        .target = target,
        .optimize = optimize,
    });
    const systick_regs = b.createModule(.{
        .root_source_file = b.path("src/internal/systick/regs.zig"),
        .target = target,
        .optimize = optimize,
    });

    const arch_unit = b.createModule(.{
        .root_source_file = b.path("src/arch.zig"),
        .target = target,
        .optimize = optimize,
    });
    arch_unit.addImport("fault_classify", fault_classify);
    arch_unit.addImport("fault_scb", fault_scb);
    arch_unit.addImport("nvic", nvic);
    arch_unit.addImport("systick_regs", systick_regs);
    arch_unit.addImport("systick_reload", systick_reload);

    const scb_unit = b.createModule(.{
        .root_source_file = b.path("src/scb.zig"),
        .target = target,
        .optimize = optimize,
    });
    scb_unit.addImport("fault_scb", fault_scb);

    const systick_unit = b.createModule(.{
        .root_source_file = b.path("src/systick.zig"),
        .target = target,
        .optimize = optimize,
    });
    systick_unit.addImport("systick_reload", systick_reload);
    systick_unit.addImport("systick_regs", systick_regs);
    systick_unit.addImport("scb_unit", scb_unit);

    const exception_unit = b.createModule(.{
        .root_source_file = b.path("src/exception.zig"),
        .target = target,
        .optimize = optimize,
    });
    exception_unit.addImport("fault_scb", fault_scb);
    exception_unit.addImport("fault_record", fault_record);
    exception_unit.addImport("fault_decode", fault_decode);
    exception_unit.addImport("fault_halt", fault_halt);

    const root = b.addModule("fw_arch_armv8m", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = unwind,
    });
    root.addImport("arch_unit", arch_unit);
    root.addImport("scb_unit", scb_unit);
    root.addImport("systick_unit", systick_unit);
    root.addImport("exception_unit", exception_unit);

    const library = b.addLibrary(.{
        .name = "fw_arch_armv8m",
        .linkage = .static,
        .root_module = root,
    });
    library.bundle_compiler_rt = false;
    if (!image_build) {
        library.root_module.pic = true;
    } else {
        library.link_function_sections = true;
        library.link_data_sections = true;
    }
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig fw_arch_armv8m tests");

    const arch_tests = b.createModule(.{
        .root_source_file = b.path("tests/arch_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    arch_tests.addImport("nvic", nvic);
    arch_tests.addImport("fault_classify", fault_classify);
    arch_tests.addImport("fault_scb", fault_scb);
    arch_tests.addImport("arch_unit", arch_unit);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = arch_tests })).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = systick_reload })).step);

    const fault_tests = b.createModule(.{
        .root_source_file = b.path("tests/fault_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    fault_tests.addImport("fault_decode", fault_decode);
    fault_tests.addImport("fault_record", fault_record);
    fault_tests.addImport("fault_scb", fault_scb);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = fault_tests })).step);
}
