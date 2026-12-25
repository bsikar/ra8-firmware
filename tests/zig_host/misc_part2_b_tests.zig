// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 2b, pure-Zig compat).

const std = @import("std");
const special = @import("special_tests.zig");
const part2a = @import("misc_part2_a_tests.zig");

const specs_b = [_]part2a.MiscSpec{
    .{ .name = "test_ra8_flash", .root_source = "misc/tests/ra8_flash.zig" },
    .{ .name = "test_ra8_flash_config_cov", .root_source = "misc/tests/ra8_flash_config_cov.zig" },
    .{ .name = "test_ra8_flash_edge_cases", .root_source = "misc/tests/ra8_flash_edge_cases.zig" },
    .{ .name = "test_ra8_flash_extra", .root_source = "misc/tests/ra8_flash_extra.zig" },
    .{ .name = "test_ra8_flash_irq_cov", .root_source = "misc/tests/ra8_flash_irq_cov.zig" },
    .{ .name = "test_ra8_flash_ops", .root_source = "misc/tests/ra8_flash_ops.zig" },
    .{
        .name = "test_ra8_host",
        .root_source = "misc/tests/ra8_host.zig",
        .is_host = true,
    },
    .{ .name = "test_ra8_imgdec", .root_source = "misc/tests/ra8_imgdec.zig" },
    .{ .name = "test_ra8_imgdec_dims", .root_source = "misc/tests/ra8_imgdec_dims.zig" },
    .{ .name = "test_ra8_imgdec_mux", .root_source = "misc/tests/ra8_imgdec_mux.zig" },
    .{ .name = "test_ra8_imgdec_mux_carve", .root_source = "misc/tests/ra8_imgdec_mux_carve.zig" },
    .{ .name = "test_ra8_imgdec_mux_probe", .root_source = "misc/tests/ra8_imgdec_mux_probe.zig" },
    .{ .name = "test_ra8_imgdec_name", .root_source = "misc/tests/ra8_imgdec_name.zig" },
    .{ .name = "test_ra8_imgdec_probe", .root_source = "misc/tests/ra8_imgdec_probe.zig" },
    .{ .name = "test_ra8_imgdec_scratch", .root_source = "misc/tests/ra8_imgdec_scratch.zig" },
    .{ .name = "test_ra8_imgdec_scratch_carve", .root_source = "misc/tests/ra8_imgdec_scratch_carve.zig" },
    .{ .name = "test_ra8_imgdec_sniff", .root_source = "misc/tests/ra8_imgdec_sniff.zig" },
    .{ .name = "test_ra8_io_i2c_bus", .root_source = "misc/tests/ra8_io_i2c_bus.zig" },
    .{ .name = "test_ra8_io_spi_bus", .root_source = "misc/tests/ra8_io_spi_bus.zig" },
    .{ .name = "test_ra8_lvd", .root_source = "misc/tests/ra8_lvd.zig" },
    .{ .name = "test_ra8_lvd_ctrl", .root_source = "misc/tests/ra8_lvd_ctrl.zig" },
    .{ .name = "test_ra8_mpc", .root_source = "misc/tests/ra8_mpc.zig" },
    .{ .name = "test_ra8_net_urlguard", .root_source = "misc/tests/ra8_net_urlguard.zig" },
    .{ .name = "test_ra8_npu_quant", .root_source = "misc/tests/ra8_npu_quant.zig" },
    .{ .name = "test_ra8_path", .root_source = "misc/tests/ra8_path.zig" },
    .{ .name = "test_ra8_port_constants", .root_source = "misc/tests/ra8_port_constants.zig" },
    .{ .name = "test_ra8_riic_peripheral", .root_source = "misc/tests/ra8_riic_peripheral.zig" },
    .{ .name = "test_ra8_smbus", .root_source = "misc/tests/ra8_smbus.zig" },
    .{ .name = "test_ra8_smbus_cov", .root_source = "misc/tests/ra8_smbus_cov.zig" },
    .{ .name = "test_ra8_ssie", .root_source = "misc/tests/ra8_ssie.zig" },
    .{ .name = "test_ra8_ssie_io", .root_source = "misc/tests/ra8_ssie_io.zig" },
    .{ .name = "test_ra8_ssie_mcdc", .root_source = "misc/tests/ra8_ssie_mcdc.zig" },
    .{ .name = "test_ra8_ulpt", .root_source = "misc/tests/ra8_ulpt.zig" },
};

pub fn wireMiscPart2B(b: *std.Build, ctx: special.SpecialContext) usize {
    return part2a.wireMiscSpecs(b, ctx, &specs_b, "misc_p2b");
}
