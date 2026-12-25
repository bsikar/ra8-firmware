//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_os_audio`: pure-Zig Cortex-M33 (`cpu1`) always-running
//! audiophile Audio Daemon, typed `fw_rpc` wire protocol, real `fw_audio` DSP
//! pipeline backend, WAV/DSD/DoP & FLAC/MP3/AAC/Opus decoders, ID3v2/FLAC/CUE
//! metadata parsers, TLV320ADC5120 WAV recorder, dual-oscillator clock bank
//! switcher, DC-offset/underrun watchdog, hardware-sink adapter, lock-free
//! mini-player snapshot channel, and `fw_os` `AudioClient` wrapper.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const fw_rpc_dep = b.dependency("fw_rpc", .{});
    const fw_rpc_mod = fw_rpc_dep.module("fw_rpc");

    const fw_audio_dep = b.dependency("fw_audio", .{});
    const fw_audio_dsp_mod = b.createModule(.{
        .root_source_file = fw_audio_dep.path("src/dsp/root.zig"),
    });
    const fw_audio_lossless_mod = b.createModule(.{
        .root_source_file = fw_audio_dep.path("src/lossless/root.zig"),
    });
    const fw_audio_lossy_mod = b.createModule(.{
        .root_source_file = fw_audio_dep.path("src/lossy/root.zig"),
    });
    const fw_audio_lossy_vectors_mod = b.createModule(.{
        .root_source_file = fw_audio_dep.path("tests/lossy/real_vectors.zig"),
    });

    const core_imports = [_]std.Build.Module.Import{
        .{ .name = "fw_rpc", .module = fw_rpc_mod },
        .{ .name = "fw_audio_dsp", .module = fw_audio_dsp_mod },
        .{ .name = "fw_audio_lossless", .module = fw_audio_lossless_mod },
        .{ .name = "fw_audio_lossy", .module = fw_audio_lossy_mod },
    };

    const module = b.addModule("fw_os_audio", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &core_imports,
    });

    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run Zig fw_os_audio host unit tests");

    const unit_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &core_imports,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = unit_module })).step);

    const test_roots = [_][]const u8{
        "tests/protocol_test.zig",
        "tests/queue_test.zig",
        "tests/routing_test.zig",
        "tests/daemon_client_test.zig",
        "tests/dsp_pipeline_test.zig",
        "tests/media_recorder_test.zig",
        "tests/phase4_test.zig",
        "tests/phase5_test.zig",
    };
    for (test_roots) |root| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "fw_os_audio", .module = module },
                .{ .name = "fw_rpc", .module = fw_rpc_mod },
                .{ .name = "fw_audio_dsp", .module = fw_audio_dsp_mod },
                .{ .name = "fw_audio_lossless", .module = fw_audio_lossless_mod },
                .{ .name = "fw_audio_lossy", .module = fw_audio_lossy_mod },
                .{ .name = "fw_audio_lossy_vectors", .module = fw_audio_lossy_vectors_mod },
            },
        });
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }

    // Freestanding Cortex-M33 (`cpu1`) compile check to guarantee zero host/OS
    // dependencies and zero dynamic allocation across all modules.
    const m33_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m33 },
    });
    const m33_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m33_target,
        .optimize = .ReleaseSmall,
        .imports = &core_imports,
    });
    const m33_obj = b.addObject(.{
        .name = "fw_os_audio_m33_check",
        .root_module = m33_mod,
    });
    const check_m33_step = b.step("check-m33", "Compile-check fw_os_audio for freestanding Cortex-M33");
    check_m33_step.dependOn(&m33_obj.step);
}
