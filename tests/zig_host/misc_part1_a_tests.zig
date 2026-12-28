// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 1: a-elc).

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
const special = @import("special_tests.zig");

pub const ra8p1_wrap_symbols = [_][]const u8{
    "ra8_cgc_get_clock_hz",
    "ra8_gpio_output_init",
    "ra8_gpio_input_init",
    "ra8_gpio_write",
    "ra8_gpio_toggle",
    "ra8_gpio_read",
    "ra8_icu_configure_irq_pin",
    "ra8_isr_register",
    "ra8_pfs_route_peripheral",
    "ra8_sci_init",
    "ra8_sci_write_polling",
    "ra8_sci_getc_polling",
    "ra8_sci_flush",
};

pub const MiscSpec = struct {
    name: []const u8,
    root_source: []const u8,
    needs_ra8p1_prefixed: bool = false,
    is_posix_raw: bool = false,
    wrap_symbols: []const []const u8 = &.{},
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
        .needs_ra8p1_prefixed = true,
        .wrap_symbols = &ra8p1_wrap_symbols,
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

    const host_common_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    host_common_api_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_api_mod.addImport("ra8_regs", ra8_regs_mod);

    const misc_part1_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/misc_part1_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    misc_part1_api_mod.addImport("fw_ov5640", fw_ov5640_mod);
    const support_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/support_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    support_api_mod.addImport("host_common_api", host_common_api_mod);
    support_api_mod.addImport("fw_c6link", workspace.dependency(b, "fw_c6link", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_c6link"));
    misc_part1_api_mod.addImport("host_common_api", host_common_api_mod);
    misc_part1_api_mod.addImport("fw_jpeg", ctx.bundle.zig_archives.fw_jpeg_mod);
    misc_part1_api_mod.addImport("support_api", support_api_mod);
    misc_part1_api_mod.addImport("ra8_regs", ra8_regs_mod);
    misc_part1_api_mod.addImport("fw_gfx", ctx.bundle.zig_archives.fw_gfx_mod);
    misc_part1_api_mod.addImport("ra8_dfu", workspace.dependency(b, "ra8_dfu", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_dfu"));

    const misc_ra8p1_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/misc_ra8p1_api.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    misc_ra8p1_api_mod.addImport("host_common_api", host_common_api_mod);
    misc_ra8p1_api_mod.addImport("ra8_regs", ra8_regs_mod);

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

        mod.addImport("misc_part1_api", misc_part1_api_mod);
        mod.addImport("misc_ra8p1_api", misc_ra8p1_api_mod);
        mod.addImport("fw_camera", fw_camera_mod);
        mod.addImport("fw_camera_io", fw_camera_io_mod);
        mod.addImport("fw_app", ctx.bundle.zig_archives.fw_app.root_module);
        mod.addImport("ra8_devcfg", ctx.bundle.zig_archives.ra8_devcfg.root_module);
        mod.addImport("ra8_rot", ctx.bundle.zig_archives.ra8_rot.root_module);
        mod.addImport("ra8_dfu_boot", ctx.bundle.zig_archives.ra8_dfu_boot.root_module);
        mod.addImport("fw_bundle", ctx.bundle.zig_archives.fw_update_bundle);
        mod.addImport("fw_update_pipeline", ctx.bundle.zig_archives.fw_update_pipeline);
        mod.addImport("ra8_regs", ra8_regs_mod);

        if (spec.wrap_symbols.len > 0 or (spec.is_posix_raw and ctx.target.result.os.tag == .linux)) {
            const test_obj = b.addObject(.{ .name = b.fmt("{s}_obj", .{spec.name}), .root_module = mod });
            const link_cmd = b.addSystemCommand(&.{ b.graph.zig_exe, "cc" });
            if (ctx.target.result.os.tag == .linux) {
                link_cmd.addArgs(&.{ "-no-pie", "-Wl,--image-base=0x70000000" });
            }
            for (spec.wrap_symbols) |sym| link_cmd.addArg(b.fmt("-Wl,--wrap={s}", .{sym}));
            if (spec.is_posix_raw and ctx.target.result.os.tag == .linux) {
                link_cmd.addArg("-Wl,--wrap=close");
            }
            link_cmd.addArg("-o");
            const out_bin = link_cmd.addOutputFileArg(spec.name);
            link_cmd.addArtifactArg(test_obj);
            link_cmd.addArtifactArg(ctx.bundle.fake_mmap_obj);
            if (ctx.target.result.os.tag == .linux) link_cmd.addArg("-Wl,--start-group");
            link_cmd.addArtifactArg(if (spec.is_posix_raw) ctx.bundle.zig_archives.ra8_posix_test else ctx.bundle.zig_archives.ra8_posix);
            link_cmd.addArtifactArg(ctx.bundle.mocks_lib);
            if (spec.needs_ra8p1_prefixed) link_cmd.addArtifactArg(ctx.bundle.zig_archives.board_ra8p1_prefixed);
            for (ctx.bundle.zig_archives.standard) |archive| link_cmd.addArtifactArg(archive);
            if (ctx.target.result.os.tag == .linux) link_cmd.addArg("-Wl,--end-group");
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
                exe.root_module.linkLibrary(ctx.bundle.support_fw_if_fs);
                exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_posix);
            } else if (std.mem.eql(u8, spec.name, "test_fw_os")) {
                exe.root_module.linkLibrary(ctx.bundle.support_fw_os);
            }
            ctx.bundle.attach(exe, ctx.target);
            if (std.mem.eql(u8, spec.name, "test_ra8_board_ek_ra8d2_camera_seam")) {
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_bind_riic");
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_as_ops");
            } else if (std.mem.eql(u8, spec.name, "test_ra8_board_ek_ra8d2_touch")) {
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_bind_i3c");
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_as_ops");
            }
            if (spec.needs_ra8p1_prefixed) exe.root_module.linkLibrary(ctx.bundle.zig_archives.board_ra8p1_prefixed);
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
