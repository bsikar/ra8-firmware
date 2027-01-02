//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `cac` peripheral register definitions and MMIO accessors.

pub const Ra8CacAddr = usize;
pub const ra8_cac_base_addr: Ra8CacAddr = 0x40202400;
pub const ra8_cac_ns_base_addr: Ra8CacAddr = 0x50202400;

pub const RCacRegs = extern struct {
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

pub inline fn ra8_cac() *volatile RCacRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_cac_base_addr)));
}
