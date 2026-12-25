// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 1b: c-elc).

const std = @import("std");
const special = @import("special_tests.zig");
const part1a = @import("misc_part1_a_tests.zig");

const specs_b = [_]part1a.MiscSpec{
    .{ .name = "test_ra8_bscan", .root_source = "misc/tests/ra8_bscan.zig" },
    .{ .name = "test_ra8_cac", .root_source = "misc/tests/ra8_cac.zig" },
    .{ .name = "test_ra8_cache", .root_source = "misc/tests/ra8_cache.zig" },
    .{ .name = "test_ra8_calloc_guard", .root_source = "misc/tests/ra8_calloc_guard.zig" },
    .{ .name = "test_ra8_camera", .root_source = "misc/tests/ra8_camera.zig" },
    .{ .name = "test_ra8_camera_stop", .root_source = "misc/tests/ra8_camera_stop.zig" },
    .{ .name = "test_ra8_ceu_capture", .root_source = "misc/tests/ra8_ceu_capture.zig" },
    .{ .name = "test_ra8_ceu_config", .root_source = "misc/tests/ra8_ceu_config.zig" },
    .{ .name = "test_ra8_ceu_cov", .root_source = "misc/tests/ra8_ceu_cov.zig" },
    .{ .name = "test_ra8_check", .root_source = "misc/tests/ra8_check.zig" },
    .{ .name = "test_ra8_check_return_guards", .root_source = "misc/tests/ra8_check_return_guards.zig" },
    .{ .name = "test_ra8_cnecc", .root_source = "misc/tests/ra8_cnecc.zig" },
    .{ .name = "test_ra8_cnecc_cov", .root_source = "misc/tests/ra8_cnecc_cov.zig" },
    .{ .name = "test_ra8_cnecc_isr", .root_source = "misc/tests/ra8_cnecc_isr.zig" },
    .{ .name = "test_ra8_crashlog", .root_source = "misc/tests/ra8_crashlog.zig" },
    .{ .name = "test_ra8_crc", .root_source = "misc/tests/ra8_crc.zig" },
    .{ .name = "test_ra8_decomp_limits", .root_source = "misc/tests/ra8_decomp_limits.zig" },
    .{ .name = "test_ra8_decomp_retrofit", .root_source = "misc/tests/ra8_decomp_retrofit.zig" },
    .{ .name = "test_ra8_devcfg", .root_source = "misc/tests/ra8_devcfg.zig" },
    .{ .name = "test_ra8_dfu_antirollback", .root_source = "misc/tests/ra8_dfu_antirollback.zig" },
    .{ .name = "test_ra8_dfu_boot", .root_source = "misc/tests/ra8_dfu_boot.zig" },
    .{ .name = "test_ra8_dfu_launch", .root_source = "misc/tests/ra8_dfu_launch.zig" },
    .{ .name = "test_ra8_dfu_program", .root_source = "misc/tests/ra8_dfu_program.zig" },
    .{ .name = "test_ra8_doc", .root_source = "misc/tests/ra8_doc.zig" },
    .{ .name = "test_ra8_doc_window", .root_source = "misc/tests/ra8_doc_window.zig" },
    .{ .name = "test_ra8_dotf", .root_source = "misc/tests/ra8_dotf.zig" },
    .{ .name = "test_ra8_dotf_ctrl", .root_source = "misc/tests/ra8_dotf_ctrl.zig" },
    .{ .name = "test_ra8_drw", .root_source = "misc/tests/ra8_drw.zig" },
    .{ .name = "test_ra8_drw_mve", .root_source = "misc/tests/ra8_drw_mve.zig" },
    .{ .name = "test_ra8_drw_render", .root_source = "misc/tests/ra8_drw_render.zig" },
    .{ .name = "test_ra8_dtc", .root_source = "misc/tests/ra8_dtc.zig" },
    .{ .name = "test_ra8_dual_core_cov", .root_source = "misc/tests/ra8_dual_core_cov.zig" },
    .{ .name = "test_ra8_elc", .root_source = "misc/tests/ra8_elc.zig" },
};

pub fn wireMiscPart1B(b: *std.Build, ctx: special.SpecialContext) usize {
    return part1a.wireMiscSpecs(b, ctx, &specs_b);
}
