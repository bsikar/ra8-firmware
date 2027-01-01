//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding FPB-RA4T1 board support package (`R7FA4T1BB3CFM`):
//! HOCO 20 MHz / PLL 100 MHz clocks, LED1 (P207), LED2 (P213), SW1 (P206),
//! and classic SCI9 VCOM TX/RX (`P109`/`P110`).
//! Exposes legacy C-prefixed helpers, camelCase aliases, AND the unified
//! `@import("ra8_board")` Zig facade (`RA8FW-2482`, `RA8FW-2475`).
//! Hardware spec: R01UH0998EJ / R20UT5264EG0100 Rev.1.00.

const std = @import("std");

pub const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const hw_timeout: u16 = 0x203;
    pub const null_ptr: u16 = 0x504;
};

const scb_cpuid_addr: usize = 0xE000_ED00;
const sysc_sckdivcr: usize = 0x4001_E020;
const sysc_sckscr: usize = 0x4001_E026;
const sysc_pllccr: usize = 0x4001_E028;
const sysc_pllcr: usize = 0x4001_E02A;
const sysc_hococr: usize = 0x4001_E036;
const sysc_hococr2: usize = 0x4001_E037;
const sysc_oscsf: usize = 0x4001_E03C;
const sysc_prcr: usize = 0x4001_E3FE;
const fcache_flwt: usize = 0x4001_C11C;
const mstp_mstpcrb: usize = 0x4008_4004;
const port2_pcntr1: usize = 0x4008_0040;
const port2_pcntr2: usize = 0x4008_0044;
const pfs_p206pfs: usize = 0x4008_0898;
const pfs_p109pfs: usize = 0x4008_0864;
const pfs_p110pfs: usize = 0x4008_0868;
const pfs_pwpr: usize = 0x4008_0D03;
const sci9_smr: usize = 0x4011_8900;
const sci9_brr: usize = 0x4011_8901;
const sci9_scr: usize = 0x4011_8902;
const sci9_tdr: usize = 0x4011_8903;
const sci9_ssr: usize = 0x4011_8904;
const sci9_rdr: usize = 0x4011_8905;
const sci9_scmr: usize = 0x4011_8906;
const sci9_semr: usize = 0x4011_8907;
const sci9_simr1: usize = 0x4011_8909;
const sci9_spmr: usize = 0x4011_890D;
const sci9_mddr: usize = 0x4011_8912;
const sci9_fcr: usize = 0x4011_8914;
const sci9_sptr: usize = 0x4011_8920;

const led1_bit: u32 = 1 << 7; // P207
const led2_bit: u32 = 1 << 13; // P213
const sw1_bit: u32 = 1 << 6; // P206 (active low)
const sci9_mstp_bit: u32 = 1 << 22;
const sci9_ssr_tdre: u8 = 0x80;
const sci9_ssr_rdrf: u8 = 0x40;
const sci9_ssr_err_mask: u8 = 0x38; // ORER | FER | PER
const sci9_ssr_tend: u8 = 0x04;
const prcr_unlock: u16 = 0xA503;
const prcr_lock: u16 = 0xA500;
const hoco_20mhz: u8 = 0x02;
const uart_idle_nops: u32 = 6000;

var led_state: [2]bool = .{ false, false };
var sysclk_hz: u32 = 20_000_000;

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
    sysclk_hz = 20_000_000;
}

/// Optional 100 MHz PLL setup from 20 MHz HOCO (20 / 2 * 10 = 100 MHz).
pub fn initClockPll100m() void {
    initClockHoco20m();
    reg16(sysc_prcr).* = prcr_unlock;
    reg8(fcache_flwt).* = 0x02;
    reg8(sysc_pllcr).* = 0x01;
    while ((reg8(sysc_oscsf).* & (1 << 5)) != 0) {}
    reg16(sysc_pllccr).* = (1 << 4) | 0x01 | (@as(u16, 19) << 8);
    reg8(sysc_pllcr).* = 0x00;
    while ((reg8(sysc_oscsf).* & (1 << 5)) == 0) {}
    reg32(sysc_sckdivcr).* = 0x0001_0010;
    reg8(sysc_sckscr).* = 0x05;
    _ = reg8(sysc_sckscr).*;
    reg16(sysc_prcr).* = prcr_lock;
    sysclk_hz = 100_000_000;
}

