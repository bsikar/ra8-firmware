//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the portable interfaces in
//! `libs/if`: the filesystem facade (`fw_if_fs`), the untrusted-name policy
//! (`ra8_path`) and the clock-intent facade (`fw_clock`) and the random-bytes facade (`fw_rng`), the GPIO facade (`fw_gpio`), the UART facade
//! (`fw_uart`), the SPI facade (`fw_spi`), the I2C facade (`fw_i2c`)
//! and the DMA facade (`fw_dma`). CMake consumes the installed static library
//! through the unchanged `inc/fw_if_fs.h`, `inc/fw_if_fs_types.h` and
//! `inc/fw_if_fs_backend.h` C ABI; the `test` step covers the pure guard,
//! path and coherence core plus the ABI membrane over fake backends, and
//! the untrusted-name policy behind `inc/ra8_path.h`.
//!
//! No build options: every backend below this interface is a caller-supplied
//! vtable, so nothing here is configured at compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

/// `fw_os.h` as a Zig module, with `queue` deciding FW_OS_HAS_QUEUE. The
/// tree builds C as C23, where static_assert is a keyword; translate-c
/// does not, so it is spelled as the C11 keyword it replaced.
fn translateOs(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    queue: bool,
    core_include_dir: std.Build.LazyPath,
) *std.Build.Module {
    const header = b.addWriteFiles().add("fw_os_c.h", "#include \"fw_os.h\"\n");
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        // libc's stdint.h, not the bare compiler one: its UINT32_MAX translates.
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    if (queue) translator.defineCMacro("FW_OS_HAS_QUEUE", "1");
    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(core_include_dir);
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const api_mod = b.addModule("fw_if_api", .{
        .root_source_file = b.path("src/fw_if_api.zig"),
        .target = target,
        .optimize = optimize,
    });

    const facade_module = b.addModule("fw_if", .{
        .root_source_file = b.path("src/facade.zig"),
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
    });

    const core_dep = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    });
    const core_lib = core_dep.artifact("ra8_core");

    const library_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_fs_abi.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Named for the CMake library (`libs/if`), not for the C API it exposes
    // (`fw_fs_*` through `fw_if_fs.h`). The app build composes the archive it
    // links as `lib<cmake name>.a`, so an artifact called anything else is
    // simply never found. Every other migrated library already agrees with
    // its directory; this one did not, and `vfs_port_demo` could not link.
    const library = b.addLibrary(.{
        .name = "if",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    // Split functions and data so --gc-sections can discard unused Zig code
    // from the single-object archive in firmware images.
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_fs_abi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("implementation", implementation_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const abi_txn_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_txn_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_txn_test_module.addImport("abi", abi_module);
    const abi_txn_tests = b.addTest(.{ .root_module = abi_txn_test_module });

    const path_abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/path_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    path_abi_test_module.addImport("abi", abi_module);
    const path_abi_tests = b.addTest(.{ .root_module = path_abi_test_module });

    const policy_module = b.createModule(.{
        .root_source_file = b.path("src/internal/path.zig"),
        .target = target,
        .optimize = optimize,
    });
    const path_test_module = b.createModule(.{
        .root_source_file = b.path("tests/path_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    path_test_module.addImport("policy", policy_module);
    const path_tests = b.addTest(.{ .root_module = path_test_module });

    const clock_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_clock_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const clock_test_module = b.createModule(.{
        .root_source_file = b.path("tests/clock_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    clock_test_module.addImport("abi", clock_abi_module);
    const clock_tests = b.addTest(.{ .root_module = clock_test_module });

    const timer_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_timer_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const timer_test_module = b.createModule(.{
        .root_source_file = b.path("tests/timer_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    timer_test_module.addImport("abi", timer_abi_module);
    const timer_tests = b.addTest(.{ .root_module = timer_test_module });

    const rng_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_rng_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const rng_test_module = b.createModule(.{
        .root_source_file = b.path("tests/rng_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    rng_test_module.addImport("abi", rng_abi_module);
    const rng_tests = b.addTest(.{ .root_module = rng_test_module });

    const gpio_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_gpio_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const gpio_test_module = b.createModule(.{
        .root_source_file = b.path("tests/gpio_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    gpio_test_module.addImport("abi", gpio_abi_module);
    const gpio_tests = b.addTest(.{ .root_module = gpio_test_module });

    const uart_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_uart_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const uart_test_module = b.createModule(.{
        .root_source_file = b.path("tests/uart_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    uart_test_module.addImport("abi", uart_abi_module);
    const uart_tests = b.addTest(.{ .root_module = uart_test_module });

    const spi_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_spi_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const spi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/spi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    spi_test_module.addImport("abi", spi_abi_module);
    const spi_tests = b.addTest(.{ .root_module = spi_test_module });

    const i2c_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_i2c_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const i2c_test_module = b.createModule(.{
        .root_source_file = b.path("tests/i2c_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    i2c_test_module.addImport("abi", i2c_abi_module);
    const i2c_tests = b.addTest(.{ .root_module = i2c_test_module });

    const dma_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_dma_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const dma_test_module = b.createModule(.{
        .root_source_file = b.path("tests/dma_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    dma_test_module.addImport("abi", dma_abi_module);
    const dma_tests = b.addTest(.{ .root_module = dma_test_module });

    const pwm_abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_if_api", .module = api_mod }},
        .root_source_file = b.path("src/fw_if_pwm_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const pwm_test_module = b.createModule(.{
        .root_source_file = b.path("tests/pwm_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    pwm_test_module.addImport("abi", pwm_abi_module);
    const pwm_tests = b.addTest(.{ .root_module = pwm_test_module });

    // fw_os.h has no Zig implementation behind it; translating it here is what
    // makes a compiler read the port contract and its static_asserts.
    const os_contract_test_module = b.createModule(.{
        .root_source_file = b.path("tests/os_contract_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    os_contract_test_module.addImport("fw_os_h", translateOs(b, target, optimize, false, core_lib.getEmittedIncludeTree()));
    os_contract_test_module.addImport("fw_os_queue_h", translateOs(b, target, optimize, true, core_lib.getEmittedIncludeTree()));
    const os_contract_tests = b.addTest(.{ .root_module = os_contract_test_module });

    const run_path_tests = b.addRunArtifact(path_tests);
    const run_path_abi_tests = b.addRunArtifact(path_abi_tests);
    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_abi_txn_tests = b.addRunArtifact(abi_txn_tests);
    const run_clock_tests = b.addRunArtifact(clock_tests);
    const run_timer_tests = b.addRunArtifact(timer_tests);
    const run_pwm_tests = b.addRunArtifact(pwm_tests);
    const run_gpio_tests = b.addRunArtifact(gpio_tests);
    const run_uart_tests = b.addRunArtifact(uart_tests);
    const run_spi_tests = b.addRunArtifact(spi_tests);
    const run_i2c_tests = b.addRunArtifact(i2c_tests);
    const run_dma_tests = b.addRunArtifact(dma_tests);
    const run_rng_tests = b.addRunArtifact(rng_tests);
    const run_os_contract_tests = b.addRunArtifact(os_contract_tests);
    const seams_test_module = b.createModule(.{
        .root_source_file = b.path("tests/seams_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    seams_test_module.addImport("fw_if", facade_module);
    const seams_tests = b.addTest(.{ .root_module = seams_test_module });
    const run_seams_tests = b.addRunArtifact(seams_tests);

    const test_step = b.step("test", "Run Zig fw_if_fs tests");
    test_step.dependOn(&run_seams_tests.step);
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_path_tests.step);
    test_step.dependOn(&run_path_abi_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_abi_txn_tests.step);
    test_step.dependOn(&run_clock_tests.step);
    test_step.dependOn(&run_timer_tests.step);
    test_step.dependOn(&run_pwm_tests.step);
    test_step.dependOn(&run_gpio_tests.step);
    test_step.dependOn(&run_uart_tests.step);
    test_step.dependOn(&run_spi_tests.step);
    test_step.dependOn(&run_i2c_tests.step);
    test_step.dependOn(&run_dma_tests.step);
    test_step.dependOn(&run_rng_tests.step);
    test_step.dependOn(&run_os_contract_tests.step);
}
