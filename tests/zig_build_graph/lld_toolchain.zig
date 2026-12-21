//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Opt-in `zig cc` / `zig c++` / `zig ar` / `zig ld.lld` + Zig `compiler_rt`
//! driver helpers for ARM cross targets (`-Dtoolchain=zigcc`).

const std = @import("std");

pub const Toolchain = enum { gcc, zigcc };
pub const OptOverride = enum { default, og, os, oz };
pub const Cpu = enum { cortex_m85, cortex_m33 };

pub const Config = struct {
    sysroot_inc: ?[]const u8 = null,
    cxx_incs: []const []const u8,
    compiler_rt_m85: std.Build.LazyPath,
    compiler_rt_m33: std.Build.LazyPath,
    libm_path: []const u8 = "",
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
        // Disable Armv8.1-M low-overhead loops (-lob): Clang emits `le`
        // instructions that ra8_emulator does not yet decode (RA8FW-1513).
        .cortex_m85 => "-mcpu=cortex_m85+fp_armv8d16sp-lob",
        .cortex_m33 => "-mcpu=cortex_m33+fp_armv8d16sp",
    };
}

pub fn isAsmSource(path: []const u8) bool {
    return std.mem.endsWith(u8, path, ".S") or std.mem.endsWith(u8, path, ".s");
}

pub fn isCxxSource(path: []const u8) bool {
    return std.mem.endsWith(u8, path, ".cc") or
        std.mem.endsWith(u8, path, ".cpp") or
        std.mem.endsWith(u8, path, ".cxx");
}

fn findCxxIncludeDirs(b: *std.Build, sysroot_inc: []const u8) []const []const u8 {
    const cxx_root = b.pathJoin(&.{ sysroot_inc, "c++" });
    var dir = std.Io.Dir.openDirAbsolute(b.graph.io, cxx_root, .{ .iterate = true }) catch return &.{};
    defer dir.close(b.graph.io);
    var it = dir.iterate();
    while (it.next(b.graph.io) catch null) |entry| {
        if (entry.kind == .directory) {
            const ver_dir = b.pathJoin(&.{ cxx_root, entry.name });
            const arch_dir = b.pathJoin(&.{ ver_dir, "arm-none-eabi" });
            return b.allocator.dupe([]const u8, &.{ ver_dir, arch_dir }) catch @panic("OOM");
        }
    }
    return &.{};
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

pub fn init(b: *std.Build, gcc_path: ?[]const u8, opt_override: OptOverride) Config {
    var sysroot_inc: ?[]const u8 = null;
    var cxx_incs: []const []const u8 = &.{};
    var libm_path: []const u8 = "";
    if (gcc_path) |gcc| {
        var code: u8 = 0;
        const raw = b.runAllowFail(&.{ gcc, "-print-sysroot" }, &code, .ignore) catch "";
        const sysroot = std.mem.trim(u8, raw, " \r\n");
        if (sysroot.len > 0) {
            const inc = b.pathJoin(&.{ sysroot, "include" });
            sysroot_inc = inc;
            cxx_incs = findCxxIncludeDirs(b, inc);
        }
        var libm_code: u8 = 0;
        const raw_libm = b.runAllowFail(&.{
            gcc,
            "-mcpu=cortex-m85",
            "-mthumb",
            "-mfloat-abi=hard",
            "-mfpu=fpv5-sp-d16",
            "-print-file-name=libm.a",
        }, &libm_code, .ignore) catch "";
        const libm_trimmed = std.mem.trim(u8, raw_libm, " \r\n");
        if (std.fs.path.isAbsolute(libm_trimmed)) libm_path = libm_trimmed;
    }
    const elf_tool = b.addExecutable(.{
        .name = "elf_tool",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/zig_build_graph/elf_tool.zig"),
            .target = b.graph.host,
            .optimize = .ReleaseSafe,
        }),
    });
    return .{
        .sysroot_inc = sysroot_inc,
        .cxx_incs = cxx_incs,
        .compiler_rt_m85 = buildCompilerRt(b, .cortex_m85),
        .compiler_rt_m33 = buildCompilerRt(b, .cortex_m33),
        .libm_path = libm_path,
        .elf_tool = elf_tool,
        .opt_override = opt_override,
    };
}

