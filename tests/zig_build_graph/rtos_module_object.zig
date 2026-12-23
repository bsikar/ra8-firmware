//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RMOD relocatable module builder for `fw_rtos` (`RA8FW-1621`).
//! Compiles a Zig module root through Zig's C backend + ARM GCC (`-fpic`
//! with `r9` GOT base), links once against `libs/fw_rtos/ld/rtos_module.ld`
//! with `--emit-relocs`, and packs it into an `.rmod` binary using `module_pack`.

const std = @import("std");
const workspace = @import("workspace/all.zig");
const middleware = @import("middleware.zig");
const pkg_path = @import("pkg_path.zig");
const runtime = @import("rtos_module_rt.zig");
const target = @import("rtos_module_target.zig");
const table = @import("../../tools/check_rtos_module_relocs/src/table.zig");

const tool_dir = "tools/check_rtos_module_relocs/src/";

pub const entry_symbol = "demo_module_start";
pub const linker_script = "libs/fw_rtos/ld/rtos_module.ld";

pub const link_flags = [_][]const u8{
    "-nostdlib",
    "-nostartfiles",
    "-Wl,-e," ++ entry_symbol,
    "-Wl,-z,noexecstack",
    "-Wl,--no-warn-rwx-segments",
    "-Wl,--emit-relocs",
};

pub const Gnu = target.Gnu;
pub const Core = target.Core;

pub const Context = struct {
    gnu: Gnu,
    core: Core,
    base: middleware.Toolchain,
    link_with_lld: bool = false,
};

pub fn object(
    b: *std.Build,
    ctx: Context,
    name: []const u8,
    root: *std.Build.Module,
) std.Build.LazyPath {
    return compile(b, ctx, name, root, &.{});
}

fn compile(
    b: *std.Build,
    ctx: Context,
    name: []const u8,
    root: *std.Build.Module,
    extra_flags: []const []const u8,
) std.Build.LazyPath {
    const emitted = b.addObject(.{ .name = name, .root_module = root });
    const gcc = b.addSystemCommand(&.{ctx.gnu.gcc});
    gcc.addArgs(ctx.core.cpuFlags());
    gcc.addArgs(&target.c_flags);
    gcc.addArgs(&target.pic_flags);
    gcc.addArgs(extra_flags);
    gcc.addPrefixedDirectoryArg("-I", std.Build.LazyPath.zig_lib);
    gcc.addArg("-c");
    gcc.addFileArg(emitted.getEmittedBin());
    gcc.addArg("-o");
    return gcc.addOutputFileArg(b.fmt("{s}.o", .{name}));
}

fn cModule(b: *std.Build, core: Core, source: []const u8) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = b.path(source),
        .target = b.resolveTargetQuery(core.zigQuery()),
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    });
}

pub fn rootModule(b: *std.Build, core: Core, source: []const u8) *std.Build.Module {
    const root = cModule(b, core, source);
    root.addImport("fw_rpc", workspace.dependency(b, "fw_rpc", .{}).module("fw_rpc"));
    root.addImport("fw_rpc_rtos", workspace.dependency(b, "fw_rpc_rtos", .{}).module("fw_rpc_rtos"));
    root.addImport("fw_rtos", b.createModule(.{
        .root_source_file = b.path("libs/fw_rtos/src/root.zig"),
        .target = b.resolveTargetQuery(core.zigQuery()),
        .optimize = .ReleaseSmall,
        .unwind_tables = .none,
    }));
    return root;
}

fn memoryRoutines(b: *std.Build, ctx: Context) std.Build.LazyPath {
    const root = cModule(b, ctx.core, "tests/zig_build_graph/rtos_module_rt.zig");
    return compile(b, ctx, "rtos_module_rt", root, &runtime.gcc_flags);
}

fn assemble(
    b: *std.Build,
    ctx: Context,
    source: std.Build.LazyPath,
    name: []const u8,
) std.Build.LazyPath {
    const run = b.addSystemCommand(&.{ctx.gnu.gcc});
    run.addArgs(ctx.core.cpuFlags());
    run.addArgs(&target.pic_flags);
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
        .root_source_file = b.path("libs/fw_rtos/src/root.zig"),
        .target = b.graph.host,
        .optimize = .ReleaseFast,
    });
    const mod = b.createModule(.{
        .root_source_file = b.path("libs/fw_rtos/src/module_pack.zig"),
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
    memory: std.Build.LazyPath,
    extra_obj: ?std.Build.LazyPath,
) std.Build.LazyPath {
    const run = if (ctx.link_with_lld) blk: {
        const r = b.addSystemCommand(&.{ b.graph.zig_exe, "ld.lld" });
        r.addArgs(&.{ "-e", entry_symbol, "-z", "noexecstack", "--no-check-sections", "--emit-relocs" });
        break :blk r;
    } else blk: {
        const r = b.addSystemCommand(&.{ctx.gnu.gcc});
        r.addArgs(ctx.core.cpuFlags());
        r.addArgs(&link_flags);
        break :blk r;
    };
    run.addPrefixedFileArg("-T", pkg_path.lazy(b, linker_script));
    run.addArg("-o");
    const elf = run.addOutputFileArg(b.fmt("{s}.elf", .{name}));
    run.addFileArg(entry);
    run.addFileArg(memory);
    if (extra_obj) |obj| run.addFileArg(obj);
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
    const memory = memoryRoutines(b, ctx);
    if (leave_out != null) {
        const first = linkRaw(b, ctx, b.fmt("{s}_first", .{name}), entry, memory, assemble(b, ctx, emptyTable(b), "rtos_rebase_empty.o"));
        return linkRaw(b, ctx, name, entry, memory, assemble(b, ctx, tableFor(b, first, leave_out), "rtos_rebase.o"));
    }
    return linkRaw(b, ctx, name, entry, memory, null);
}

pub fn linkProbe(
    b: *std.Build,
    ctx: Context,
    name: []const u8,
    entry: std.Build.LazyPath,
    leave_out: ?usize,
) std.Build.LazyPath {
    const memory = memoryRoutines(b, ctx);
    const first = linkRaw(b, ctx, b.fmt("{s}_first", .{name}), entry, memory, assemble(b, ctx, emptyTable(b), "rtos_rebase_empty.o"));
    return linkRaw(b, ctx, name, entry, memory, assemble(b, ctx, tableFor(b, first, leave_out), "rtos_rebase.o"));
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
