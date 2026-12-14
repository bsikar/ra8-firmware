//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `cac` peripheral register definitions and MMIO accessors.

pub const ra8_cac_addr_t = usize;
pub const k_ra8_cac_base_addr: ra8_cac_addr_t = 0x40202400;

pub const r_cac_regs_t = extern struct {
    CACR0: u8,
    CACR1: u8,
    CACR2: u8,
    CAICR: u8,
    CASTR: u8,
    _r0: u8,
    CAULVR: u16,
    CALLVR: u16,
    CACNTBR: u16,
};

pub inline fn ra8_cac() *volatile r_cac_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_cac_base_addr)));
}