pub fn startCompile(
    b: *std.Build,
    zigcc: ?Config,
    gcc_fallback: []const u8,
    cpu: Cpu,
    is_cxx: bool,
    is_asm: bool,
) *std.Build.Step.Run {
    const cfg = zigcc orelse return b.addSystemCommand(&.{gcc_fallback});
    const run = b.addSystemCommand(&.{
        b.graph.zig_exe,
        if (is_cxx) "c++" else "cc",
        "--target=thumb-freestanding-eabihf",
        cpuTargetArg(cpu),
        "-fno-sanitize=undefined",
    });
    if (!is_asm) {
        run.addArg("-fstack-size-section");
        run.addArg("-fno-unwind-tables");
        run.addArg("-fno-asynchronous-unwind-tables");
    }
    if (is_cxx) {
        run.addArg("-fhosted");
        for (cfg.cxx_incs) |inc| {
            run.addArg("-isystem");
            run.addArg(inc);
        }
    }
    if (cfg.sysroot_inc) |inc| {
        run.addArg("-isystem");
        run.addArg(inc);
    }
    return run;
}

const gcc_only_warnings = [_][]const u8{
    "-Wduplicated-branches",
    "-Wno-duplicated-branches",
    "-Wduplicated-cond",
    "-Wno-duplicated-cond",
    "-Wformat-overflow=2",
    "-Wno-format-overflow",
    "-Wformat-truncation=2",
    "-Wno-format-truncation",
    "-Wlogical-op",
    "-Wno-logical-op",
};

fn isGccOnlyWarning(flag: []const u8) bool {
    for (gcc_only_warnings) |w| if (std.mem.eql(u8, flag, w)) return true;
    return false;
}

fn effectiveOptArg(opt_override: OptOverride, arg: []const u8) []const u8 {
    const is_opt = std.mem.eql(u8, arg, "-O0") or std.mem.eql(u8, arg, "-Og") or std.mem.eql(u8, arg, "-Os");
    if (!is_opt) return arg;
    return switch (opt_override) {
        // Release stays -Os; Debug and RelWithDebInfo use -Oz because clang -Og overflows tight bootloaders (RA8FW-1508).
        .default => if (std.mem.eql(u8, arg, "-Os")) "-Os" else "-Oz",
        .og => arg,
        .os => "-Os",
        .oz => "-Oz",
    };
}

pub fn addCompileArgs(
    b: *std.Build,
    run: *std.Build.Step.Run,
    zigcc: ?Config,
    is_asm: bool,
    is_cxx: bool,
    args: []const []const u8,
) void {
    const cfg = zigcc orelse {
        run.addArgs(args);
        return;
    };
    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "-mcpu=") or
            std.mem.eql(u8, arg, "-mthumb") or
            std.mem.eql(u8, arg, "-mfloat-abi=hard") or
            std.mem.eql(u8, arg, "-mfpu=fpv5-sp-d16"))
        {
            continue;
        }
        if (isGccOnlyWarning(arg) or std.mem.eql(u8, arg, "-fstack-usage")) continue;
        if (std.mem.startsWith(u8, arg, "-Wstack-usage=")) {
            if (!is_asm) {
                const limit = arg["-Wstack-usage=".len..];
                run.addArg(b.fmt("-Wframe-larger-than={s}", .{limit}));
            }
            continue;
        }
        if (std.mem.eql(u8, arg, "-Wno-stack-usage")) {
            if (!is_asm) run.addArg("-Wno-frame-larger-than");
            continue;
        }
        if (std.mem.eql(u8, arg, "-Wno-discarded-qualifiers")) {
            if (!is_asm) {
                run.addArg("-Wno-incompatible-pointer-types-discards-qualifiers");
                run.addArg("-Wno-ignored-qualifiers");
            }
            continue;
        }
        if (is_asm and (std.mem.startsWith(u8, arg, "-W") or
            std.mem.startsWith(u8, arg, "-O") or
            std.mem.startsWith(u8, arg, "-std=") or
            std.mem.eql(u8, arg, "-fdata-sections") or
            std.mem.eql(u8, arg, "-ffunction-sections") or
            std.mem.eql(u8, arg, "-ffreestanding") or
            std.mem.eql(u8, arg, "-fshort-enums")))
        {
            continue;
        }
        run.addArg(effectiveOptArg(cfg.opt_override, arg));
    }
    if (is_cxx) {
        for (args) |arg| {
            if (std.mem.eql(u8, arg, "-Wformat=2")) {
                run.addArg("-Wno-double-promotion");
                run.addArg("-Wno-missing-format-attribute");
                run.addArg("-Wno-format-nonliteral");
                break;
            }
        }
    }
}

