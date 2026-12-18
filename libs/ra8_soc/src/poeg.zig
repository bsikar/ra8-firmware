//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `poeg` peripheral register definitions and MMIO accessors.

pub const ra8_poeg_addr_t = usize;
pub const k_ra8_poeg0_base_addr: ra8_poeg_addr_t = 0x40212000;
pub const k_ra8_poeg1_base_addr: ra8_poeg_addr_t = 0x40212100;
pub const k_ra8_poeg2_base_addr: ra8_poeg_addr_t = 0x40212200;
pub const k_ra8_poeg3_base_addr: ra8_poeg_addr_t = 0x40212300;

pub const ra8_poeg_limits_t = u16;
pub const k_ra8_poeg_group_count: ra8_poeg_limits_t = 4;
pub const k_ra8_poeg_group_stride: ra8_poeg_limits_t = 0x100;

pub const r_poeg_regs_t = extern struct {
    POEGG: u32,
};

pub inline fn ra8_poeg(group: u8) ?*volatile r_poeg_regs_t {
    if (@as(u32, @intCast(@as(u16, group))) >= @as(u32, @intCast(k_ra8_poeg_group_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_poeg0_base_addr + (group) * @as(usize, @intCast(k_ra8_poeg_group_stride)))));
}
