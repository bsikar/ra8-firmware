//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `zig build rtos-module-check`: probes built as native Zig ARMv8-M RMOD
//! modules for both cores via rtos_module_object.zig and checked by
//! tools/check_rtos_module_relocs.

const std = @import("std");
const lld_toolchain = @import("lld_toolchain.zig");
const module_object = @import("rtos_module_object.zig");

pub const step_name = "rtos-module-check";
pub const step_description =
    "Build the native Zig RMOD module probes for both cores and check their data relocations";

/// One probe: a module whose start thread is the Zig in `source`.
pub const Probe = struct {
    name: []const u8,
    source: []const u8,
    /// A record to leave out of the rebase table, by its index.
    leave_out: ?usize = null,
    /// Whether the linked module is expected to pass the check.
    clean: bool,
    /// What the check's report must contain.
    expect: []const []const u8,
};

const probe_dir = "build/rtos_module_probes/";
const rpc_source = "examples/rtos_modules/mod_rpc_cpu1/src/module_start.zig";

pub const probes = [_]Probe{
    .{
        .name = "table",
        .source = probe_dir ++ "table.zig",
        .clean = true,
        .expect = &.{"word(s) of data hold an address, each one in the rebase records"},
    },
    .{
        .name = "plain",
        .source = probe_dir ++ "plain.zig",
        .clean = true,
        .expect = &.{"OK, no absolute relocation in a data section"},
    },
    .{
        .name = "table_short",
        .source = probe_dir ++ "table.zig",
        .leave_out = 0,
        .clean = false,
        .expect = &.{ ".data", "R_ARM_ABS32 -> ", "FAIL, 1 word(s)" },
    },
    .{
        .name = "rpc",
        .source = rpc_source,
        .clean = true,
        .expect = &.{"word(s) of data hold an address, each one in the rebase records"},
    },
    .{
        .name = "rpc_short",
        .source = rpc_source,
        .leave_out = 0,
        .clean = false,
        .expect = &.{ ".data", "R_ARM_ABS32 -> ", "FAIL, 1 word(s)" },
    },
};

pub const cores = [_]module_object.Core{ .cortex_m85, .cortex_m33 };

/// The exit status tools/check_rtos_module_relocs gives a module it fails.
const exit_findings = 1;

fn check(
    b: *std.Build,
    tool: *std.Build.Step.Compile,
    probe: Probe,
    elf: std.Build.LazyPath,
) *std.Build.Step {
    const run = b.addRunArtifact(tool);
    run.addFileArg(elf);
    run.expectExitCode(if (probe.clean) 0 else exit_findings);
    for (probe.expect) |text| run.addCheck(.{ .expect_stdout_match = text });
    return &run.step;
}

/// Hang every probe for every core off `step`: built, linked with LLD,
/// installed under `arm/`, packed, and checked.
pub fn add(
    b: *std.Build,
    step: *std.Build.Step,
    lld: lld_toolchain.Config,
) void {
    const tool = module_object.checker(b);
    for (cores) |core| {
        const ctx: module_object.Context = .{
            .core = core,
            .lld = lld,
        };
        for (probes) |probe| {
            const name = b.fmt("rtos_probe_{s}_{s}", .{ probe.name, core.suffix() });
            const root = module_object.rootModule(b, core, probe.source);
            const entry = module_object.object(b, ctx, name, root);
            const elf = module_object.linkProbe(b, ctx, name, entry, probe.leave_out);
            if (probe.clean) {
                const rmod = module_object.packModule(b, elf, b.fmt("{s}.rmod", .{name}), null, false);
                step.dependOn(&b.addInstallFileWithDir(rmod, .{ .custom = "arm" }, b.fmt("{s}.rmod", .{name})).step);
            }
            const install = b.addInstallFileWithDir(
                elf,
                .{ .custom = "arm" },
                b.fmt("{s}.elf", .{name}),
            );
            step.dependOn(&install.step);
            step.dependOn(check(b, tool, probe, elf));
        }
    }
}