pub fn startAr(b: *std.Build, zigcc: ?Config, ar_fallback: []const u8) *std.Build.Step.Run {
    if (zigcc != null or ar_fallback.len == 0) return b.addSystemCommand(&.{ b.graph.zig_exe, "ar", "rcs" });
    return b.addSystemCommand(&.{ ar_fallback, "rcs" });
}

pub fn startLink(b: *std.Build, zigcc: ?Config, gcc_fallback: []const u8) *std.Build.Step.Run {
    if (zigcc != null) return b.addSystemCommand(&.{ b.graph.zig_exe, "ld.lld" });
    return b.addSystemCommand(&.{gcc_fallback});
}

fn skipDriverFlagOnLld(arg: []const u8) bool {
    return std.mem.eql(u8, arg, "-nostdlib") or
        std.mem.eql(u8, arg, "-nostartfiles") or
        std.mem.eql(u8, arg, "-mcmse") or
        std.mem.eql(u8, arg, "-mthumb") or
        std.mem.eql(u8, arg, "-mfloat-abi=hard") or
        std.mem.eql(u8, arg, "-mfpu=fpv5-sp-d16") or
        std.mem.eql(u8, arg, "-fdata-sections") or
        std.mem.eql(u8, arg, "-ffunction-sections") or
        std.mem.eql(u8, arg, "-lgcc") or
        std.mem.eql(u8, arg, "--no-warn-rwx-segments") or
        std.mem.startsWith(u8, arg, "-mcpu=") or
        std.mem.startsWith(u8, arg, "-O") or
        std.mem.startsWith(u8, arg, "-g") or
        std.mem.startsWith(u8, arg, "-D");
}

pub fn addLinkArgs(run: *std.Build.Step.Run, zigcc: ?Config, args: []const []const u8) void {
    const cfg = zigcc orelse {
        run.addArgs(args);
        return;
    };
    for (args) |arg| {
        if (std.mem.startsWith(u8, arg, "-Wl,")) {
            var it = std.mem.splitScalar(u8, arg["-Wl,".len..], ',');
            while (it.next()) |part| {
                if (part.len != 0) run.addArg(part);
            }
            continue;
        }
        if (std.mem.eql(u8, arg, "-lm") and cfg.libm_path.len != 0) {
            run.addArg(cfg.libm_path);
            run.addFileArg(cfg.compiler_rt_m85);
            continue;
        }
        if (skipDriverFlagOnLld(arg)) continue;
        run.addArg(arg);
    }
}

pub fn mapPrefix(zigcc: ?Config) []const u8 {
    return if (zigcc != null) "--Map=" else "-Wl,--Map=";
}

pub fn outImplibPrefix(zigcc: ?Config) []const u8 {
    return if (zigcc != null) "--out-implib=" else "-Wl,--out-implib=";
}

pub fn addRuntimeLib(run: *std.Build.Step.Run, zigcc: ?Config, cpu: Cpu) void {
    if (zigcc) |cfg| {
        run.addFileArg(cfg.compilerRt(cpu));
    }
}

/// Remove empty `.option_setting*` sections and their spanning empty `PT_LOAD`
/// segments emitted by `ld.lld` so `ra8_emulator` and flashing tools agree
/// with GNU `ld` (RA8FW-1513). No-op on GCC links.
pub fn finalizeElf(
    b: *std.Build,
    zigcc: ?Config,
    raw_elf: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    const cfg = zigcc orelse return raw_elf;
    const run = b.addRunArtifact(cfg.elf_tool);
    run.addArg("strip-empty-opt");
    run.addFileArg(raw_elf);
    return run.addOutputFileArg(output_name);
}

/// Convert `elf` to `binary` or `ihex`, optionally removing matching sections.
/// Uses pure-Zig `elf_tool` under `-Dtoolchain=zigcc` (`RA8FW-1510`).
pub fn objcopyTo(
    b: *std.Build,
    zigcc: ?Config,
    objcopy_fallback: []const u8,
    format: []const u8,
    remove_sections: []const []const u8,
    elf: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    if (zigcc) |cfg| {
        const sub = if (std.mem.eql(u8, format, "ihex")) "ihex" else "bin";
        const run = b.addRunArtifact(cfg.elf_tool);
        run.addArg(sub);
        for (remove_sections) |pat| {
            run.addArg(b.fmt("--remove-section={s}", .{pat}));
        }
        run.addFileArg(elf);
        return run.addOutputFileArg(output_name);
    }
    const run = b.addSystemCommand(&.{objcopy_fallback});
    for (remove_sections) |pat| {
        run.addArg(b.fmt("--remove-section={s}", .{pat}));
    }
    run.addArgs(&.{ "-O", format });
    run.addFileArg(elf);
    return run.addOutputFileArg(output_name);
}

