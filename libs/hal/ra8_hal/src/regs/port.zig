//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `port` peripheral register definitions and MMIO accessors.

pub const common = @import("common.zig");

pub const Ra8PortAddr = usize;
pub const ra8_port0_base_addr: Ra8PortAddr = 0x40400000;
pub const ra8_port0_ns_base_addr: Ra8PortAddr = 0x50400000;
pub const ra8_port1_base_addr: Ra8PortAddr = 0x40400020;
pub const ra8_port1_ns_base_addr: Ra8PortAddr = 0x50400020;
pub const ra8_port2_base_addr: Ra8PortAddr = 0x40400040;
pub const ra8_port2_ns_base_addr: Ra8PortAddr = 0x50400040;
pub const ra8_port3_base_addr: Ra8PortAddr = 0x40400060;
pub const ra8_port3_ns_base_addr: Ra8PortAddr = 0x50400060;
pub const ra8_port4_base_addr: Ra8PortAddr = 0x40400080;
pub const ra8_port4_ns_base_addr: Ra8PortAddr = 0x50400080;
pub const ra8_port5_base_addr: Ra8PortAddr = 0x404000A0;
pub const ra8_port5_ns_base_addr: Ra8PortAddr = 0x504000A0;
pub const ra8_port6_base_addr: Ra8PortAddr = 0x404000C0;
pub const ra8_port6_ns_base_addr: Ra8PortAddr = 0x504000C0;
pub const ra8_port7_base_addr: Ra8PortAddr = 0x404000E0;
pub const ra8_port7_ns_base_addr: Ra8PortAddr = 0x504000E0;
pub const ra8_port8_base_addr: Ra8PortAddr = 0x40400100;
pub const ra8_port8_ns_base_addr: Ra8PortAddr = 0x50400100;
pub const ra8_port9_base_addr: Ra8PortAddr = 0x40400120;
pub const ra8_port9_ns_base_addr: Ra8PortAddr = 0x50400120;
pub const ra8_port10_base_addr: Ra8PortAddr = 0x40400140;
pub const ra8_port10_ns_base_addr: Ra8PortAddr = 0x50400140;
pub const ra8_port11_base_addr: Ra8PortAddr = 0x40400160;
pub const ra8_port11_ns_base_addr: Ra8PortAddr = 0x50400160;
pub const ra8_port12_base_addr: Ra8PortAddr = 0x40400180;
pub const ra8_port12_ns_base_addr: Ra8PortAddr = 0x50400180;
pub const ra8_port13_base_addr: Ra8PortAddr = 0x404001A0;
pub const ra8_port13_ns_base_addr: Ra8PortAddr = 0x504001A0;
pub const ra8_port14_base_addr: Ra8PortAddr = 0x404001C0;
pub const ra8_port14_ns_base_addr: Ra8PortAddr = 0x504001C0;
pub const ra8_port_stride: Ra8PortAddr = 0x20;

pub const RPortRegs = extern struct {
    PCNTR1: u32,
    PCNTR2: u32,
    PCNTR3: u32,
    PCNTR4: u32,
};

pub const Ra8PortRegsSize = u8;
pub const ra8_port_regs_bytes: Ra8PortRegsSize = 16;

pub inline fn ra8_port(port: common.Ra8Port) ?*volatile RPortRegs {
    if (@as(u32, @intCast(@as(u8, port))) > @as(u32, @intCast(common.ra8_port_max))) return null;
    const addr: usize = @as(usize, @intCast(ra8_port0_base_addr)) + (@as(usize, port) * @as(usize, @intCast(ra8_port_stride)));
    return @ptrFromInt(@as(usize, @intCast(addr)));
}

pub inline fn ra8_port0() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port0_base_addr)));
}

pub inline fn ra8_port1() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port1_base_addr)));
}

pub inline fn ra8_port2() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port2_base_addr)));
}

pub inline fn ra8_port3() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port3_base_addr)));
}

pub inline fn ra8_port4() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port4_base_addr)));
}

pub inline fn ra8_port5() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port5_base_addr)));
}

pub inline fn ra8_port6() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port6_base_addr)));
}

pub inline fn ra8_port7() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port7_base_addr)));
}

pub inline fn ra8_port8() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port8_base_addr)));
}

pub inline fn ra8_port9() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port9_base_addr)));
}

pub inline fn ra8_port10() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port10_base_addr)));
}

pub inline fn ra8_port11() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port11_base_addr)));
}

pub inline fn ra8_port12() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port12_base_addr)));
}

pub inline fn ra8_port13() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port13_base_addr)));
}

pub inline fn ra8_port14() *volatile RPortRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_port14_base_addr)));
}

pub const Ra8PcntrHalf = u8;
pub const ra8_pcntr_low_half_shift: Ra8PcntrHalf = 0;
pub const ra8_pcntr_high_half_shift: Ra8PcntrHalf = 16;
