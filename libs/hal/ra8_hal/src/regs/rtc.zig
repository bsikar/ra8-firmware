//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `rtc` peripheral register definitions and MMIO accessors.

pub const Ra8RtcAddr = usize;
pub const k_ra8_rtc_base_addr: Ra8RtcAddr = 0x40202000;

pub const RRtcRegs = extern struct {
    R64CNT: u8,
    _r0: u8,
    RSECCNT: u8,
    _r1: u8,
    RMINCNT: u8,
    _r2: u8,
    RHRCNT: u8,
    _r3: u8,
    RWKCNT: u8,
    _r4: u8,
    RDAYCNT: u8,
    _r5: u8,
    RMONCNT: u8,
    _r6: u8,
    RYRCNT: u16,
    RSECAR: u8,
    _r7: u8,
    RMINAR: u8,
    _r8: u8,
    RHRAR: u8,
    _r9: u8,
    RWKAR: u8,
    _ra: u8,
    RDAYAR: u8,
    _rb: u8,
    RMONAR: u8,
    _rc: u8,
    RYRAR: u16,
    RYRAREN: u8,
    _rd: u8,
    _r10: [2]u8,
    RCR1: u8,
    _r11: u8,
    RCR2: u8,
    _r12: [3]u8,
    RCR4: u8,
    _r13: u8,
    RFRH: u16,
    RFRL: u16,
    RADJ: u8,
    _r14: u8,
    RADJ2: u16,
    _r15: [7]u16,
    RTCCR: [12]u8,
    _r16: [2]u16,
    CP: [48]u8,
};

pub const Ra8RtcLayout = u8;
pub const k_ra8_rtc_layout_size: Ra8RtcLayout = 0x80;
pub const k_ra8_rtc_layout_off_rcr1: Ra8RtcLayout = 0x22;
pub const k_ra8_rtc_layout_off_rcr2: Ra8RtcLayout = 0x24;
pub const k_ra8_rtc_layout_off_rcr4: Ra8RtcLayout = 0x28;
pub const k_ra8_rtc_layout_off_rfrh: Ra8RtcLayout = 0x2A;
pub const k_ra8_rtc_layout_off_radj: Ra8RtcLayout = 0x2E;
pub const k_ra8_rtc_layout_off_rtccr: Ra8RtcLayout = 0x40;
pub const k_ra8_rtc_layout_off_cp: Ra8RtcLayout = 0x50;

pub inline fn ra8_rtc() *volatile RRtcRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_rtc_base_addr)));
}

pub const Ra8Rcr1Bit = u8;
pub const k_ra8_rcr1_bit_aie: Ra8Rcr1Bit = 0;
pub const k_ra8_rcr1_bit_cie: Ra8Rcr1Bit = 1;
pub const k_ra8_rcr1_bit_pie: Ra8Rcr1Bit = 2;
pub const k_ra8_rcr1_bit_rtcos: Ra8Rcr1Bit = 3;
pub const k_ra8_rcr1_bit_pes_lo: Ra8Rcr1Bit = 4;

pub const Ra8Rcr2Bit = u8;
pub const k_ra8_rcr2_bit_start: Ra8Rcr2Bit = 0;
pub const k_ra8_rcr2_bit_reset: Ra8Rcr2Bit = 1;
pub const k_ra8_rcr2_bit_adj30: Ra8Rcr2Bit = 2;
pub const k_ra8_rcr2_bit_rtcoe: Ra8Rcr2Bit = 3;
pub const k_ra8_rcr2_bit_aadje: Ra8Rcr2Bit = 4;
pub const k_ra8_rcr2_bit_aadjp: Ra8Rcr2Bit = 5;
pub const k_ra8_rcr2_bit_hr24: Ra8Rcr2Bit = 6;
pub const k_ra8_rcr2_bit_cntmd: Ra8Rcr2Bit = 7;

pub const Ra8Rcr4Bit = u8;
pub const k_ra8_rcr4_bit_rcksel: Ra8Rcr4Bit = 0;
pub const k_ra8_rcr4_bit_ropsel: Ra8Rcr4Bit = 7;

// Phase B compat aliases for external callers outside libs/hal.
pub const r_rtc_regs_t = RRtcRegs;