/// Pack a raw binary blob into an ARM ELF32 relocatable object in `section_name`.
pub fn packBinaryObject(
    b: *std.Build,
    zigcc: ?Config,
    objcopy_fallback: []const u8,
    section_name: []const u8,
    bin: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    if (zigcc) |cfg| {
        const run = b.addRunArtifact(cfg.elf_tool);
        run.addArgs(&.{ "pack", b.fmt("--section={s}", .{section_name}) });
        run.addFileArg(bin);
        return run.addOutputFileArg(output_name);
    }
    const run = b.addSystemCommand(&.{
        objcopy_fallback,
        "-I",
        "binary",
        "-O",
        "elf32-littlearm",
        "-B",
        "arm",
        "--rename-section",
        b.fmt(".data={s},alloc,load,readonly,contents", .{section_name}),
    });
    run.addFileArg(bin);
    return run.addOutputFileArg(output_name);
}

/// Strip named sections from a relocatable object.
pub fn stripSections(
    b: *std.Build,
    zigcc: ?Config,
    objcopy_fallback: []const u8,
    remove_sections: []const []const u8,
    in_obj: std.Build.LazyPath,
    output_name: []const u8,
) std.Build.LazyPath {
    if (zigcc) |cfg| {
        const run = b.addRunArtifact(cfg.elf_tool);
        run.addArg("strip");
        for (remove_sections) |sec| {
            run.addArg(b.fmt("--remove-section={s}", .{sec}));
        }
        run.addFileArg(in_obj);
        return run.addOutputFileArg(output_name);
    }
    const run = b.addSystemCommand(&.{objcopy_fallback});
    for (remove_sections) |sec| {
        run.addArgs(&.{ "-R", sec });
    }
    run.addFileArg(in_obj);
    return run.addOutputFileArg(output_name);
}

/// Print section sizes (`text`, `data`, `bss`) for `elf`.
pub fn reportSize(
    b: *std.Build,
    zigcc: ?Config,
    size_fallback: []const u8,
    step: *std.Build.Step,
    elf: std.Build.LazyPath,
) void {
    const run = if (zigcc) |cfg| blk: {
        const r = b.addRunArtifact(cfg.elf_tool);
        r.addArg("size");
        break :blk r;
    } else b.addSystemCommand(&.{size_fallback});
    run.addFileArg(elf);
    step.dependOn(&run.step);
}

test "cpuTargetArg enables fp_armv8d16sp for both Cortex-M cores and disables lob on M85" {
    try std.testing.expectEqualStrings("-mcpu=cortex_m85+fp_armv8d16sp-lob", cpuTargetArg(.cortex_m85));
    try std.testing.expectEqualStrings("-mcpu=cortex_m33+fp_armv8d16sp", cpuTargetArg(.cortex_m33));
    try std.testing.expectEqual(Cpu.cortex_m33, cpuForFlags(&.{ "-mcpu=cortex-m85", "-mcpu=cortex-m33" }));
}

test "skipDriverFlagOnLld filters GCC driver flags while keeping linker options" {
    try std.testing.expect(skipDriverFlagOnLld("-nostdlib"));
    try std.testing.expect(skipDriverFlagOnLld("-mcmse"));
    try std.testing.expect(!skipDriverFlagOnLld("-L/tmp/inc"));
    try std.testing.expect(!skipDriverFlagOnLld("-Tscript.ld"));
}

test "effectiveOptArg picks -Os for Release and -Oz for Debug/RelWithDebInfo by default" {
    try std.testing.expectEqualStrings("-Os", effectiveOptArg(.default, "-Os"));
    try std.testing.expectEqualStrings("-Oz", effectiveOptArg(.default, "-Og"));
    try std.testing.expectEqualStrings("-Oz", effectiveOptArg(.default, "-O0"));
    try std.testing.expectEqualStrings("-Og", effectiveOptArg(.og, "-Og"));
    try std.testing.expectEqualStrings("-Os", effectiveOptArg(.os, "-Og"));
    try std.testing.expectEqualStrings("-Oz", effectiveOptArg(.oz, "-Os"));
}