/// Compute classic SCI BRR value for `pclk_hz` and `baud` (SEMR.BGDM=0, ABCS=0 -> /32).
pub fn computeClassicSciBrr(pclk_hz: u32, baud: u32) u8 {
    if (baud == 0 or pclk_hz < baud * 32) return 0;
    const raw = pclk_hz / (32 * baud);
    if (raw == 0) return 0;
    return @intCast(@min(raw - 1, 255));
}

fn initSci9VcomBaud(baud: u32) void {
    reg32(mstp_mstpcrb).* &= ~sci9_mstp_bit;
    _ = reg32(mstp_mstpcrb).*;

    reg8(sci9_scr).* = 0x00;
    reg16(sci9_fcr).* = 0xF800;
    reg8(sci9_simr1).* = 0x00;
    reg8(sci9_spmr).* = 0x00;
    reg8(sci9_smr).* = 0x00;
    reg8(sci9_scmr).* = 0xF2;
    reg8(sci9_sptr).* = 0x06;
    if (baud == 115_200 and sysclk_hz == 20_000_000) {
        reg8(sci9_semr).* = 0x04;
        reg8(sci9_brr).* = 4;
        reg8(sci9_mddr).* = 236;
    } else {
        reg8(sci9_semr).* = 0x00;
        reg8(sci9_brr).* = computeClassicSciBrr(sysclk_hz, baud);
        reg8(sci9_mddr).* = 0xFF;
    }

    reg8(pfs_pwpr).* = 0x00;
    reg8(pfs_pwpr).* = 0x40;
    reg32(pfs_p109pfs).* = 0x0500_0405;
    reg32(pfs_p109pfs).* = 0x0501_0405;
    reg32(pfs_p110pfs).* = 0x0500_0000;
    reg32(pfs_p110pfs).* = 0x0501_0000;
    reg8(pfs_pwpr).* = 0x00;
    reg8(pfs_pwpr).* = 0x80;

    reg8(sci9_scr).* = 0x30; // TE | RE
    ra8_board_fpb_ra4t1_delay_cycles(uart_idle_nops);
}

fn initSci9Vcom() void {
    initSci9VcomBaud(115_200);
}

fn initSw1() void {
    reg32(port2_pcntr1).* &= ~sw1_bit;
    reg8(pfs_pwpr).* = 0x00;
    reg8(pfs_pwpr).* = 0x40;
    reg32(pfs_p206pfs).* = 0x0000_0010; // Input + Pull-Up (PCR=1)
    reg8(pfs_pwpr).* = 0x00;
    reg8(pfs_pwpr).* = 0x80;
}

fn ledPcntr1Val(on: bool) u32 {
    return (if (on) (led1_bit << 16) else 0) | led1_bit;
}

