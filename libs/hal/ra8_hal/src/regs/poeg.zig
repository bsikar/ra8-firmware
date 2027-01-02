//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `poeg` peripheral register definitions and MMIO accessors.

pub const Ra8PoegAddr = usize;
pub const ra8_poeg0_base_addr: Ra8PoegAddr = 0x40212000;
pub const ra8_poeg0_ns_base_addr: Ra8PoegAddr = 0x50212000;
pub const ra8_poeg1_base_addr: Ra8PoegAddr = 0x40212100;
pub const ra8_poeg1_ns_base_addr: Ra8PoegAddr = 0x50212100;
pub const ra8_poeg2_base_addr: Ra8PoegAddr = 0x40212200;
pub const ra8_poeg2_ns_base_addr: Ra8PoegAddr = 0x50212200;
pub const ra8_poeg3_base_addr: Ra8PoegAddr = 0x40212300;
pub const ra8_poeg3_ns_base_addr: Ra8PoegAddr = 0x50212300;

pub const Ra8PoegLimits = u16;
pub const ra8_poeg_group_count: Ra8PoegLimits = 4;
pub const ra8_poeg_group_stride: Ra8PoegLimits = 0x100;

pub const RPoegRegs = extern struct {
    POEGG: u32,
};

pub inline fn ra8_poeg(group: u8) ?*volatile RPoegRegs {
    if (@as(u32, @intCast(@as(u16, group))) >= @as(u32, @intCast(ra8_poeg_group_count))) return null;
    return @ptrFromInt((@as(usize, ra8_poeg0_base_addr + (group) * @as(usize, @intCast(ra8_poeg_group_stride)))));
}
