//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exhaustive C-header parity test: compares every constant, enum, struct size,
//! struct field offset, and parameterless MMIO pointer in `soc_ra8` against the
//! C headers in `soc/ra8/inc/*.h` via `translate_c`.

const std = @import("std");
const soc = @import("soc_ra8");
const c = @import("c");

fn isNsExtra(name: []const u8) bool {
    return std.mem.endsWith(u8, name, "_ns_base_addr") or std.mem.endsWith(u8, name, "_ns_base_addr_ns");
}

fn checkDomainParity(comptime mod: type) !void {
    @setEvalBranchQuota(200000);
    inline for (@typeInfo(mod).@"struct".decl_names) |decl_name| {
        const val = @field(mod, decl_name);
        const T = @TypeOf(val);
        // 1. Constants (integer enums / addresses / offsets / masks)
        if (T == comptime_int or (@typeInfo(T) == .int and !isNsExtra(decl_name))) {
            if (@hasDecl(c, decl_name)) {
                const c_val = @field(c, decl_name);
                try std.testing.expectEqual(@as(i128, @intCast(c_val)), @as(i128, @intCast(val)));
            } else {
                std.debug.panic("Missing C decl for constant {s}", .{decl_name});
            }
        } else if (T == type) {
            const ti = @typeInfo(val);
            if (ti == .@"struct" and ti.@"struct".layout == .@"extern") {
                if (!@hasDecl(c, decl_name)) {
                    std.debug.panic("Missing C struct {s}", .{decl_name});
                }
                const CT = @field(c, decl_name);
                if (@typeInfo(CT) != .@"opaque") {
                    try std.testing.expectEqual(@sizeOf(CT), @sizeOf(val));
                    // Verify field offsets for fields present with identical names in CT
                    inline for (ti.@"struct".field_names) |fname| {
                        if (@hasField(CT, fname)) {
                            try std.testing.expectEqual(@offsetOf(CT, fname), @offsetOf(val, fname));
                        }
                    }
                }
            }
        } else if (@typeInfo(T) == .@"fn") {
            const fn_info = @typeInfo(T).@"fn";
            if (fn_info.param_types.len == 0 and fn_info.return_type != void and @hasDecl(c, decl_name)) {
                const z_ptr = val();
                const c_ptr = @field(c, decl_name)();
                try std.testing.expectEqual(@intFromPtr(c_ptr), @intFromPtr(z_ptr));
            }
        }
    }
}

test "soc_ra8 constants, structs, field offsets, and zero-arg MMIO pointers match C headers" {
    @setEvalBranchQuota(500000);
    try checkDomainParity(soc.common);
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
        soc.rsip,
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
        try checkDomainParity(mod);
    }
}

test "crc anonymous union and gwca descriptor field offsets match C headers" {
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(soc.crc.r_crc_regs_t, "dir"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(soc.crc.r_crc_regs_t, "dor"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(soc.ether.ra8_gwca_basic_descriptor_t, "ptr_l"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(soc.ether.ra8_gwca_ext_descriptor_t, "info1_lo"));
    try std.testing.expectEqual(@as(usize, 12), @offsetOf(soc.ether.ra8_gwca_ext_descriptor_t, "info1_hi"));
}

test "multi-arg MMIO pointer parity against C headers" {
    try std.testing.expectEqual(@intFromPtr(c.ra8_gpt(0)), @intFromPtr(soc.gpt.ra8_gpt(0).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_gpt(1)), @intFromPtr(soc.gpt.ra8_gpt(1).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_sci(0)), @intFromPtr(soc.sci.ra8_sci(0).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_dmac(0)), @intFromPtr(soc.dmac.ra8_dmac(0).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_port(0)), @intFromPtr(soc.port.ra8_port(0).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_pfs_pmn(1, 2)), @intFromPtr(soc.pfs.ra8_pfs_pmn(1, 2).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_icu_irqcr(0)), @intFromPtr(soc.icu.ra8_icu_irqcr(0).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_icu_irqcr(16)), @intFromPtr(soc.icu.ra8_icu_irqcr(16).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_glcdc_gam_regs(1)), @intFromPtr(soc.glcdc.ra8_glcdc_gam_regs(1)));
    try std.testing.expectEqual(@intFromPtr(c.ra8_etha(soc.etha.k_ra8_etha_port_1)), @intFromPtr(soc.etha.ra8_etha(soc.etha.k_ra8_etha_port_1)));
    try std.testing.expectEqual(@intFromPtr(c.ra8_rmac(soc.rmac.k_ra8_rmac_port_1)), @intFromPtr(soc.rmac.ra8_rmac(soc.rmac.k_ra8_rmac_port_1)));
    try std.testing.expectEqual(@intFromPtr(c.ra8_gwca_gwdcc(5)), @intFromPtr(soc.ether.ra8_gwca_gwdcc(5).?));
    try std.testing.expectEqual(@intFromPtr(c.ra8_rsip_reg32(soc.rsip.k_ra8_rsip_off_ctrl)), @intFromPtr(soc.rsip.ra8_rsip_reg32(soc.rsip.k_ra8_rsip_off_ctrl)));
}
