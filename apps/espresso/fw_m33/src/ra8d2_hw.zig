//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap RA8D2 Cortex-M33 peripheral MMIO constants and dependency-injected
//! hardware operations table.
//!
//! Hardware Reference:
//!   docs/reference/ra8d2-hardware-user-manual.pdf (R01UH1065EJ)
//!   - POEG (Port Output Enable for GPT): base 0x4021_2000, POEGG.SSF (bit 3)
//!     with W0C-preserving writes for PIDF/IOCF/OSTPF (bits 2:0)
//!   - IWDT (Independent Watchdog Timer): base 0x4020_2200, IWDTRR 0x00 -> 0xFF
//!   - WDT1 (Cortex-M33 Watchdog Timer): base 0x4020_2700, WDTRR 0x00 -> 0xFF
//!   - RTC  (Realtime Clock, VBATT 32.768 kHz): base 0x4020_2000, BCD calendar & alarm
//!   - ADC_B (12/16-bit SAR ADC): base 0x4033_8000, ratiometric pressure channel
//!   - SPI0 (MAX31865 PT1000 RTD): base 0x4035_C000
//!   - IPC  (Dual-core M33 <-> M85): base 0x4002_0000, shared SRAM 0x2210_0000

const std = @import("std");
const ac = @import("ac_zero_cross.zig");
const rtc = @import("rtc_schedule.zig");
const switches = @import("switches.zig");

/// RA8D2 peripheral base addresses per R01UH1065EJ.
pub const Ra8d2Base = struct {
    pub const ipc: usize = 0x4002_0000;
    pub const rtc_base: usize = 0x4020_2000;
    pub const iwdt: usize = 0x4020_2200;
    pub const wdt1: usize = 0x4020_2700;
    pub const poeg0: usize = 0x4021_2000;
    pub const adc_b: usize = 0x4033_8000;
    pub const spi0: usize = 0x4035_C000;
    pub const shared_sram: usize = 0x2210_0000;
};

/// POEG register layout (R01UH1065EJ, POEG section).
pub const PoegRegs = extern struct {
    POEGG: u32,
};

pub const poeg_pidf_mask: u32 = 1 << 0;
pub const poeg_iocf_mask: u32 = 1 << 1;
pub const poeg_ostpf_mask: u32 = 1 << 2;
/// Bits [2:0] are Write-0-to-Clear (W0C); writing 1 preserves pending HW fault flags.
pub const poeg_w0c_preserve_mask: u32 = poeg_pidf_mask | poeg_iocf_mask | poeg_ostpf_mask;
pub const poeg_ssf_mask: u32 = 1 << 3;
pub const poeg_st_mask: u32 = 1 << 16;

/// IWDT / WDT1 register layout (R01UH1065EJ, IWDT and WDT sections).
pub const IwdtRegs = extern struct {
    IWDTRR: u8,
    _r0: u8,
    IWDTCR: u16,
    IWDTSR: u16,
    IWDTRCR: u8,
    _r1: u8,
    IWDTCSTPR: u8,
    _r2: u8,
    _r3: u16,
};

pub const Wdt1Regs = extern struct {
    WDTRR: u8,
    _r0: u8,
    WDTCR: u16,
    WDTSR: u16,
    WDTRCR: u8,
    _r1: u8,
    WDTCSTPR: u8,
    _r2: u8,
    _r3: u16,
};

pub const iwdt_refresh_first: u8 = 0x00;
pub const iwdt_refresh_second: u8 = 0xFF;

/// RA8D2 VBATT Hardware RTC register subset (R01UH1065EJ, RTC section).
pub const RtcRegs = extern struct {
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
};

pub const rtc_alarm_enb: u8 = 1 << 7;
pub const rtc_rcr1_aie: u8 = 1 << 0;

/// Perform the mandatory RA8D2 IWDT two-write refresh sequence (R01UH1065EJ).
pub inline fn mmioIwdtRefresh(regs: *volatile IwdtRegs) void {
    regs.IWDTRR = iwdt_refresh_first;
    regs.IWDTRR = iwdt_refresh_second;
}

