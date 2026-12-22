//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig ABI, layout, and MMIO address contract test for `ra8_regs`.
//! Verifies every peripheral domain's extern register structs, parameterless
//! MMIO pointers, and multi-argument MMIO address helpers without C headers.

const std = @import("std");
const soc = @import("ra8_regs");

fn checkDomainContracts(comptime mod: type) !void {
    @setEvalBranchQuota(200000);
    inline for (@typeInfo(mod).@"struct".decl_names) |decl_name| {
        const val = @field(mod, decl_name);
        const T = @TypeOf(val);
        if (T == type) {
            const ti = @typeInfo(val);
            if (ti == .@"struct" and ti.@"struct".layout == .@"extern") {
                try std.testing.expect(@sizeOf(val) > 0);
                try std.testing.expect(@alignOf(val) >= 1);
            }
        } else if (@typeInfo(T) == .@"fn") {
            const fn_info = @typeInfo(T).@"fn";
            if (fn_info.param_types.len == 0 and fn_info.return_type != void) {
                const ret_ti = @typeInfo(fn_info.return_type.?);
                if (ret_ti == .pointer) {
                    const addr = @intFromPtr(val());
                    try std.testing.expect(addr != 0);
                    try std.testing.expectEqual(@as(usize, 0), addr % @alignOf(ret_ti.pointer.child));
                }
            }
        }
    }
}

test "ra8_regs extern structs and zero-arg MMIO pointers uphold ABI invariants" {
    @setEvalBranchQuota(500000);
    try checkDomainContracts(soc.common);
    inline for (.{
        soc.acmphs,
        soc.adc_b,
        soc.agt,
        soc.bkup,
        soc.bscan,
        soc.cac,
        soc.canfd,
        soc.ceu,
        soc.cgc,
        soc.cnecc,
        soc.crc,
        soc.dac_b,
        soc.dlm,
        soc.dmac,
        soc.doc,
        soc.dotf,
        soc.drw,
        soc.dtc,
        soc.elc,
        soc.etha,
        soc.ether,
        soc.flash,
        soc.fuelgauge_max17048,
        soc.glcdc,
        soc.gpt,
        soc.i2c,
        soc.i3c,
        soc.i3c_i2c,
        soc.icu,
        soc.ipc,
        soc.iwdt,
        soc.lpm,
        soc.lvd,
        soc.mipi_csi,
        soc.mipi_dsi,
        soc.mipi_phy,
        soc.mpu,
        soc.mrms,
        soc.mstp,
        soc.npu,
        soc.ospi,
        soc.pdg,
        soc.pdm,
        soc.pfs,
        soc.poeg,
        soc.port,
        soc.reset,
        soc.rmac,
        soc.rsip.offsets,
        soc.rsip.fields,
        soc.rtc,
        soc.sau,
        soc.sci,
        soc.sdhi,
        soc.sdramc,
        soc.spi,
        soc.sram,
        soc.ssie,
        soc.system,
        soc.touch_gt911,
        soc.tsn,
        soc.ulpt,
        soc.usb,
        soc.vin,
        soc.vreg,
        soc.wdt,
    }) |mod| {
        try checkDomainContracts(mod);
    }
}

test "crc anonymous union and gwca descriptor field offsets match ABI" {
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(soc.crc.r_crc_regs_t, "dir"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(soc.crc.r_crc_regs_t, "dor"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(soc.ether.ra8_gwca_basic_descriptor_t, "ptr_l"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(soc.ether.ra8_gwca_ext_descriptor_t, "info1_lo"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(soc.ether.ra8_gwca_ext_descriptor_t, "info1_hi"));
}

test "multi-arg MMIO pointer addresses match hardware register map" {
    try std.testing.expectEqual(@as(usize, soc.gpt.k_ra8_gpt0_base_addr), @intFromPtr(soc.gpt.ra8_gpt(0).?));
    try std.testing.expectEqual(
        @as(usize, soc.gpt.k_ra8_gpt0_base_addr + soc.gpt.k_ra8_gpt_channel_stride),
        @intFromPtr(soc.gpt.ra8_gpt(1).?),
    );
    try std.testing.expectEqual(@as(usize, soc.sci.k_ra8_sci0_base_addr), @intFromPtr(soc.sci.ra8_sci(0).?));
    try std.testing.expectEqual(@as(usize, soc.dmac.k_ra8_dmac0_base_addr), @intFromPtr(soc.dmac.ra8_dmac(0).?));
    try std.testing.expectEqual(@as(usize, soc.port.k_ra8_port0_base_addr), @intFromPtr(soc.port.ra8_port(0).?));
    try std.testing.expectEqual(
        @as(usize, soc.pfs.k_ra8_pfs_base_addr + ((1 * @as(usize, soc.common.k_ra8_pin_count) + 2) * @sizeOf(u32))),
        @intFromPtr(soc.pfs.ra8_pfs_pmn(1, 2).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.icu.k_ra8_icu_base_addr + soc.icu.k_ra8_icu_off_irqcra0),
        @intFromPtr(soc.icu.ra8_icu_irqcr(0).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.icu.k_ra8_icu_base_addr + soc.icu.k_ra8_icu_off_irqcra0 + 16 + soc.icu.k_ra8_icu_irqcrb_offset),
        @intFromPtr(soc.icu.ra8_icu_irqcr(16).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.glcdc.k_ra8_glcdc_base_addr + soc.glcdc.k_ra8_glcdc_off_gam1),
        @intFromPtr(soc.glcdc.ra8_glcdc_gam_regs(1)),
    );
    try std.testing.expectEqual(
        @as(usize, soc.ether.k_ra8_etha1_base_addr),
        @intFromPtr(soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_1)),
    );
    try std.testing.expectEqual(
        @as(usize, soc.ether.k_ra8_rmac1_base_addr),
        @intFromPtr(soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_1)),
    );
    try std.testing.expectEqual(
        @as(usize, soc.ether.k_ra8_gwca0_base_addr + soc.ether.k_ra8_gwca_off_gwdcc_base + 5 * @sizeOf(u32)),
        @intFromPtr(soc.ether.ra8_gwca_gwdcc(5).?),
    );
    try std.testing.expectEqual(
        @as(usize, soc.rsip.offsets.k_ra8_rsip_base_addr + soc.rsip.offsets.k_ra8_rsip_off_ctrl),
        @intFromPtr(soc.rsip.fields.ra8_rsip_reg32(soc.rsip.offsets.k_ra8_rsip_off_ctrl)),
    );
}
