//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig unit tests for `ra8_regs` register layouts, bases, bounds, and descriptors.

const std = @import("std");
const soc = @import("ra8_regs");

test "every peripheral domain exposes non-empty declarations" {
    @setEvalBranchQuota(50000);
    inline for (@typeInfo(soc).@"struct".decl_names) |decl_name| {
        const sub = @field(soc, decl_name);
        if (@TypeOf(sub) == type and @typeInfo(sub) == .@"struct") {
            try std.testing.expect(@typeInfo(sub).@"struct".decl_names.len > 0);
        }
    }
}

test "channel bounds return null for out-of-range channels" {
    try std.testing.expect(soc.gpt.ra8_gpt(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.gpt.r_gpt_channel_regs_t, null), soc.gpt.ra8_gpt(255));
    try std.testing.expect(soc.sci.ra8_sci(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.sci.r_sci_regs_t, null), soc.sci.ra8_sci(255));
    try std.testing.expect(soc.dmac.ra8_dmac(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.dmac.r_dmac_channel_regs_t, null), soc.dmac.ra8_dmac(255));
    try std.testing.expect(soc.pfs.ra8_pfs_pmn(soc.common.k_ra8_port_0, soc.common.k_ra8_pin_0) != null);
    try std.testing.expectEqual(@as(?*volatile u32, null), soc.pfs.ra8_pfs_pmn(255, 0));
    try std.testing.expectEqual(@as(?*volatile u32, null), soc.pfs.ra8_pfs_pmn(0, 255));
    try std.testing.expect(soc.port.ra8_port(0) != null);
    try std.testing.expectEqual(@as(?*volatile soc.port.r_port_regs_t, null), soc.port.ra8_port(255));
}

test "NS IDAU alias constants preserve +0x1000_0000 offset" {
    try std.testing.expectEqual(soc.mstp.k_ra8_mstp_base_addr + 0x1000_0000, soc.mstp.k_ra8_mstp_ns_base_addr);
    try std.testing.expectEqual(soc.sdhi.k_ra8_sdhi0_base_addr + 0x1000_0000, soc.sdhi.k_ra8_sdhi0_ns_base_addr);
    try std.testing.expectEqual(soc.usb.k_ra8_usb_fs0_base_addr + 0x1000_0000, soc.usb.k_ra8_usb_fs0_ns_base_addr);
}

test "CRC union and GWCA descriptors preserve expected ABI sizes" {
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(soc.crc.r_crc_regs_t));
    try std.testing.expectEqual(@as(usize, 8), @sizeOf(soc.ether.ra8_gwca_basic_descriptor_t));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(soc.ether.ra8_gwca_ext_descriptor_t));
}
