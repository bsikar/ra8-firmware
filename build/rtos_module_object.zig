//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMOD relocatable module builder for `fw_rtos` (`RA8FW-1621`).
//! Compiles a Zig module root via Zig's native ARMv8-M LLVM backend +
//! `zig cc -fropi -frwpi` (PC-relative code/rodata, `r9` static-base data),
//! links via `zig ld.lld` against `libs/os/fw_rtos/ld/rtos_module.ld` with
//! `--emit-relocs`, and packs it into an `.rmod` binary using `module_pack`.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const lld_toolchain = @import("lld_toolchain.zig");
const target = @import("rtos_module_target.zig");
const table = @import("../tools/check_rtos_module_relocs/src/table.zig");

const tool_dir = "tools/check_rtos_module_relocs/src/";

pub const entry_symbol = "demo_module_start";
pub const linker_script = "libs/os/fw_rtos/ld/rtos_module.ld";

pub const link_flags = [_][]const u8{
    "-e",
    entry_symbol,
    "-u",
    "__rtos_rebase_start__",
    "--gc-sections",
    "-z",
    "noexecstack",
    "--no-check-sections",
    "--emit-relocs",
};

pub const Core = target.Core;

pub const Context = struct {
    core: Core,
    lld: lld_toolchain.Config,
};

pub fn object(
    b: *std.Build,
    ctx: Context,
    name: []const u8,
    root: *std.Build.Module,
) std.Build.LazyPath {
    const emitted = b.addObject(.{
        .name = name,
        .root_module = root,
        .use_llvm = true,
    });
    const relro = b.addRunArtifact(hostTool(b, "rwpi_relro", "rwpi_relro_main.zig"));
    relro.addFileArg(emitted.getEmittedLlvmIr());
    const ir_out = relro.addOutputFileArg(b.fmt("{s}_rwpi.ll", .{name}));

    const cc = b.addSystemCommand(&.{ b.graph.zig_exe, "cc" });
    cc.addArgs(&target.ropi_rwpi_flags);
    cc.addArg(ctx.core.cpuTargetArg());
    cc.addArg("-c");
    cc.addFileArg(ir_out);
    cc.addArg("-o");
    return cc.addOutputFileArg(b.fmt("{s}.o", .{name}));
}

fn modFor(b: *std.Build, core: Core, source: []const u8) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path(source),
        .target = b.resolveTargetQuery(core.zigQuery()),
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
}

pub fn rootModule(b: *std.Build, core: Core, source: []const u8) *std.Build.Module {
    const root = modFor(b, core, source);
    root.addImport("fw_rpc", workspace.dependency(b, "fw_rpc", .{}).module("fw_rpc"));
    root.addImport("fw_rpc_rtos", workspace.dependency(b, "fw_rpc_rtos", .{}).module("fw_rpc_rtos"));
    root.addImport("fw_rtos", b.createModule(.{
        .root_source_file = b.path("libs/os/fw_rtos/src/root.zig"),
        .target = b.resolveTargetQuery(core.zigQuery()),
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    }));
    return root;
}

fn assemble(
    b: *std.Build,
    ctx: Context,
    source: std.Build.LazyPath,
    name: []const u8,
) std.Build.LazyPath {
    const run = b.addSystemCommand(&.{ b.graph.zig_exe, "cc" });
    run.addArgs(&.{ "-target", "thumb-freestanding-eabihf" });
    run.addArg(ctx.core.cpuTargetArg());
    run.addArg("-c");
    run.addFileArg(source);
    run.addArg("-o");
    return run.addOutputFileArg(name);
}

fn hostTool(b: *std.Build, name: []const u8, main: []const u8) *std.Build.Step.Compile {
    return b.addExecutable(.{
        .name = name,
        .root_module = b.createModule(.{
            .root_source_file = b.path(b.fmt("{s}{s}", .{ tool_dir, main })),
            .target = b.graph.host,
        }),
    });
}

pub fn checker(b: *std.Build) *std.Build.Step.Compile {
    return hostTool(b, "check_rtos_module_relocs", "main.zig");
}

pub fn modulePacker(b: *std.Build) *std.Build.Step.Compile {
    const rtos_mod = b.createModule(.{
        .root_source_file = b.path("libs/os/fw_rtos/src/root.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const mod = b.createModule(.{
        .root_source_file = b.path("libs/os/fw_rtos/src/module_pack.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    mod.addImport("fw_rtos", rtos_mod);
    return b.addExecutable(.{
        .name = "module_pack",
        .root_module = mod,
    });
}

fn emptyTable(b: *std.Build) std.Build.LazyPath {
    var text: std.Io.Writer.Allocating = .init(b.allocator);
    table.write(&text.writer, &.{}, null) catch @panic("OOM");
    return b.addWriteFiles().add("rtos_rebase_empty.s", text.written());
}

fn tableFor(b: *std.Build, first: std.Build.LazyPath, leave_out: ?usize) std.Build.LazyPath {
    const run = b.addRunArtifact(hostTool(b, "gen_rtos_rebase_table", "gen_main.zig"));
    run.addFileArg(first);
    const out = run.addOutputFileArg("rtos_rebase.s");
    if (leave_out) |index| run.addArg(b.fmt("--leave-out={d}", .{index}));
    return out;
}

fn linkRaw(
    b: *std.Build,
    ctx: Context,
    name: []const u8,
    entry: std.Build.LazyPath,
    extra_obj: ?std.Build.LazyPath,
) std.Build.LazyPath {
    const run = b.addSystemCommand(&.{ b.graph.zig_exe, "ld.lld" });
    run.addArgs(&link_flags);
    run.addPrefixedFileArg("-T", b.path(linker_script));
    run.addArg("-o");
    const elf = run.addOutputFileArg(b.fmt("{s}.elf", .{name}));
    run.addFileArg(entry);
    if (extra_obj) |obj| run.addFileArg(obj);
    run.addFileArg(ctx.lld.compilerRt(ctx.core.rtCpu()));
    return elf;
}

pub fn link(
    b: *std.Build,
    ctx: Context,
    name: []const u8,
    entry: std.Build.LazyPath,
    leave_out: ?usize,
    stack_size: ?u32,
) std.Build.LazyPath {
    _ = stack_size;
    if (leave_out != null) {
        const first = linkRaw(b, ctx, b.fmt("{s}_first", .{name}), entry, assemble(b, ctx, emptyTable(b), "rtos_rebase_empty.o"));
        return linkRaw(b, ctx, name, entry, assemble(b, ctx, tableFor(b, first, leave_out), "rtos_rebase.o"));
    }
    return linkRaw(b, ctx, name, entry, null);
}

pub fn linkProbe(
    b: *std.Build,
    ctx: Context,
    name: []const u8,
    entry: std.Build.LazyPath,
    leave_out: ?usize,
) std.Build.LazyPath {
    const first = linkRaw(b, ctx, b.fmt("{s}_first", .{name}), entry, assemble(b, ctx, emptyTable(b), "rtos_rebase_empty.o"));
    return linkRaw(b, ctx, name, entry, assemble(b, ctx, tableFor(b, first, leave_out), "rtos_rebase.o"));
}

pub fn packModule(
    b: *std.Build,
    elf: std.Build.LazyPath,
    out_name: []const u8,
    stack_size: ?u32,
    use_fp: bool,
) std.Build.LazyPath {
    const run = b.addRunArtifact(modulePacker(b));
    run.addFileArg(elf);
    const out = run.addOutputFileArg(out_name);
    if (stack_size) |sz| run.addArg(b.fmt("--stack={d}", .{sz}));
    if (use_fp) run.addArg("--use-fp");
    return out;
}