/// Perform the mandatory RA8D2 WDT1 (0x4020_2700) two-write refresh sequence
/// directly against CPU1's WDT1 block (R01UH1065EJ, WDT section).
pub inline fn mmioWdt1Refresh(regs: *volatile Wdt1Regs) void {
    regs.WDTRR = iwdt_refresh_first;
    regs.WDTRR = iwdt_refresh_second;
}

/// Assert software output-disable (SSF) on a RA8D2 POEG group while writing 1s
/// to W0C status bits [2:0] so concurrent hardware trip flags are never wiped
/// (R01UH1065EJ, POEG section).
pub inline fn mmioPoegAssertShutoff(regs: *volatile PoegRegs) void {
    const cur = regs.POEGG;
    regs.POEGG = cur | poeg_w0c_preserve_mask | poeg_ssf_mask;
}

/// Clear software output-disable (SSF) on a RA8D2 POEG group while writing 1s
/// to W0C status bits [2:0] so pending hardware fault flags are preserved.
pub inline fn mmioPoegClearShutoff(regs: *volatile PoegRegs) void {
    const cur = regs.POEGG;
    regs.POEGG = (cur | poeg_w0c_preserve_mask) & ~poeg_ssf_mask;
}

/// Explicitly clear only the selected W0C status flags (`flag_mask & 0x07`)
/// without disturbing unselected W0C flags or configuration bits.
pub inline fn mmioPoegClearFlags(regs: *volatile PoegRegs, flag_mask: u32) void {
    const cur = regs.POEGG;
    const clear_bits = flag_mask & poeg_w0c_preserve_mask;
    regs.POEGG = (cur | poeg_w0c_preserve_mask) & ~clear_bits;
}

/// Program RA8D2 VBATT RTC weekly alarm (`RWKAR`/`RHRAR`/`RMINAR`/`RSECAR`,
/// R01UH1065EJ RTC section) for unattended Wake-on-Schedule.
pub fn mmioRtcProgramAlarm(regs: *volatile RtcRegs, alarm: rtc.NextAlarm) void {
    regs.RSECAR = rtc.binToBcd(alarm.second) | rtc_alarm_enb;
    regs.RMINAR = rtc.binToBcd(alarm.minute) | rtc_alarm_enb;
    regs.RHRAR = rtc.binToBcd(alarm.hour) | rtc_alarm_enb;
    regs.RWKAR = (alarm.weekday & 0x07) | rtc_alarm_enb;
    regs.RDAYAR = 0;
    regs.RMONAR = 0;
    regs.RYRAREN = 0;
    regs.RCR1 |= rtc_rcr1_aie;
}

/// Read calendar datetime from RA8D2 VBATT RTC registers (R01UH1065EJ).
pub fn mmioRtcReadDatetime(regs: *const volatile RtcRegs) rtc.RtcDatetime {
    const yr_bcd = regs.RYRCNT;
    const yr_ones = yr_bcd & 0x0F;
    const yr_tens = (yr_bcd >> 4) & 0x0F;
    return .{
        .year = 2000 + yr_tens * 10 + yr_ones,
        .month = rtc.bcdToBin(regs.RMONCNT & 0x1F),
        .day = rtc.bcdToBin(regs.RDAYCNT & 0x3F),
        .weekday = regs.RWKCNT & 0x07,
        .hour = rtc.bcdToBin(regs.RHRCNT & 0x3F),
        .minute = rtc.bcdToBin(regs.RMINCNT & 0x7F),
        .second = rtc.bcdToBin(regs.RSECCNT & 0x7F),
    };
}

/// Raw MAX31865 SPI readback (RTD MSB, RTD LSB, Fault Status).
pub const Max31865Raw = struct {
    rtd_msb: u8,
    rtd_lsb: u8,
    fault_reg: u8,
    spi_ok: bool = true,
};

