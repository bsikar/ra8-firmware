// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 1: a-elc).

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const special = @import("special_tests.zig");

pub const MiscSpec = struct {
    name: []const u8,
    root_source: []const u8,
    is_ra8p1_board: bool = false,
    is_posix_raw: bool = false,
};

const specs_a = [_]MiscSpec{
    .{ .name = "test_adc", .root_source = "misc/tests/adc.zig" },
    .{
        .name = "test_fw_if_fs",
        .root_source = "misc/tests/fw_if_fs.zig",
    },
    .{
        .name = "test_fw_if_fs_posix_raw",
        .root_source = "misc/tests/fw_if_fs_posix_raw.zig",
        .is_posix_raw = true,
    },
    .{
        .name = "test_fw_os",
        .root_source = "misc/tests/fw_os.zig",
    },
    .{ .name = "test_lx_nor_driver_ra8_xspi", .root_source = "misc/tests/lx_nor_driver_ra8_xspi.zig" },
    .{ .name = "test_mcdc_hal", .root_source = "misc/tests/mcdc_hal.zig" },
    .{ .name = "test_mem_ecc", .root_source = "misc/tests/mem_ecc.zig" },
    .{ .name = "test_ra8_acmphs", .root_source = "misc/tests/ra8_acmphs.zig" },
    .{ .name = "test_ra8_agt", .root_source = "misc/tests/ra8_agt.zig" },
    .{ .name = "test_ra8_appimg", .root_source = "misc/tests/ra8_appimg.zig" },
    .{ .name = "test_ra8_appimg_verify", .root_source = "misc/tests/ra8_appimg_verify.zig" },
    .{ .name = "test_ra8_arena", .root_source = "misc/tests/ra8_arena.zig" },
    .{ .name = "test_ra8_bit_constants", .root_source = "misc/tests/ra8_bit_constants.zig" },
    .{ .name = "test_ra8_bkup", .root_source = "misc/tests/ra8_bkup.zig" },
    .{ .name = "test_ra8_bkup_tamper", .root_source = "misc/tests/ra8_bkup_tamper.zig" },
    .{ .name = "test_ra8_ble", .root_source = "misc/tests/ra8_ble.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2", .root_source = "misc/tests/ra8_board_ek_ra8d2.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_bringup", .root_source = "misc/tests/ra8_board_ek_ra8d2_bringup.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_camera_mode", .root_source = "misc/tests/ra8_board_ek_ra8d2_camera_mode.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_camera_seam", .root_source = "misc/tests/ra8_board_ek_ra8d2_camera_seam.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_clock_profile", .root_source = "misc/tests/ra8_board_ek_ra8d2_clock_profile.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_comms_cov", .root_source = "misc/tests/ra8_board_ek_ra8d2_comms_cov.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_console_stream", .root_source = "misc/tests/ra8_board_ek_ra8d2_console_stream.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_cov", .root_source = "misc/tests/ra8_board_ek_ra8d2_cov.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_dualcore", .root_source = "misc/tests/ra8_board_ek_ra8d2_dualcore.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_ethernet_cov", .root_source = "misc/tests/ra8_board_ek_ra8d2_ethernet_cov.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_gpt_profile", .root_source = "misc/tests/ra8_board_ek_ra8d2_gpt_profile.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_io_expander_sw4", .root_source = "misc/tests/ra8_board_ek_ra8d2_io_expander_sw4.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_panel", .root_source = "misc/tests/ra8_board_ek_ra8d2_panel.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_touch", .root_source = "misc/tests/ra8_board_ek_ra8d2_touch.zig" },
    .{ .name = "test_ra8_board_ek_ra8d2_usb_port", .root_source = "misc/tests/ra8_board_ek_ra8d2_usb_port.zig" },
    .{
        .name = "test_ra8_board_ra8p1_cov",
        .root_source = "misc/tests/ra8_board_ra8p1_cov.zig",
        .is_ra8p1_board = true,
    },
};

