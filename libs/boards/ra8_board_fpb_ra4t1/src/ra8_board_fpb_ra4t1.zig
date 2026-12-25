//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding FPB-RA4T1 clock, LED1 (P207), and SCI9 VCOM driver.
//! Register addresses and initialization values match the verified FPB-RA4T1
//! hardware specification (R01UH0999EJ0140 Rev.1.40 / R20UT5524EG0100 Rev.1.00).

const std = @import("std");

const scb_cpuid_addr: usize = 0xE000_ED00;
const sysc_sckdivcr: usize = 0x4001_E020;
const sysc_sckscr: usize = 0x4001_E026;
const sysc_hococr: usize = 0x4001_E036;
const sysc_hococr2: usize = 0x4001_E037;
const sysc_oscsf: usize = 0x4001_E03C;
const sysc_prcr: usize = 0x4001_E3FE;
const fcache_flwt: usize = 0x4001_C11C;
const mstp_mstpcrb: usize = 0x4008_4004;
const port2_pcntr1: usize = 0x4008_0040;
const pfs_p109pfs: usize = 0x4008_0864;
const pfs_p110pfs: usize = 0x4008_0868;
const pfs_pwpr: usize = 0x4008_0D03;
const sci9_smr: usize = 0x4011_8900;
const sci9_brr: usize = 0x4011_8901;
const sci9_scr: usize = 0x4011_8902;
const sci9_tdr: usize = 0x4011_8903;
const sci9_ssr: usize = 0x4011_8904;
const sci9_scmr: usize = 0x4011_8906;
const sci9_semr: usize = 0x4011_8907;
const sci9_simr1: usize = 0x4011_8909;
const sci9_spmr: usize = 0x4011_890D;
const sci9_mddr: usize = 0x4011_8912;
const sci9_fcr: usize = 0x4011_8914;
const sci9_sptr: usize = 0x4011_8920;

const led1_bit: u32 = 1 << 7;
const sci9_mstp_bit: u32 = 1 << 22;
const sci9_ssr_tdre: u8 = 0x80;
const prcr_unlock: u16 = 0xA503;
const prcr_lock: u16 = 0xA500;
const hoco_20mhz: u8 = 0x02;
const uart_idle_nops: u32 = 6000;

var s_led1_on: bool = false;

inline fn reg32(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

inline fn reg16(addr: usize) *volatile u16 {
    return @ptrFromInt(addr);
}

inline fn reg8(addr: usize) *volatile u8 {
    return @ptrFromInt(addr);
}

fn initClockHoco20m() void {
    reg16(sysc_prcr).* = prcr_unlock;
    reg8(fcache_flwt).* = 0x00;
    reg8(sysc_sckscr).* = 0x01;
    reg8(sysc_hococr).* = 0x01;
    while ((reg8(sysc_oscsf).* & 0x01) != 0) {}
    reg8(sysc_hococr2).* = hoco_20mhz;
    reg8(sysc_hococr).* = 0x00;
    while ((reg8(sysc_oscsf).* & 0x01) == 0) {}
    reg32(sysc_sckdivcr).* = 0x0000_0000;
    reg8(sysc_sckscr).* = 0x00;
    _ = reg8(sysc_sckscr).*;
    reg16(sysc_prcr).* = prcr_lock;
}

fn initSci9Vcom() void {
    reg32(mstp_mstpcrb).* &= ~sci9_mstp_bit;
    _ = reg32(mstp_mstpcrb).*;

    reg8(sci9_scr).* = 0x00;
    reg16(sci9_fcr).* = 0xF800;
    reg8(sci9_simr1).* = 0x00;
    reg8(sci9_spmr).* = 0x00;
    reg8(sci9_smr).* = 0x00;
    reg8(sci9_scmr).* = 0xF2;
    reg8(sci9_semr).* = 0x04;
    reg8(sci9_sptr).* = 0x06;
    reg8(sci9_brr).* = 4;
    reg8(sci9_mddr).* = 236;

    reg8(pfs_pwpr).* = 0x00;
    reg8(pfs_pwpr).* = 0x40;
    reg32(pfs_p109pfs).* = 0x0500_0405;
    reg32(pfs_p109pfs).* = 0x0501_0405;
    reg32(pfs_p110pfs).* = 0x0500_0000;
    reg32(pfs_p110pfs).* = 0x0501_0000;
    reg8(pfs_pwpr).* = 0x00;
    reg8(pfs_pwpr).* = 0x80;

    reg8(sci9_scr).* = 0x30;
    ra8_board_fpb_ra4t1_delay_cycles(uart_idle_nops);
}

fn ledPcntr1Val(on: bool) u32 {
    return (if (on) (led1_bit << 16) else 0) | led1_bit;
}

fn formatHex32(value: u32) [8]u8 {
    const hex = "0123456789abcdef";
    var out: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        out[i] = hex[(value >> shift) & 0x0F];
    }
    return out;
}