fn port2LedVal(l1: bool, l2: bool) u32 {
    var v: u32 = led1_bit | led2_bit;
    if (l1) v |= (led1_bit << 16);
    if (l2) v |= (led2_bit << 16);
    return v;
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

pub fn ra8_board_fpb_ra4t1_init() void {
    initClockHoco20m();
    led_state = .{ false, false };
    reg32(port2_pcntr1).* = port2LedVal(false, false);
    initSw1();
    initSci9Vcom();
}

pub fn ra8_board_fpb_ra4t1_led1_set(on: bool) void {
    led_state[0] = on;
    reg32(port2_pcntr1).* = port2LedVal(led_state[0], led_state[1]);
}

pub fn ra8_board_fpb_ra4t1_led1_toggle() void {
    ra8_board_fpb_ra4t1_led1_set(!led_state[0]);
}

pub fn ra8_board_fpb_ra4t1_led2_set(on: bool) void {
    led_state[1] = on;
    reg32(port2_pcntr1).* = port2LedVal(led_state[0], led_state[1]);
}

pub fn ra8_board_fpb_ra4t1_led2_toggle() void {
    ra8_board_fpb_ra4t1_led2_set(!led_state[1]);
}

pub fn ra8_board_fpb_ra4t1_sw1_pressed() bool {
    return (reg32(port2_pcntr2).* & sw1_bit) == 0;
}

pub fn ra8_board_fpb_ra4t1_uart_write_byte(byte: u8) void {
    while ((reg8(sci9_ssr).* & sci9_ssr_tdre) == 0) {}
    reg8(sci9_tdr).* = byte;
}

pub fn ra8_board_fpb_ra4t1_uart_read_byte() ?u8 {
    const ssr = reg8(sci9_ssr).*;
    if ((ssr & sci9_ssr_err_mask) != 0) {
        reg8(sci9_ssr).* = ssr & ~sci9_ssr_err_mask;
    }
    if ((ssr & sci9_ssr_rdrf) == 0) return null;
    const b = reg8(sci9_rdr).*;
    reg8(sci9_ssr).* = ssr & ~sci9_ssr_rdrf;
    return b;
}

pub fn ra8_board_fpb_ra4t1_uart_flush() void {
    while ((reg8(sci9_ssr).* & sci9_ssr_tend) == 0) {}
}

pub fn ra8_board_fpb_ra4t1_uart_write_str(str: ?[*:0]const u8) void {
    const p = str orelse return;
    var idx: usize = 0;
    while (p[idx] != 0) : (idx += 1) {
        ra8_board_fpb_ra4t1_uart_write_byte(p[idx]);
    }
}

pub fn ra8_board_fpb_ra4t1_uart_write_hex32(value: u32) void {
    for (formatHex32(value)) |ch| {
        ra8_board_fpb_ra4t1_uart_write_byte(ch);
    }
}

pub fn ra8_board_fpb_ra4t1_uart_write_u32(value: u32) void {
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

pub fn ra8_board_fpb_ra4t1_cpuid() u32 {
    return reg32(scb_cpuid_addr).*;
}

pub fn ra8_board_fpb_ra4t1_delay_cycles(cycles: u32) void {
    var i: u32 = 0;
    while (i < cycles) : (i += 1) {
        asm volatile ("nop");
    }
}

// Legacy camelCase aliases.
pub const init = ra8_board_fpb_ra4t1_init;
pub const led1Set = ra8_board_fpb_ra4t1_led1_set;
pub const led1Toggle = ra8_board_fpb_ra4t1_led1_toggle;
pub const led2Set = ra8_board_fpb_ra4t1_led2_set;
pub const led2Toggle = ra8_board_fpb_ra4t1_led2_toggle;
pub const sw1Pressed = ra8_board_fpb_ra4t1_sw1_pressed;
pub const uartWriteByte = ra8_board_fpb_ra4t1_uart_write_byte;
pub const uartReadByte = ra8_board_fpb_ra4t1_uart_read_byte;
pub const uartWriteStr = ra8_board_fpb_ra4t1_uart_write_str;
pub const uartWriteHex32 = ra8_board_fpb_ra4t1_uart_write_hex32;
pub const uartWriteU32 = ra8_board_fpb_ra4t1_uart_write_u32;
pub const cpuid = ra8_board_fpb_ra4t1_cpuid;
pub const delayCycles = ra8_board_fpb_ra4t1_delay_cycles;

// Unified `@import("ra8_board")` Zig facade (`RA8FW-2482`).
pub fn tryInit() u16 {
    ra8_board_fpb_ra4t1_init();
    return Err.ok;
}

pub const info = struct {
    pub const BoardInfo = extern struct {
        name: [*:0]const u8,
        doc_rev: [*:0]const u8,
        mcu: [*:0]const u8,
    };

    pub fn get(out: *BoardInfo) u16 {
        out.* = .{
            .name = "FPB-RA4T1",
            .doc_rev = "R20UT5264EG0100 Rev.1.00",
            .mcu = "R7FA4T1BB3CFM",
        };
        return Err.ok;
    }
};

pub const leds = struct {
    pub const led1: u8 = 0;
    pub const led2: u8 = 1;
    pub const count: u8 = 2;

    pub fn pin(led: u8, out_pin: *u16) u16 {
        out_pin.* = switch (led) {
            led1 => 0x0207,
            led2 => 0x020D,
            else => return Err.invalid_arg,
        };
        return Err.ok;
    }

    pub fn init(led: u8) u16 {
        if (led >= count) return Err.invalid_arg;
        led_state[led] = false;
        reg32(port2_pcntr1).* = port2LedVal(led_state[0], led_state[1]);
        return Err.ok;
    }

    pub fn set(led: u8, on_state: bool) u16 {
        if (led >= count) return Err.invalid_arg;
        led_state[led] = on_state;
        reg32(port2_pcntr1).* = port2LedVal(led_state[0], led_state[1]);
        return Err.ok;
    }

    pub fn on(led: u8) u16 {
        return set(led, true);
    }

    pub fn off(led: u8) u16 {
        return set(led, false);
    }

    pub fn toggle(led: u8) u16 {
        if (led >= count) return Err.invalid_arg;
        return set(led, !led_state[led]);
    }
};

pub const switches = struct {
    pub const sw1: u8 = 0;
    pub const count: u8 = 1;

    pub fn pin(sw: u8, out_pin: *u16) u16 {
        if (sw != sw1) return Err.invalid_arg;
        out_pin.* = 0x0206;
        return Err.ok;
    }

    pub fn init(sw: u8) u16 {
        if (sw != sw1) return Err.invalid_arg;
        initSw1();
        return Err.ok;
    }

    pub fn read(sw: u8, out_pressed: *u8) u16 {
        if (sw != sw1) return Err.invalid_arg;
        out_pressed.* = @intFromBool(ra8_board_fpb_ra4t1_sw1_pressed());
        return Err.ok;
    }
};

pub const console = struct {
    pub fn init(baud: u32) u16 {
        if (baud == 0) return Err.invalid_arg;
        initSci9VcomBaud(baud);
        return Err.ok;
    }

    pub fn write(data: []const u8) u16 {
        for (data) |ch| {
            ra8_board_fpb_ra4t1_uart_write_byte(ch);
        }
        return Err.ok;
    }

    pub fn read(out: []u8, out_len: *usize) u16 {
        var count: usize = 0;
        while (count < out.len) {
            const b = ra8_board_fpb_ra4t1_uart_read_byte() orelse break;
            out[count] = b;
            count += 1;
        }
        out_len.* = count;
        return Err.ok;
    }

    pub fn flush() u16 {
        ra8_board_fpb_ra4t1_uart_flush();
        return Err.ok;
    }
};

pub const time = struct {
    pub fn delayCycles(cycles: u32) void {
        ra8_board_fpb_ra4t1_delay_cycles(cycles);
    }

    pub fn delayUs(microseconds: u32) void {
        const iters_per_us: u64 = @max(@as(u64, 1), @as(u64, sysclk_hz) / 4_000_000);
        const total = @as(u64, microseconds) * iters_per_us;
        ra8_board_fpb_ra4t1_delay_cycles(@intCast(@min(total, @as(u64, 0xFFFF_FFFF))));
    }

    pub fn delayMs(milliseconds: u32) void {
        var i: u32 = 0;
        while (i < milliseconds) : (i += 1) {
            delayUs(1000);
        }
    }
};

test "fpb_ra4t1 helpers and unified board facade" {
    try std.testing.expectEqual(@as(u32, (1 << 23) | (1 << 7)), ledPcntr1Val(true));
    try std.testing.expectEqual(@as(u32, 1 << 7), ledPcntr1Val(false));
    try std.testing.expectEqual(@as(u32, (1 << 29) | (1 << 13) | (1 << 7)), port2LedVal(false, true));
    try std.testing.expectEqualSlices(u8, "410fd214", &formatHex32(0x410F_D214));
    try std.testing.expectEqual(@as(u8, 4), computeClassicSciBrr(20_000_000, 115_200));

    var bi: info.BoardInfo = undefined;
    try std.testing.expectEqual(Err.ok, info.get(&bi));
    try std.testing.expectEqualStrings("FPB-RA4T1", std.mem.span(bi.name));

    var p: u16 = 0;
    try std.testing.expectEqual(Err.ok, leds.pin(leds.led1, &p));
    try std.testing.expectEqual(@as(u16, 0x0207), p);
    try std.testing.expectEqual(Err.ok, leds.pin(leds.led2, &p));
    try std.testing.expectEqual(@as(u16, 0x020D), p);
    try std.testing.expectEqual(Err.invalid_arg, leds.pin(2, &p));
    try std.testing.expectEqual(Err.ok, switches.pin(switches.sw1, &p));
    try std.testing.expectEqual(@as(u16, 0x0206), p);

    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "tryInit"));
    try std.testing.expect(@hasDecl(leds, "toggle"));
    try std.testing.expect(@hasDecl(console, "write"));
    try std.testing.expect(@hasDecl(console, "read"));
    try std.testing.expect(@hasDecl(time, "delayMs"));
}