pub fn wireMiscSpecs(
    b: *std.Build,
    ctx: special.SpecialContext,
    specs: []const MiscSpec,
) usize {
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"misc"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const fw_camera_mod = workspace.dependency(b, "fw_camera", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_camera");
    const fw_ov5640_mod = workspace.dependency(b, "fw_ov5640", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_ov5640");
    const fw_camera_io_mod = workspace.dependency(b, "fw_camera_io", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_camera_io");
    const fw_if_api_mod = workspace.dependency(b, "if", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_if_api");
    const if_ra8_vfs_mod = workspace.dependency(b, "if_ra8_vfs", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("if_ra8_vfs");
    const ra8_dfu_mod = workspace.dependency(b, "ra8_dfu", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_dfu");
    const fw_arch_armv8m_mod = workspace.dependency(b, "fw_arch_armv8m", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_arch_armv8m");
    const ra8_board_ra8p1_dep = workspace.dependency(b, "ra8_board_ra8p1", .{ .target = ctx.target, .optimize = ctx.zig_optimize });

    var count: usize = 0;
    for (specs) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"misc"})) continue;

        const mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });

        mod.addImport("fw_camera", fw_camera_mod);
        mod.addImport("fw_ov5640", fw_ov5640_mod);
        mod.addImport("fw_camera_io", fw_camera_io_mod);
        mod.addImport("fw_app", ctx.bundle.zig_archives.fw_app.root_module);
        mod.addImport("ra8_devcfg", ctx.bundle.zig_archives.ra8_devcfg.root_module);
        mod.addImport("ra8_rot", ctx.bundle.zig_archives.ra8_rot.root_module);
        mod.addImport("ra8_dfu", ra8_dfu_mod);
        mod.addImport("fw_bundle", ctx.bundle.zig_archives.fw_update_bundle);
        mod.addImport("fw_update_pipeline", ctx.bundle.zig_archives.fw_update_pipeline);
        mod.addImport("ra8_regs", ra8_regs_mod);
        mod.addImport("fw_if_api", fw_if_api_mod);
        mod.addImport("if_ra8_vfs", if_ra8_vfs_mod);
        mod.addImport("fw_fs", ctx.bundle.zig_archives.fw_fs_mod);
        mod.addImport("fw_mem", ctx.bundle.zig_archives.fw_mem_mod);
        mod.addImport("fw_gfx", ctx.bundle.zig_archives.fw_gfx_mod);
        mod.addImport("fw_jpeg", ctx.bundle.zig_archives.fw_jpeg_mod);
        mod.addImport("ra8_posix", if (spec.is_posix_raw) ctx.bundle.zig_archives.ra8_posix_test_mod else ctx.bundle.zig_archives.ra8_posix_mod);
        mod.addImport("fw_arch_armv8m", fw_arch_armv8m_mod);
        mod.addImport("fw_os_host", ctx.bundle.fw_os_host_mod);
        mod.addImport("fw_if_fs_root", ctx.bundle.fw_if_fs_root_mod);
        mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io_mod);
        if (spec.is_ra8p1_board) {
            mod.addImport("ra8_board_ra8p1", ra8_board_ra8p1_dep.module("ra8_board_ra8p1"));
        }

        if (spec.is_posix_raw and ctx.target.result.os.tag == .linux) {
            mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
            mod.addImport("ra8_hal", ctx.bundle.zig_archives.ra8_hal_mod);
            mod.addImport("ra8_board_ek_ra8d2", ctx.bundle.zig_archives.ra8_board_ek_ra8d2_mod);
            mod.addImport("ra8_test_mocks", ctx.bundle.ra8_test_mocks_mod);
            const test_obj = b.addObject(.{ .name = b.fmt("{s}_obj", .{spec.name}), .root_module = mod });
            const link_cmd = b.addSystemCommand(&.{ b.graph.zig_exe, "cc" });
            link_cmd.addArgs(&.{ "-no-pie", "-Wl,--image-base=0x70000000", "-Wl,--wrap=close" });
            link_cmd.addArg("-o");
            const out_bin = link_cmd.addOutputFileArg(spec.name);
            link_cmd.addArtifactArg(test_obj);
            link_cmd.addArtifactArg(ctx.bundle.fake_mmap_obj);
            link_cmd.addArg("-Wl,--start-group");
            link_cmd.addArtifactArg(ctx.bundle.zig_archives.ra8_posix_test);
            link_cmd.addArtifactArg(ctx.bundle.mocks_lib);
            for (ctx.bundle.zig_archives.standard) |archive| link_cmd.addArtifactArg(archive);
            link_cmd.addArg("-Wl,--end-group");
            link_cmd.addArg("-lm");
            ctx.build_step.dependOn(&link_cmd.step);
            const run_cmd = std.Build.Step.Run.create(b, b.fmt("run {s}", .{spec.name}));
            run_cmd.addFileArg(out_bin);
            ctx.run_step.dependOn(&run_cmd.step);
        } else {
            const exe = b.addTest(.{
                .name = spec.name,
                .root_module = mod,
                .use_llvm = true,
                .use_lld = true,
            });
            if (std.mem.eql(u8, spec.name, "test_fw_if_fs")) {
                exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_posix);
            }
            if (spec.is_ra8p1_board) {
                exe.root_module.linkLibrary(ra8_board_ra8p1_dep.artifact("ra8_board_ra8p1"));
                ctx.bundle.attachWithout(exe, ctx.target, "ra8_board_ek_ra8d2");
            } else {
                ctx.bundle.attach(exe, ctx.target);
            }
            if (std.mem.eql(u8, spec.name, "test_ra8_board_ek_ra8d2_camera_seam")) {
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_bind_riic");
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_as_ops");
            } else if (std.mem.eql(u8, spec.name, "test_ra8_board_ek_ra8d2_touch")) {
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_bind_i3c");
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_as_ops");
            }
            ctx.build_step.dependOn(&exe.step);
            ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        }

        special.recordTest(b, ctx.manifest, "misc", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireMiscPart1A(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireMiscSpecs(b, ctx, &specs_a);
}
