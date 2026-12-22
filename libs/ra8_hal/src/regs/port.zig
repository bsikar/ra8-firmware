//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `port` peripheral register definitions and MMIO accessors.

pub const common = @import("common.zig");

pub const ra8_port_addr_t = usize;
pub const k_ra8_port0_base_addr: ra8_port_addr_t = 0x40400000;
pub const k_ra8_port1_base_addr: ra8_port_addr_t = 0x40400020;
pub const k_ra8_port2_base_addr: ra8_port_addr_t = 0x40400040;
pub const k_ra8_port3_base_addr: ra8_port_addr_t = 0x40400060;
pub const k_ra8_port4_base_addr: ra8_port_addr_t = 0x40400080;
pub const k_ra8_port5_base_addr: ra8_port_addr_t = 0x404000A0;
pub const k_ra8_port6_base_addr: ra8_port_addr_t = 0x404000C0;
pub const k_ra8_port7_base_addr: ra8_port_addr_t = 0x404000E0;
pub const k_ra8_port8_base_addr: ra8_port_addr_t = 0x40400100;
pub const k_ra8_port9_base_addr: ra8_port_addr_t = 0x40400120;
pub const k_ra8_port10_base_addr: ra8_port_addr_t = 0x40400140;
pub const k_ra8_port11_base_addr: ra8_port_addr_t = 0x40400160;
pub const k_ra8_port12_base_addr: ra8_port_addr_t = 0x40400180;
pub const k_ra8_port13_base_addr: ra8_port_addr_t = 0x404001A0;
pub const k_ra8_port14_base_addr: ra8_port_addr_t = 0x404001C0;
pub const k_ra8_port_stride: ra8_port_addr_t = 0x20;

pub const r_port_regs_t = extern struct {
    PCNTR1: u32,
    PCNTR2: u32,
    PCNTR3: u32,
    PCNTR4: u32,
};

pub const ra8_port_regs_size_t = u8;
pub const k_ra8_port_regs_bytes: ra8_port_regs_size_t = 16;

pub inline fn ra8_port(port: common.ra8_port_t) ?*volatile r_port_regs_t {
    if (@as(u32, @intCast(@as(u8, port))) > @as(u32, @intCast(common.k_ra8_port_max))) return null;
    const addr: usize = @as(usize, @intCast(k_ra8_port0_base_addr)) + (@as(usize, port) * @as(usize, @intCast(k_ra8_port_stride)));
    return @ptrFromInt(@as(usize, @intCast(addr)));
}

pub inline fn ra8_port0() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port0_base_addr)));
}

pub inline fn ra8_port1() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port1_base_addr)));
}

pub inline fn ra8_port2() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port2_base_addr)));
}

pub inline fn ra8_port3() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port3_base_addr)));
}

pub inline fn ra8_port4() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port4_base_addr)));
}

pub inline fn ra8_port5() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port5_base_addr)));
}

pub inline fn ra8_port6() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port6_base_addr)));
}

pub inline fn ra8_port7() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port7_base_addr)));
}

pub inline fn ra8_port8() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port8_base_addr)));
}

pub inline fn ra8_port9() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port9_base_addr)));
}

pub inline fn ra8_port10() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port10_base_addr)));
}

pub inline fn ra8_port11() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port11_base_addr)));
}

pub inline fn ra8_port12() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port12_base_addr)));
}

pub inline fn ra8_port13() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port13_base_addr)));
}

pub inline fn ra8_port14() *volatile r_port_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_port14_base_addr)));
}

pub const ra8_pcntr_half_t = u8;
pub const k_ra8_pcntr_low_half_shift: ra8_pcntr_half_t = 0;
pub const k_ra8_pcntr_high_half_shift: ra8_pcntr_half_t = 16;
