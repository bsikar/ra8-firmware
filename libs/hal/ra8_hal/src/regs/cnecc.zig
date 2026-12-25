//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `cnecc` peripheral register definitions and MMIO accessors.

pub const ra8_cnecc_addr_t = usize;
pub const k_ra8_cnecc0_base_addr: ra8_cnecc_addr_t = 0x4036F200;
pub const k_ra8_cnecc1_base_addr: ra8_cnecc_addr_t = 0x4036F300;

pub const ra8_cnecc_limits_t = u16;
pub const k_ra8_cnecc_instance_count: ra8_cnecc_limits_t = 2;
pub const k_ra8_cnecc_stride: ra8_cnecc_limits_t = 0x100;
pub const k_ra8_cnecc_ead_max: ra8_cnecc_limits_t = 0x3FF;

pub const ra8_cnecc_ctl_bit_t = u8;
pub const k_ra8_cnecc_bit_ecemf: ra8_cnecc_ctl_bit_t = 0;
pub const k_ra8_cnecc_bit_ecer1f: ra8_cnecc_ctl_bit_t = 1;
pub const k_ra8_cnecc_bit_ecer2f: ra8_cnecc_ctl_bit_t = 2;
pub const k_ra8_cnecc_bit_ec1edic: ra8_cnecc_ctl_bit_t = 3;
pub const k_ra8_cnecc_bit_ec2edic: ra8_cnecc_ctl_bit_t = 4;
pub const k_ra8_cnecc_bit_ec1ecp: ra8_cnecc_ctl_bit_t = 5;
pub const k_ra8_cnecc_bit_ecervf: ra8_cnecc_ctl_bit_t = 6;
pub const k_ra8_cnecc_bit_ecer1c: ra8_cnecc_ctl_bit_t = 9;
pub const k_ra8_cnecc_bit_ecer2c: ra8_cnecc_ctl_bit_t = 10;
pub const k_ra8_cnecc_bit_ecovff: ra8_cnecc_ctl_bit_t = 11;
pub const k_ra8_cnecc_bit_emca0: ra8_cnecc_ctl_bit_t = 14;
pub const k_ra8_cnecc_bit_emca1: ra8_cnecc_ctl_bit_t = 15;
pub const k_ra8_cnecc_bit_ecsedf0: ra8_cnecc_ctl_bit_t = 16;
pub const k_ra8_cnecc_bit_ecdedf0: ra8_cnecc_ctl_bit_t = 17;

pub const ra8_cnecc_ctl_mask_t = u32;
pub const k_ra8_cnecc_mask_ecemf: ra8_cnecc_ctl_mask_t = 0x00000001;
pub const k_ra8_cnecc_mask_ecer1f: ra8_cnecc_ctl_mask_t = 0x00000002;
pub const k_ra8_cnecc_mask_ecer2f: ra8_cnecc_ctl_mask_t = 0x00000004;
pub const k_ra8_cnecc_mask_ec1edic: ra8_cnecc_ctl_mask_t = 0x00000008;
pub const k_ra8_cnecc_mask_ec2edic: ra8_cnecc_ctl_mask_t = 0x00000010;
pub const k_ra8_cnecc_mask_ec1ecp: ra8_cnecc_ctl_mask_t = 0x00000020;
pub const k_ra8_cnecc_mask_ecervf: ra8_cnecc_ctl_mask_t = 0x00000040;
pub const k_ra8_cnecc_mask_ecer1c: ra8_cnecc_ctl_mask_t = 0x00000200;
pub const k_ra8_cnecc_mask_ecer2c: ra8_cnecc_ctl_mask_t = 0x00000400;
pub const k_ra8_cnecc_mask_ecovff: ra8_cnecc_ctl_mask_t = 0x00000800;
pub const k_ra8_cnecc_mask_emca: ra8_cnecc_ctl_mask_t = 0x0000C000;
pub const k_ra8_cnecc_mask_emca_unlock: ra8_cnecc_ctl_mask_t = 0x00004000;
pub const k_ra8_cnecc_mask_ecsedf0: ra8_cnecc_ctl_mask_t = 0x00010000;
pub const k_ra8_cnecc_mask_ecdedf0: ra8_cnecc_ctl_mask_t = 0x00020000;
pub const k_ra8_cnecc_mask_clear_all: ra8_cnecc_ctl_mask_t = 0x00000600;
pub const k_ra8_cnecc_mask_status_all: ra8_cnecc_ctl_mask_t = 0x00030806;
pub const k_ra8_cnecc_mask_irq_all: ra8_cnecc_ctl_mask_t = 0x00000018;
pub const k_ra8_cnecc_mask_ctl_writable: ra8_cnecc_ctl_mask_t = 0x0000C67F;

pub const ra8_cnecc_tmc_bit_t = u8;
pub const k_ra8_cnecc_bit_ecdcs: ra8_cnecc_tmc_bit_t = 1;
pub const k_ra8_cnecc_bit_ectmce: ra8_cnecc_tmc_bit_t = 7;
pub const k_ra8_cnecc_bit_etma0: ra8_cnecc_tmc_bit_t = 14;
pub const k_ra8_cnecc_bit_etma1: ra8_cnecc_tmc_bit_t = 15;

pub const ra8_cnecc_tmc_mask_t = u16;
pub const k_ra8_cnecc_mask_ecdcs: ra8_cnecc_tmc_mask_t = 0x0002;
pub const k_ra8_cnecc_mask_ectmce: ra8_cnecc_tmc_mask_t = 0x0080;
pub const k_ra8_cnecc_mask_etma: ra8_cnecc_tmc_mask_t = 0xC000;
pub const k_ra8_cnecc_mask_etma_unlock: ra8_cnecc_tmc_mask_t = 0x8000;
pub const k_ra8_cnecc_mask_test_disable: ra8_cnecc_tmc_mask_t = 0x8000;
pub const k_ra8_cnecc_mask_test_enable: ra8_cnecc_tmc_mask_t = 0x8080;
pub const k_ra8_cnecc_mask_test_subst: ra8_cnecc_tmc_mask_t = 0x8082;

pub const ra8_cnecc_ead_mask_t = u32;
pub const k_ra8_cnecc_mask_ecead: ra8_cnecc_ead_mask_t = 0x000003FF;
pub const k_ra8_cnecc_mask_ead_reserved: ra8_cnecc_ead_mask_t = 0xFFFFFC00;

pub const r_cnecc_regs_t = extern struct {
    EC710CTL: u32,
    EC710TMC: u16,
    _r0: u16,
    _r1: u32,
    EC710TED: u32,
    EC710EAD0: u32,
};

pub inline fn ra8_cnecc(instance: u8) ?*volatile r_cnecc_regs_t {
    if (@as(u32, @intCast(@as(u16, instance))) >= @as(u32, @intCast(k_ra8_cnecc_instance_count))) return null;
    const base: usize = @as(usize, @intCast(k_ra8_cnecc0_base_addr)) + (@as(usize, instance) * @as(usize, k_ra8_cnecc_stride));
    return @ptrFromInt(@as(usize, @intCast(base)));
}