/// Zero-heap hardware operations table allowing `EspressoM33Controller` to run
/// identically on bare-metal RA8D2 M33 MMIO, `ra8-emulator` SIL, and host tests.
pub const HardwareOps = struct {
    ctx: *anyopaque,
    read_max31865: *const fn (ctx: *anyopaque) Max31865Raw,
    read_pressure_adc: *const fn (ctx: *anyopaque) u16,
    read_switches: *const fn (ctx: *anyopaque) switches.RawSwitchLevels,
    apply_actuators: *const fn (ctx: *anyopaque, out: ac.ActuatorOutputs) void,
    refresh_iwdt: *const fn (ctx: *anyopaque) void,
    strobe_tps3823_wdi: *const fn (ctx: *anyopaque) void,
    set_poeg_shutoff: *const fn (ctx: *anyopaque, shutoff: bool) void,
    read_rtc: *const fn (ctx: *anyopaque) rtc.RtcDatetime,
    write_rtc: *const fn (ctx: *anyopaque, dt: rtc.RtcDatetime) void,
    program_rtc_alarm: *const fn (ctx: *anyopaque, alarm: ?rtc.NextAlarm) void,
    save_mram_schedule: *const fn (ctx: *anyopaque, rec: rtc.MramScheduleRecord) void,
};

test "MMIO helpers match RA8D2 POEG W0C, IWDT, WDT1, and RTC register semantics" {
    var poeg = PoegRegs{ .POEGG = 0 };
    mmioPoegAssertShutoff(&poeg);
    // SSF asserted AND W0C bits written as 1 to preserve hardware trip flags.
    try std.testing.expectEqual(poeg_ssf_mask | poeg_w0c_preserve_mask, poeg.POEGG);
    mmioPoegClearShutoff(&poeg);
    try std.testing.expectEqual(poeg_w0c_preserve_mask, poeg.POEGG);
    mmioPoegClearFlags(&poeg, poeg_pidf_mask);
    try std.testing.expectEqual(poeg_iocf_mask | poeg_ostpf_mask, poeg.POEGG);

    var iwdt = std.mem.zeroes(IwdtRegs);
    iwdt.IWDTRR = 0xAA;
    mmioIwdtRefresh(&iwdt);
    try std.testing.expectEqual(iwdt_refresh_second, iwdt.IWDTRR);

    var wdt1 = std.mem.zeroes(Wdt1Regs);
    wdt1.WDTRR = 0x55;
    mmioWdt1Refresh(&wdt1);
    try std.testing.expectEqual(iwdt_refresh_second, wdt1.WDTRR);
    try std.testing.expectEqual(@as(usize, 0x4020_2700), Ra8d2Base.wdt1);

    var rtc_regs = std.mem.zeroes(RtcRegs);
    rtc_regs.RYRCNT = 0x26; // 2026
    rtc_regs.RMONCNT = rtc.binToBcd(12);
    rtc_regs.RDAYCNT = rtc.binToBcd(29);
    rtc_regs.RWKCNT = 2;
    rtc_regs.RHRCNT = rtc.binToBcd(6);
    rtc_regs.RMINCNT = rtc.binToBcd(15);
    rtc_regs.RSECCNT = rtc.binToBcd(30);

    const dt = mmioRtcReadDatetime(&rtc_regs);
    try std.testing.expectEqual(@as(u16, 2026), dt.year);
    try std.testing.expectEqual(@as(u8, 12), dt.month);
    try std.testing.expectEqual(@as(u8, 29), dt.day);
    try std.testing.expectEqual(@as(u8, 6), dt.hour);
    try std.testing.expectEqual(@as(u8, 15), dt.minute);
    try std.testing.expectEqual(@as(u8, 30), dt.second);

    mmioRtcProgramAlarm(&rtc_regs, .{ .weekday = 1, .hour = 6, .minute = 15, .second = 0 });
    try std.testing.expectEqual(@as(u8, 0x01 | rtc_alarm_enb), rtc_regs.RWKAR);
    try std.testing.expectEqual(@as(u8, 0x06 | rtc_alarm_enb), rtc_regs.RHRAR);
    try std.testing.expectEqual(@as(u8, 0x15 | rtc_alarm_enb), rtc_regs.RMINAR);
    try std.testing.expect((rtc_regs.RCR1 & rtc_rcr1_aie) != 0);
}
