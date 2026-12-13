//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig build and test graph for the firmware_pipeline C/Zig/Rust host tool.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const first_party_flags = [_][]const u8{
    "-std=gnu23",
    "-Wall",
    "-Wextra",
    "-Werror",
};

fn linkRustRuntimeLibs(target: std.Build.ResolvedTarget, mod: *std.Build.Module) void {
    switch (target.result.os.tag) {
        .linux => {
            mod.linkSystemLibrary("gcc_s", .{});
            mod.linkSystemLibrary("pthread", .{});
            mod.linkSystemLibrary("dl", .{});
            mod.linkSystemLibrary("m", .{});
        },
        .macos => mod.linkSystemLibrary("System", .{}),
        else => @panic("firmware_pipeline supports Linux and macOS hosts"),
    }
}

/// Translate the C pipeline headers into a Zig module, mapping C23 keywords
/// that translate-c expects under their C11 spellings.
fn translateHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    core_include_dir: std.Build.LazyPath,
    name: []const u8,
    includes: []const u8,
) *std.Build.Module {
    const header = b.addWriteFiles().add(name, includes);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignof", "_Alignof");
    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("src"));
    translator.addIncludePath(core_include_dir);
    return translator.mod;
}

fn addCliContractChecks(
    b: *std.Build,
    test_step: *std.Build.Step,
    label: []const u8,
    bin: std.Build.LazyPath,
    fixture: std.Build.LazyPath,
    empty_fixture: std.Build.LazyPath,
) void {
    const ok = std.Build.Step.Run.create(b, b.fmt("cli {s} success", .{label}));
    ok.addFileArg(bin);
    ok.addFileArg(fixture);
    ok.expectStdOutEqual("bytes=5\nzero=0\nerased=0\nfnv1a64=a430d84680aabd0b\nzig_xor8=62\nzig_stage=5a\n");
    test_step.dependOn(&ok.step);

    const usage = std.Build.Step.Run.create(b, b.fmt("cli {s} usage", .{label}));
    usage.addFileArg(bin);
    usage.expectExitCode(2);
    usage.expectStdErrEqual("usage: firmware_pipeline <firmware-image>\n");
    test_step.dependOn(&usage.step);

    const empty = std.Build.Step.Run.create(b, b.fmt("cli {s} empty", .{label}));
    empty.addFileArg(bin);
    empty.addFileArg(empty_fixture);
    empty.expectExitCode(2);
    empty.expectStdErrEqual("firmware_pipeline: Rust rejected empty image\n");
    test_step.dependOn(&empty.step);

    const missing = std.Build.Step.Run.create(b, b.fmt("cli {s} missing", .{label}));
    missing.addFileArg(bin);
    missing.addArg("does-not-exist.bin");
    missing.expectExitCode(2);
    missing.expectStdErrEqual("firmware_pipeline: cannot read bounded input\n");
    test_step.dependOn(&missing.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_release = optimize != .debug;
    const profile_dir = if (is_release) "release" else "debug";

    const core_include_dir = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_core_zig").getEmittedIncludeTree();

    // C support static library (PIC, without Zig UBSan runtime so rustc can link it).
    const c_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
        .sanitize_c = .off,
    });
    c_mod.link_libc = true;
    c_mod.addIncludePath(b.path("src"));
    c_mod.addIncludePath(core_include_dir);
    c_mod.addCSourceFiles(.{
        .root = b.path("src"),
        .files = &.{
            "firmware_pipeline_cli.c",
            "firmware_pipeline_io.c",
        },
        .flags = &first_party_flags,
    });
    const c_lib = b.addLibrary(.{
        .name = "firmware_pipeline_c",
        .linkage = .static,
        .root_module = c_mod,
    });
    b.installArtifact(c_lib);

    // Zig ABI adapter static library.
    const adapter_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/adapter.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
    });
    adapter_mod.addImport("firmware_pipeline_h", translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_c.h",
        \\#include "firmware_pipeline.h"
        \\#include "firmware_pipeline_rust.h"
        \\
    ));
    const zig_lib = b.addLibrary(.{
        .name = "firmware_pipeline_zig",
        .linkage = .static,
        .root_module = adapter_mod,
    });
    zig_lib.bundle_compiler_rt = true;
    b.installArtifact(zig_lib);

    // Rust provider static library.
    const rust_lib_watch = [_][]const u8{
        "rust/Cargo.lock",
        "rust/build.rs",
        "rust/src/lib.rs",
        "rust/src/foreign.rs",
        "rust/src/provider.rs",
    };
    const cargo_lib = b.addSystemCommand(&.{
        "cargo",
        "build",
        "--quiet",
        "--locked",
        "--offline",
        "--lib",
    });
    cargo_lib.setName("cargo build firmware_pipeline_rust");
    if (is_release) cargo_lib.addArg("--release");
    cargo_lib.addArg("--manifest-path");
    cargo_lib.addFileArg(b.path("rust/Cargo.toml"));
    for (rust_lib_watch) |path| cargo_lib.addFileInput(b.path(path));
    cargo_lib.addArg("--target-dir");
    const rust_lib_target_dir = cargo_lib.addOutputDirectoryArg2("cargo-lib-target", .{});
    const rust_archive = rust_lib_target_dir.path(b, b.fmt("{s}/libfirmware_pipeline_rust.a", .{profile_dir}));

    const install_rust_lib = b.addInstallLibFile(rust_archive, "libfirmware_pipeline_rust.a");
    b.getInstallStep().dependOn(&install_rust_lib.step);

    // Zig-owned main executable.
    const zig_main_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    zig_main_mod.addImport("firmware_pipeline_main_h", translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_main_c.h",
        \\#include "firmware_pipeline.h"
        \\#include "firmware_pipeline_io_internal.h"
        \\
    ));
    zig_main_mod.addIncludePath(b.path("inc"));
    zig_main_mod.addIncludePath(b.path("src"));
    zig_main_mod.addIncludePath(core_include_dir);
    zig_main_mod.addObjectFile(zig_lib.getEmittedBin());
    zig_main_mod.addCSourceFiles(.{
        .root = b.path("src"),
        .files = &.{
            "firmware_pipeline_cli.c",
            "firmware_pipeline_io.c",
        },
        .flags = &first_party_flags,
    });
    zig_main_mod.addObjectFile(rust_archive);
    linkRustRuntimeLibs(target, zig_main_mod);
    const zig_main_exe = b.addExecutable(.{
        .name = "firmware_pipeline_zig_main",
        .root_module = zig_main_mod,
    });
    b.installArtifact(zig_main_exe);

    b.step(
        "verify-host-artifact",
        "Check the emitted firmware_pipeline_zig_main architecture, deployment target, and system linkage",
    ).dependOn(ra8_build.addVerifyHostArtifactStep(b, zig_main_exe));

    // Rust-owned main executable.
    const cargo_bin = b.addSystemCommand(&.{
        "sh",
        "-c",
        "c_dir=\"$(cd \"$(dirname \"$1\")\" && pwd)\"; z_dir=\"$(cd \"$(dirname \"$2\")\" && pwd)\"; shift 2; FIRMWARE_PIPELINE_C_LIB_DIR=\"$c_dir\" FIRMWARE_PIPELINE_ZIG_LIB_DIR=\"$z_dir\" exec \"$@\"",
        "_",
    });
    cargo_bin.setName("cargo build firmware_pipeline_rust_main");
    cargo_bin.addArtifactArg(c_lib);
    cargo_bin.addArtifactArg(zig_lib);
    cargo_bin.addArgs(&.{
        "cargo",
        "build",
        "--quiet",
        "--locked",
        "--offline",
        "--features",
        "command",
        "--bin",
        "firmware_pipeline_rust_main",
    });
    if (is_release) cargo_bin.addArg("--release");
    cargo_bin.addArg("--manifest-path");
    cargo_bin.addFileArg(b.path("rust/Cargo.toml"));
    for (rust_lib_watch) |path| cargo_bin.addFileInput(b.path(path));
    cargo_bin.addFileInput(b.path("rust/src/command_ffi.rs"));
    cargo_bin.addFileInput(b.path("rust/src/main.rs"));
    cargo_bin.addArg("--target-dir");
    const rust_bin_target_dir = cargo_bin.addOutputDirectoryArg2("cargo-bin-target", .{});
    const rust_main_bin = rust_bin_target_dir.path(b, b.fmt("{s}/firmware_pipeline_rust_main", .{profile_dir}));

    const install_rust_main = b.addInstallBinFile(rust_main_bin, "firmware_pipeline_rust_main");
    b.getInstallStep().dependOn(&install_rust_main.step);

    const run_app = b.addRunArtifact(zig_main_exe);
    run_app.addPassthruArgs();
    b.step("run", "Run the firmware_pipeline_zig_main CLI").dependOn(&run_app.step);

    const test_step = b.step("test", "Run firmware_pipeline C, Zig, Rust, and parity tests");

    // Zig CLI unit tests.
    {
        const cli_hdr = b.addWriteFiles().add("fp_cli_test_c.h",
            \\#include <stdbool.h>
            \\#include "firmware_pipeline_cli_internal.h"
            \\
        );
        const cli_t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = cli_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .default_init = true,
        });
        cli_t.defineCMacro("static_assert", "_Static_assert");
        cli_t.defineCMacro("alignas", "_Alignas");
        cli_t.defineCMacro("alignof", "_Alignof");
        cli_t.defineCMacro("nullptr", "((void*)0)");
        cli_t.addIncludePath(b.path("src"));
        cli_t.addIncludePath(core_include_dir);

        const cli_mod = b.createModule(.{
            .root_source_file = b.path("tests/cli_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        cli_mod.addImport("c", cli_t.mod);
        cli_mod.addIncludePath(b.path("src"));
        cli_mod.addIncludePath(core_include_dir);
        cli_mod.addCSourceFiles(.{
            .root = b.path("src"),
            .files = &.{"firmware_pipeline_cli.c"},
            .flags = &first_party_flags,
        });
        const cli_exe = b.addTest(.{
            .name = "test_firmware_pipeline_cli",
            .root_module = cli_mod,
        });
        const run_cli = b.addRunArtifact(cli_exe);
        ra8_build.configureHostTestRun(b, test_step, cli_exe, run_cli);
        test_step.dependOn(&run_cli.step);
    }

    // Zig bounded-IO unit tests.
    {
        const io_hdr = b.addWriteFiles().add("fp_io_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <stdio.h>
            \\#include "firmware_pipeline_io_internal.h"
            \\
        );
        const io_t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = io_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .default_init = true,
        });
        io_t.defineCMacro("static_assert", "_Static_assert");
        io_t.defineCMacro("alignas", "_Alignas");
        io_t.defineCMacro("alignof", "_Alignof");
        io_t.defineCMacro("nullptr", "((void*)0)");
        io_t.addIncludePath(b.path("src"));
        io_t.addIncludePath(core_include_dir);

        const io_mod = b.createModule(.{
            .root_source_file = b.path("tests/io_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        io_mod.addImport("c", io_t.mod);
        io_mod.addIncludePath(b.path("src"));
        io_mod.addIncludePath(core_include_dir);
        io_mod.addCSourceFiles(.{
            .root = b.path("src"),
            .files = &.{"firmware_pipeline_io.c"},
            .flags = &first_party_flags,
        });
        const io_exe = b.addTest(.{
            .name = "test_firmware_pipeline_io",
            .root_module = io_mod,
        });
        const run_io = b.addRunArtifact(io_exe);
        ra8_build.configureHostTestRun(b, test_step, io_exe, run_io);
        test_step.dependOn(&run_io.step);
    }

    // Zig ABI consumer tests linking the Zig adapter and Rust provider archives.
    {
        const abi_hdr = b.addWriteFiles().add("fp_abi_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "firmware_pipeline.h"
            \\
        );
        const abi_t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = abi_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .default_init = true,
        });
        abi_t.defineCMacro("static_assert", "_Static_assert");
        abi_t.defineCMacro("alignas", "_Alignas");
        abi_t.defineCMacro("alignof", "_Alignof");
        abi_t.defineCMacro("nullptr", "((void*)0)");
        abi_t.addIncludePath(b.path("inc"));

        const abi_mod = b.createModule(.{
            .root_source_file = b.path("tests/abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        abi_mod.addImport("c", abi_t.mod);
        abi_mod.addObjectFile(zig_lib.getEmittedBin());
        abi_mod.addObjectFile(rust_archive);
        linkRustRuntimeLibs(target, abi_mod);
        const abi_exe = b.addTest(.{
            .name = "test_firmware_pipeline_abi",
            .root_module = abi_mod,
        });
        const run_abi = b.addRunArtifact(abi_exe);
        ra8_build.configureHostTestRun(b, test_step, abi_exe, run_abi);
        test_step.dependOn(&run_abi.step);
    }

    // Zig native and Zig-to-Rust tests.
    {
        const zig_test_mod = b.createModule(.{
            .root_source_file = b.path("zig/tests/native.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        zig_test_mod.addImport("adapter", adapter_mod);
        zig_test_mod.addObjectFile(rust_archive);
        linkRustRuntimeLibs(target, zig_test_mod);
        const zig_tests = b.addTest(.{
            .root_module = zig_test_mod,
        });
        const run_zig_tests = b.addRunArtifact(zig_tests);
        ra8_build.configureHostTestRun(b, test_step, zig_tests, run_zig_tests);
        test_step.dependOn(&run_zig_tests.step);
    }

    // Rust crate unit, FFI, and CLI integration tests.
    {
        const cargo_test_target = b.root.joinString(b.allocator, ".zig-cache/cargo-test-target") catch @panic("OOM");
        const cargo_test = b.addSystemCommand(&.{
            "sh",
            "-c",
            "c_dir=\"$(cd \"$(dirname \"$1\")\" && pwd)\"; z_dir=\"$(cd \"$(dirname \"$2\")\" && pwd)\"; shift 2; FIRMWARE_PIPELINE_C_LIB_DIR=\"$c_dir\" FIRMWARE_PIPELINE_ZIG_LIB_DIR=\"$z_dir\" exec \"$@\"",
            "_",
        });
        cargo_test.setName("cargo test firmware_pipeline");
        cargo_test.addArtifactArg(c_lib);
        cargo_test.addArtifactArg(zig_lib);
        cargo_test.addArgs(&.{
            "cargo",
            "test",
            "--locked",
            "--offline",
            "--all-features",
            "--manifest-path",
        });
        cargo_test.addFileArg(b.path("rust/Cargo.toml"));
        cargo_test.addArgs(&.{ "--target-dir", cargo_test_target });
        cargo_test.has_side_effects = true;
        test_step.dependOn(&cargo_test.step);
    }

    // CLI contract checks for both executables plus non-UTF-8 path parity.
    {
        const fixtures = b.addWriteFiles();
        const fixture = fixtures.add("cli_fixture.bin", "hello");
        const empty_fixture = fixtures.add("empty_fixture.bin", "");
        addCliContractChecks(b, test_step, "rust_main", rust_main_bin, fixture, empty_fixture);
        addCliContractChecks(b, test_step, "zig_main", zig_main_exe.getEmittedBin(), fixture, empty_fixture);

        const non_utf8 = b.addSystemCommand(&.{"bash"});
        non_utf8.setName("non-utf8 main parity");
        non_utf8.addFileArg(b.path("tests/check_non_utf8_parity.sh"));
        non_utf8.addFileArg(rust_main_bin);
        non_utf8.addArtifactArg(zig_main_exe);
        test_step.dependOn(&non_utf8.step);
    }
}
