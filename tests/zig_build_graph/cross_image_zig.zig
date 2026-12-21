//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig compilation unit builders for ARM firmware images (`main.zig`, board boot
//! units, TrustZone NSC veneers).

const std = @import("std");
const workspace = @import("workspace/all.zig");
const app_table = @import("app_table.zig");
const arm_flags = @import("arm_flags.zig");
const cross_build = @import("cross_build.zig");
const cross_sources = @import("cross_sources.zig");
const device = @import("device.zig");
const lld_toolchain = @import("lld_toolchain.zig");
const CrossApp = app_table.CrossApp;

/// The app's Zig main as one relocatable M85 object. Unwind tables off, as
/// in fw_core's archive: an .ARM.exidx entry names __aeabi_unwind_cpp_pr0,
/// which the app's link does not resolve.
pub fn zigMain(
    b: *std.Build,
    app: CrossApp,
    root: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = b.path(b.pathJoin(&.{ app.dir, root })),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    // Generated Zig and library package modules sit outside the app's src/,
    // so they arrive by name.
    var has_rtos = false;
    for (app.zig_main_imports) |import| {
        if (std.mem.eql(u8, import.name, "fw_rtos")) has_rtos = true;
        const imp_mod = if (import.dep) |dep_name|
            workspace.dependency(b, dep_name, .{}).module(import.module.?)
        else
            b.createModule(.{
                .root_source_file = b.path(import.path.?),
                .target = target,
                .optimize = optimize,
                .unwind_tables = .none,
            });
        module.addImport(import.name, imp_mod);
    }
    if (!has_rtos) {
        module.addImport("fw_rtos", b.createModule(.{
            .root_source_file = b.path("libs/fw_rtos/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        }));
    }
    if (std.mem.eql(u8, app.name, "c6_fw_version")) {
        const c6proto_mod = b.createModule(.{
            .root_source_file = b.path("libs/fw_c6link/src/proto/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        const ra8_c6proto_mod = b.createModule(.{
            .root_source_file = b.path("libs/ra8_c6proto/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        const rpc_types_mod = b.createModule(.{
            .root_source_file = b.path("libs/ra8_c6proto/src/rpc_types.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        ra8_c6proto_mod.addImport("c6proto", c6proto_mod);
        ra8_c6proto_mod.addImport("rpc_types", rpc_types_mod);
        module.addImport("ra8_c6proto", ra8_c6proto_mod);
    }
    if (std.mem.eql(u8, app.name, "fw_reader_hil")) {
        module.addImport("fw_reader", b.createModule(.{
            .root_source_file = b.path("libs/fw_reader/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        }));
    }
    if (std.mem.eql(u8, app.name, "fw_sys_diag_hil")) {
        const fw_log_mod = b.createModule(.{
            .root_source_file = b.path("libs/fw_log/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        const fw_diag_mod = b.createModule(.{
            .root_source_file = b.path("libs/fw_diag/src/root.zig"),
            .target = target,
            .optimize = optimize,
            .unwind_tables = .none,
        });
        fw_diag_mod.addImport("fw_log", fw_log_mod);
        module.addImport("fw_log", fw_log_mod);
        module.addImport("fw_diag", fw_diag_mod);
    }
    if (std.mem.endsWith(u8, root, "font_fixture.zig")) {
        module.addAnonymousImport("ahem_ttf", .{ .root_source_file = b.path("tests/fixtures/ahem.ttf") });
    }
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(root) }),
        .root_module = module,
    });
    return object.getEmittedBin();
}

pub fn zigBootObject(
    b: *std.Build,
    app: CrossApp,
    unit: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = b.path(unit),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const options = b.addOptions();
    const values = cross_sources.bootOptions(app);
    const boot = @typeInfo(cross_sources.BootOptions).@"struct";
    inline for (boot.field_names, boot.field_types) |name, field_type| {
        options.addOption(field_type, name, @field(values, name));
    }
    module.addOptions("boot_options", options);
    const object = b.addObject(.{
        .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(unit) }),
        .root_module = module,
    });
    return object.getEmittedBin();
}

pub fn zigNscObject(
    b: *std.Build,
    app: CrossApp,
    nsc_opts: cross_sources.NscOptions,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const module = b.createModule(.{
        .root_source_file = b.path("libs/ra8_nsc/src/root.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
    });
    const options = b.addOptions();
    options.addOption(bool, "trust_zone", nsc_opts.trust_zone);
    options.addOption(bool, "app_uart_log", nsc_opts.app_uart_log);
    options.addOption(bool, "has_ek_ra8d2_panel", nsc_opts.has_ek_ra8d2_panel);
    options.addOption(bool, "full_nsc_surface", nsc_opts.full_nsc_surface);
    options.addOption([]const []const u8, "modules", nsc_opts.modules);
    module.addOptions("nsc_options", options);
    const dep_args: workspace.Options = .{ .target = target, .optimize = optimize };
    module.addImport("fw_core", workspace.dependency(b, "fw_core", dep_args).module("fw_core"));
    module.addImport("ra8_hal", workspace.dependency(b, "ra8_hal", dep_args).module("ra8_hal"));
    module.addImport("ra8_board_ek_ra8d2", workspace.dependency(b, "ra8_board_ek_ra8d2", dep_args).module("ra8_board_ek_ra8d2"));
    module.addImport("ra8_net_pal", workspace.dependency(b, "ra8_net_pal", dep_args).module("ra8_net_pal"));
    module.addImport("fw_secure_app", workspace.dependency(b, "fw_secure_app", dep_args).module("fw_secure_app"));
    const object = b.addObject(.{
        .name = b.fmt("{s}_ra8_nsc", .{app.name}),
        .root_module = module,
    });
    return object.getEmittedBin();
}

const StandaloneTarget = struct {
    cpu_model: *const std.Target.Cpu.Model,
    rt_cpu: lld_toolchain.Cpu,
    select_flags: []const []const u8,
};

fn standaloneTargetFor(b: *std.Build, board: []const u8) StandaloneTarget {
    const force_m33 = if (b.graph.environ_map.get("RA8_ZIG_EIL_M33")) |v| std.mem.eql(u8, v, "1") else false;
    if (std.mem.endsWith(u8, board, "fpb_ra4t1") or
        (force_m33 and std.mem.endsWith(u8, board, "fpb_ra8e1")))
    {
        return .{
            .cpu_model = &std.Target.arm.cpu.cortex_m33,
            .rt_cpu = .cortex_m33,
            .select_flags = &arm_flags.m33_cpu_select_flags,
        };
    }
    return .{
        .cpu_model = &std.Target.arm.cpu.cortex_m85,
        .rt_cpu = .cortex_m85,
        .select_flags = &arm_flags.cpu_select_flags,
    };
}

/// Build and link a pure-Zig standalone board app (`startup.zig`,
/// `<board>.zig`, and `main.zig`) into `.elf`/`.hex`/`.bin`/`.map`.
pub fn addStandaloneBoardZigApp(
    b: *std.Build,
    arm_step: *std.Build.Step,
    tools: cross_build.Tools,
    app: CrossApp,
) void {
    const spec = standaloneTargetFor(b, app.board);
    const arm_target = b.resolveTargetQuery(arm_flags.hardFloatQuery(spec.cpu_model, null));
    const board_name = std.fs.path.basename(app.board);
    const zig_sources = [_][]const u8{
        b.fmt("{s}/src/boot/startup.zig", .{app.board}),
        b.fmt("{s}/src/{s}.zig", .{ app.board, board_name }),
        b.fmt("{s}/{s}", .{ app.dir, app.zig_main orelse "src/main.zig" }),
    };

    const link = lld_toolchain.startLink(b, tools.zigcc, tools.gcc);
    lld_toolchain.addLinkArgs(link, tools.zigcc, spec.select_flags);
    lld_toolchain.addLinkArgs(link, tools.zigcc, device.linkFlags(app.board));
    lld_toolchain.addLinkArgs(link, tools.zigcc, &arm_flags.link_flags);
    link.addPrefixedFileArg("-T", b.path(app.linker_script));
    const map = link.addPrefixedOutputFileArg(lld_toolchain.mapPrefix(tools.zigcc), b.fmt("{s}.map", .{app.name}));
    link.addArg("-o");
    const raw_elf = link.addOutputFileArg(b.fmt("{s}_raw.elf", .{app.name}));
    for (zig_sources) |src_path| {
        const module = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = arm_target,
            .optimize = .ReleaseSmall,
            .unwind_tables = .none,
        });
        const obj = b.addObject(.{
            .name = b.fmt("{s}_{s}", .{ app.name, std.fs.path.stem(src_path) }),
            .root_module = module,
        });
        link.addFileArg(obj.getEmittedBin());
    }
    if (tools.zigcc != null) {
        lld_toolchain.addRuntimeLib(link, tools.zigcc, spec.rt_cpu);
    } else {
        link.addArg("-lgcc");
    }
    const elf = lld_toolchain.finalizeElf(b, tools.zigcc, raw_elf, b.fmt("{s}.elf", .{app.name}));
    const hex = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "ihex", &.{}, elf, b.fmt("{s}.hex", .{app.name}));
    const bin = lld_toolchain.objcopyTo(b, tools.zigcc, tools.objcopy, "binary", &.{}, elf, b.fmt("{s}.bin", .{app.name}));

    arm_step.dependOn(&b.addInstallFileWithDir(elf, .{ .custom = "arm" }, b.fmt("{s}.elf", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(hex, .{ .custom = "arm" }, b.fmt("{s}.hex", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(bin, .{ .custom = "arm" }, b.fmt("{s}.bin", .{app.name})).step);
    arm_step.dependOn(&b.addInstallFileWithDir(map, .{ .custom = "arm" }, b.fmt("{s}.map", .{app.name})).step);
}