pub export fn ra8_board_fpb_ra4t1_init() callconv(.c) void {
    initClockHoco20m();
    s_led1_on = false;
    reg32(port2_pcntr1).* = led1_bit;
    initSci9Vcom();
}

pub export fn ra8_board_fpb_ra4t1_led1_set(on: bool) callconv(.c) void {
    s_led1_on = on;
    reg32(port2_pcntr1).* = ledPcntr1Val(on);
}

pub export fn ra8_board_fpb_ra4t1_led1_toggle() callconv(.c) void {
    ra8_board_fpb_ra4t1_led1_set(!s_led1_on);
}

pub export fn ra8_board_fpb_ra4t1_uart_write_byte(byte: u8) callconv(.c) void {
    while ((reg8(sci9_ssr).* & sci9_ssr_tdre) == 0) {}
    reg8(sci9_tdr).* = byte;
}

pub export fn ra8_board_fpb_ra4t1_uart_write_str(str: ?[*:0]const u8) callconv(.c) void {
    const p = str orelse return;
    var idx: usize = 0;
    while (p[idx] != 0) : (idx += 1) {
        ra8_board_fpb_ra4t1_uart_write_byte(p[idx]);
    }
}

pub export fn ra8_board_fpb_ra4t1_uart_write_hex32(value: u32) callconv(.c) void {
    for (formatHex32(value)) |ch| {
        ra8_board_fpb_ra4t1_uart_write_byte(ch);
    }
}

pub export fn ra8_board_fpb_ra4t1_uart_write_u32(value: u32) callconv(.c) void {
    var buf: [10]u8 = undefined;
    var idx: usize = 0;
    var v = value;
    if (v == 0) {
        ra8_board_fpb_ra4t1_uart_write_byte('0');
        return;
    }
    while (v != 0 and idx < buf.len) {
        buf[idx] = '0' + @as(u8, @intCast(v % 10));
        idx += 1;
        v /= 10;
    }
    while (idx > 0) {
        idx -= 1;
        ra8_board_fpb_ra4t1_uart_write_byte(buf[idx]);
    }
}

pub export fn ra8_board_fpb_ra4t1_cpuid() callconv(.c) u32 {
    return reg32(scb_cpuid_addr).*;
}

pub export fn ra8_board_fpb_ra4t1_delay_cycles(cycles: u32) callconv(.c) void {
    var i: u32 = 0;
    while (i < cycles) : (i += 1) {
        asm volatile ("nop");
    }
}

pub const init = ra8_board_fpb_ra4t1_init;
pub const led1Set = ra8_board_fpb_ra4t1_led1_set;
pub const led1Toggle = ra8_board_fpb_ra4t1_led1_toggle;
pub const uartWriteByte = ra8_board_fpb_ra4t1_uart_write_byte;
pub const uartWriteStr = ra8_board_fpb_ra4t1_uart_write_str;
pub const uartWriteHex32 = ra8_board_fpb_ra4t1_uart_write_hex32;
pub const uartWriteU32 = ra8_board_fpb_ra4t1_uart_write_u32;
pub const cpuid = ra8_board_fpb_ra4t1_cpuid;
pub const delayCycles = ra8_board_fpb_ra4t1_delay_cycles;

test "fpb_ra4t1 helpers" {
    try std.testing.expectEqual(@as(u32, (1 << 23) | (1 << 7)), ledPcntr1Val(true));
    try std.testing.expectEqual(@as(u32, 1 << 7), ledPcntr1Val(false));
    try std.testing.expectEqualSlices(u8, "410fd214", &formatHex32(0x410F_D214));
}
