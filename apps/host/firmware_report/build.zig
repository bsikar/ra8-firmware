//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig build and test graph for the firmware_report C/Rust host CLI.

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
        else => {},
    }
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_release = optimize != .debug;
    const profile_dir = if (is_release) "release" else "debug";
    const exe_name = b.fmt("firmware_report{s}", .{target.result.exeFileExt()});
    const rust_lib_name = if (target.result.os.tag == .windows)
        "firmware_report_provider.lib"
    else
        "libfirmware_report_provider.a";

    const core_include_dir = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_core_zig").getEmittedIncludeTree();

    // Linked by rustc/rust-lld, which does not carry Zig's UBSan runtime.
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
        .files = &.{"firmware_report_cli.c"},
        .flags = &first_party_flags,
    });
    const c_lib = b.addLibrary(.{
        .name = "firmware_report_c",
        .linkage = .static,
        .root_module = c_mod,
    });
    b.installArtifact(c_lib);

    const rust_watch_inputs = [_][]const u8{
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
    cargo_lib.setName("cargo build firmware_report_provider");
    if (is_release) cargo_lib.addArg("--release");
    cargo_lib.addArg("--manifest-path");
    cargo_lib.addFileArg(b.path("rust/Cargo.toml"));
    for (rust_watch_inputs) |path| cargo_lib.addFileInput(b.path(path));
    cargo_lib.addArg("--target-dir");
    const lib_target_dir = cargo_lib.addOutputDirectoryArg2("cargo-lib-target", .{});
    const rust_archive = lib_target_dir.path(b, b.fmt("{s}/{s}", .{ profile_dir, rust_lib_name }));

    const install_rust_lib = b.addInstallLibFile(rust_archive, rust_lib_name);
    b.getInstallStep().dependOn(&install_rust_lib.step);

    const cargo_bin = b.addSystemCommand(&.{
        "sh",
        "-c",
        "c_dir=\"$(cd \"$(dirname \"$1\")\" && pwd)\"; shift; FIRMWARE_REPORT_C_LIB_DIR=\"$c_dir\" exec \"$@\"",
        "_",
    });
    cargo_bin.setName("cargo build firmware_report");
    cargo_bin.addArtifactArg(c_lib);
    cargo_bin.addArgs(&.{
        "cargo",
        "build",
        "--quiet",
        "--locked",
        "--offline",
        "--features",
        "command",
        "--bin",
        "firmware_report",
    });
    if (is_release) cargo_bin.addArg("--release");
    cargo_bin.addArg("--manifest-path");
    cargo_bin.addFileArg(b.path("rust/Cargo.toml"));
    for (rust_watch_inputs) |path| cargo_bin.addFileInput(b.path(path));
    cargo_bin.addFileInput(b.path("rust/src/command_ffi.rs"));
    cargo_bin.addFileInput(b.path("rust/src/main.rs"));
    cargo_bin.addArg("--target-dir");
    const bin_target_dir = cargo_bin.addOutputDirectoryArg2("cargo-bin-target", .{});
    const built_bin = bin_target_dir.path(b, b.fmt("{s}/{s}", .{ profile_dir, exe_name }));

    const install_bin = b.addInstallBinFile(built_bin, exe_name);
    b.getInstallStep().dependOn(&install_bin.step);

    const run_cli = std.Build.Step.Run.create(b, "run firmware_report");
    run_cli.addFileArg(built_bin);
    run_cli.addPassthruArgs();
    b.step("run", "Run the firmware_report CLI").dependOn(&run_cli.step);

    const test_step = b.step("test", "Run firmware_report C, Rust, and CLI contract tests");

    // Zig CLI parser tests.
    {
        const cli_hdr = b.addWriteFiles().add("fr_cli_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include "firmware_report_cli_internal.h"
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

        const cli_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/cli_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        cli_test_mod.addImport("c", cli_t.mod);
        cli_test_mod.addIncludePath(b.path("src"));
        cli_test_mod.addIncludePath(core_include_dir);
        cli_test_mod.addCSourceFiles(.{
            .root = b.path("src"),
            .files = &.{"firmware_report_cli.c"},
            .flags = &first_party_flags,
        });
        const cli_test_exe = b.addTest(.{
            .name = "test_firmware_report_cli",
            .root_module = cli_test_mod,
        });
        const run_cli_tests = b.addRunArtifact(cli_test_exe);
        ra8_build.configureHostTestRun(b, test_step, cli_test_exe, run_cli_tests);
        test_step.dependOn(&run_cli_tests.step);
    }

    // Zig ABI consumer tests linked against the Rust provider static archive.
    {
        const abi_hdr = b.addWriteFiles().add("fr_abi_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "firmware_report.h"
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

        const abi_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        abi_test_mod.addImport("c", abi_t.mod);
        abi_test_mod.addObjectFile(rust_archive);
        linkRustRuntimeLibs(target, abi_test_mod);
        const abi_test_exe = b.addTest(.{
            .name = "test_firmware_report_abi",
            .root_module = abi_test_mod,
        });
        const run_abi_tests = b.addRunArtifact(abi_test_exe);
        ra8_build.configureHostTestRun(b, test_step, abi_test_exe, run_abi_tests);
        test_step.dependOn(&run_abi_tests.step);
    }

    // Rust crate unit, FFI, and CLI integration tests.
    {
        const cargo_test_target = b.root.joinString(b.allocator, ".zig-cache/cargo-test-target") catch @panic("OOM");
        const cargo_test = b.addSystemCommand(&.{
            "sh",
            "-c",
            "c_dir=\"$(cd \"$(dirname \"$1\")\" && pwd)\"; shift; FIRMWARE_REPORT_C_LIB_DIR=\"$c_dir\" exec \"$@\"",
            "_",
        });
        cargo_test.setName("cargo test firmware_report");
        cargo_test.addArtifactArg(c_lib);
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

    // CLI contract tests matching tests/check_cli.cmake.
    {
        const fixture = b.addWriteFiles().add("cli_fixture.bin", "hello");
        const cli_ok = std.Build.Step.Run.create(b, "cli firmware_report success");
        cli_ok.addFileArg(built_bin);
        cli_ok.addFileArg(fixture);
        cli_ok.expectStdOutEqual("bytes=5\nzero=0\nerased=0\nfnv1a64=a430d84680aabd0b\n");
        test_step.dependOn(&cli_ok.step);

        const cli_usage = std.Build.Step.Run.create(b, "cli firmware_report usage");
        cli_usage.addFileArg(built_bin);
        cli_usage.expectExitCode(2);
        cli_usage.expectStdErrEqual("usage: firmware_report <firmware-image>\n");
        test_step.dependOn(&cli_usage.step);

        const cli_missing = std.Build.Step.Run.create(b, "cli firmware_report missing");
        cli_missing.addFileArg(built_bin);
        cli_missing.addArg("does-not-exist.bin");
        cli_missing.expectExitCode(2);
        cli_missing.expectStdErrEqual("firmware_report: cannot open input\n");
        test_step.dependOn(&cli_missing.step);
    }
}
