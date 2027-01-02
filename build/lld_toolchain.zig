//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig + LLD linker (`zig ld.lld`), archiver (`zig ar`), `compiler_rt`,
//! and Zig `elf_tool` helpers for ARM Cortex-M85 / Cortex-M33 firmware builds.

const std = @import("std");

pub const OptOverride = enum { default, og, os, oz };
pub const Cpu = enum { cortex_m85, cortex_m33 };

pub const Config = struct {
    compiler_rt_m85: std.Build.LazyPath,
    compiler_rt_m33: std.Build.LazyPath,
    elf_tool: *std.Build.Step.Compile,
    opt_override: OptOverride = .default,

    pub fn compilerRt(self: Config, cpu: Cpu) std.Build.LazyPath {
        return switch (cpu) {
            .cortex_m85 => self.compiler_rt_m85,
            .cortex_m33 => self.compiler_rt_m33,
        };
    }
};

pub fn cpuForFlags(flags: []const []const u8) Cpu {
    var cpu: Cpu = .cortex_m85;
    for (flags) |flag| {
        if (std.mem.eql(u8, flag, "-mcpu=cortex-m33")) cpu = .cortex_m33;
        if (std.mem.eql(u8, flag, "-mcpu=cortex-m85")) cpu = .cortex_m85;
    }
    return cpu;
}

pub fn cpuTargetArg(cpu: Cpu) []const u8 {
    return switch (cpu) {
        .cortex_m85 => "-mcpu=cortex_m85+fp_armv8d16sp-lob",
        .cortex_m33 => "-mcpu=cortex_m33+fp_armv8d16sp",
    };
}

fn buildCompilerRt(b: *std.Build, cpu: Cpu) std.Build.LazyPath {
    const run = b.addSystemCommand(&.{
        b.graph.zig_exe,
        "build-lib",
        "-target",
        "thumb-freestanding-eabihf",
        cpuTargetArg(cpu),
        "-O",
        "ReleaseSmall",
        "-ffunction-sections",
        "-fdata-sections",
        "-fno-unwind-tables",
        "-fcompiler-rt",
    });
    run.addFileArg(std.Build.LazyPath.zig_lib.path(b, "compiler_rt.zig"));
    run.addArgs(&.{ "--name", "compiler_rt" });
    return run.addPrefixedOutputFileArg("-femit-bin=", b.fmt("libcompiler_rt_{s}.a", .{@tagName(cpu)}));
}

pub fn init(b: *std.Build, opt_override: OptOverride) Config {
    const elf_tool = b.addExecutable(.{
        .name = "elf_tool",
        .root_module = b.createModule(.{
            .root_source_file = b.path("build/elf_tool.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
    return .{
        .compiler_rt_m85 = buildCompilerRt(b, .cortex_m85),
        .compiler_rt_m33 = buildCompilerRt(b, .cortex_m33),
        .elf_tool = elf_tool,
        .opt_override = opt_override,
    };
}

pub fn startAr(b: *std.Build) *std.Build.Step.Run {
    return b.addSystemCommand(&.{ b.graph.zig_exe, "ar", "rcs" });
}

pub fn startLink(b: *std.Build) *std.Build.Step.Run {
    return b.addSystemCommand(&.{ b.graph.zig_exe, "ld.lld" });
}

pub fn skipDriverFlagOnLld(arg: []const u8) bool {
    return std.mem.startsWith(u8, arg, "-mcpu=") or
        std.mem.eql(u8, arg, "-mthumb") or
        std.mem.startsWith(u8, arg, "-mfloat-abi=") or
        std.mem.startsWith(u8, arg, "-mfpu=") or
        std.mem.eql(u8, arg, "-fdata-sections") or
        std.mem.eql(u8, arg, "-ffunction-sections") or
        std.mem.startsWith(u8, arg, "-O") or
        std.mem.startsWith(u8, arg, "-g") or
        std.mem.startsWith(u8, arg, "-D") or
        std.mem.eql(u8, arg, "-nostdlib") or
        std.mem.eql(u8, arg, "-nostartfiles") or
        std.mem.eql(u8, arg, "-mcmse") or
        std.mem.eql(u8, arg, "-ffreestanding") or
        std.mem.eql(u8, arg, "-fno-builtin") or
        std.mem.eql(u8, arg, "-fshort-enums");
}

pub fn addLinkArgs(run: *std.Build.Step.Run, args: []const []const u8) void {
    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "-Wl,")) {
            var it = std.mem.splitScalar(u8, arg[4..], ',');
            while (it.next()) |part| {
                if (part.len > 0) run.addArg(part);
            }
            continue;
        }
        if (skipDriverFlagOnLld(arg)) continue;
        run.addArg(arg);
    }
}

pub fn mapPrefix() []const u8 {
    return "--Map=";
}

pub fn outImplibPrefix() []const u8 {
    return "--out-implib=";
}

pub fn addRuntimeLib(run: *std.Build.Step.Run, cfg: Config, cpu: Cpu) void {
    run.addFileArg(cfg.compilerRt(cpu));
}

pub fn finalizeElf(
    b: *std.Build,
    cfg: Config,
    raw_elf: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    const run = b.addRunArtifact(cfg.elf_tool);
    run.addArg("strip-empty-opt");
    run.addFileArg(raw_elf);
    return run.addOutputFileArg(output_name);
}

pub fn objcopyTo(
    b: *std.Build,
    cfg: Config,
    format: []const u8,
    remove_sections: []const []const u8,
    elf: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    const sub = if (std.mem.eql(u8, format, "ihex")) "ihex" else "bin";
    const run = b.addRunArtifact(cfg.elf_tool);
    run.addArg(sub);
    for (remove_sections) |pat| run.addArg(b.fmt("--remove-section={s}", .{pat}));
    run.addFileArg(elf);
    return run.addOutputFileArg(output_name);
}

pub fn packBinaryObject(
    b: *std.Build,
    cfg: Config,
    section_name: []const u8,
    bin: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    const run = b.addRunArtifact(cfg.elf_tool);
    run.addArgs(&.{ "pack", b.fmt("--section={s}", .{section_name}) });
    run.addFileArg(bin);
    return run.addOutputFileArg(output_name);
}

pub fn reportSize(
    b: *std.Build,
    cfg: Config,
    step: *std.Build.Step,
    elf: std.Build.LazyPath,
) void {
    const run = b.addRunArtifact(cfg.elf_tool);
    run.addArg("size");
    run.addFileArg(elf);
    step.dependOn(&run.step);
}
