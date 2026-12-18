//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `rtc` peripheral register definitions and MMIO accessors.

pub const ra8_rtc_addr_t = usize;
pub const k_ra8_rtc_base_addr: ra8_rtc_addr_t = 0x40202000;

pub const r_rtc_regs_t = extern struct {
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

pub const ra8_rtc_layout_t = u8;
pub const k_ra8_rtc_layout_size: ra8_rtc_layout_t = 0x80;
pub const k_ra8_rtc_layout_off_rcr1: ra8_rtc_layout_t = 0x22;
pub const k_ra8_rtc_layout_off_rcr2: ra8_rtc_layout_t = 0x24;
pub const k_ra8_rtc_layout_off_rcr4: ra8_rtc_layout_t = 0x28;
pub const k_ra8_rtc_layout_off_rfrh: ra8_rtc_layout_t = 0x2A;
pub const k_ra8_rtc_layout_off_radj: ra8_rtc_layout_t = 0x2E;
pub const k_ra8_rtc_layout_off_rtccr: ra8_rtc_layout_t = 0x40;
pub const k_ra8_rtc_layout_off_cp: ra8_rtc_layout_t = 0x50;

pub inline fn ra8_rtc() *volatile r_rtc_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_rtc_base_addr)));
}

pub const ra8_rcr1_bit_t = u8;
pub const k_ra8_rcr1_bit_aie: ra8_rcr1_bit_t = 0;
pub const k_ra8_rcr1_bit_cie: ra8_rcr1_bit_t = 1;
pub const k_ra8_rcr1_bit_pie: ra8_rcr1_bit_t = 2;
pub const k_ra8_rcr1_bit_rtcos: ra8_rcr1_bit_t = 3;
pub const k_ra8_rcr1_bit_pes_lo: ra8_rcr1_bit_t = 4;

pub const ra8_rcr2_bit_t = u8;
pub const k_ra8_rcr2_bit_start: ra8_rcr2_bit_t = 0;
pub const k_ra8_rcr2_bit_reset: ra8_rcr2_bit_t = 1;
pub const k_ra8_rcr2_bit_adj30: ra8_rcr2_bit_t = 2;
pub const k_ra8_rcr2_bit_rtcoe: ra8_rcr2_bit_t = 3;
pub const k_ra8_rcr2_bit_aadje: ra8_rcr2_bit_t = 4;
pub const k_ra8_rcr2_bit_aadjp: ra8_rcr2_bit_t = 5;
pub const k_ra8_rcr2_bit_hr24: ra8_rcr2_bit_t = 6;
pub const k_ra8_rcr2_bit_cntmd: ra8_rcr2_bit_t = 7;

pub const ra8_rcr4_bit_t = u8;
pub const k_ra8_rcr4_bit_rcksel: ra8_rcr4_bit_t = 0;
pub const k_ra8_rcr4_bit_ropsel: ra8_rcr4_bit_t = 7;
