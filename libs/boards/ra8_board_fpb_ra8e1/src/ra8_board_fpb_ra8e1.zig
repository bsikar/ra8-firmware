//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding FPB-RA8E1 board support package (`R7FA8E1AFDCFB`):
//! HOCO 48 MHz / PLL1 360 MHz clocks, LED1 (P404), LED2 (P408), SW1 (P009),
//! and SCI9_B VCOM TX/RX (`P102`/`P101`).
//! Exposes both legacy flat helpers and the unified `@import("ra8_board")`
//! Zig facade (`RA8FW-2482`, `RA8FW-2475`).
//! Hardware spec: R01UH1129EJ0110 Rev.1.10 / R20UT5474EG0100 Rev.1.00.

const std = @import("std");

pub const Err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const hw_timeout: u16 = 0x203;
    pub const null_ptr: u16 = 0x504;
};

const scb_cpuid_addr: usize = 0xE000_ED00;
const sysc_sckdivcr: usize = 0x4001_E020;
const sysc_sckdivcr2: usize = 0x4001_E024;
const sysc_sckscr: usize = 0x4001_E026;
const sysc_pllccr: usize = 0x4001_E028;
const sysc_pllcr: usize = 0x4001_E02A;
const sysc_hococr: usize = 0x4001_E036;
const sysc_hococr2: usize = 0x4001_E037;
const sysc_oscsf: usize = 0x4001_E03C;
const sysc_prcr_s: usize = 0x4001_E3FA;
const sysc_vbtictlr: usize = 0x4001_EC4C;
const fcache_flwt: usize = 0x4001_C11C;
const mstp_mstpcrb: usize = 0x4020_3004;
const port0_pcntr1: usize = 0x4040_0000;
const port0_pcntr2: usize = 0x4040_0004;
const port4_pcntr1: usize = 0x4040_0080;
const pfs_p009pfs: usize = 0x4040_0824;
const pfs_p101pfs: usize = 0x4040_0844;
const pfs_p102pfs: usize = 0x4040_0848;
const pfs_pwprs: usize = 0x4040_0D14;
const sci9_rdr: usize = 0x4035_8900;
const sci9_tdr: usize = 0x4035_8904;
const sci9_ccr0: usize = 0x4035_8908;
const sci9_ccr1: usize = 0x4035_890C;
const sci9_ccr2: usize = 0x4035_8910;
const sci9_ccr3: usize = 0x4035_8914;
const sci9_csr: usize = 0x4035_8948;
const sci9_cfclr: usize = 0x4035_8968;

const led1_bit: u32 = 1 << 4; // P404
const led2_bit: u32 = 1 << 8; // P408
const sw1_bit: u32 = 1 << 9; // P009 (active low)
const sci9_mstp_bit: u32 = 1 << 22;
const sci9_csr_tdre: u32 = 1 << 29;
const sci9_csr_tend: u32 = 1 << 30;
const sci9_csr_rdrf: u32 = 1 << 31;
const sci9_csr_err_mask: u32 = (1 << 24) | (1 << 27) | (1 << 28); // ORER | FER | PER
const prcr_unlock: u16 = 0xA503;
const prcr_lock: u16 = 0xA500;
const hoco_48mhz: u8 = 0x07;
const uart_idle_nops: u32 = 12000;

var led_state: [2]bool = .{ false, false };
var sysclk_hz: u32 = 48_000_000;

inline fn reg32(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

inline fn reg16(addr: usize) *volatile u16 {
    return @ptrFromInt(addr);
}

inline fn reg8(addr: usize) *volatile u8 {
    return @ptrFromInt(addr);
}

fn initClockHoco48m() void {
    reg16(sysc_prcr_s).* = prcr_unlock;
    reg8(sysc_vbtictlr).* = 0x00;
    reg8(fcache_flwt).* = 0x00;
    reg8(sysc_sckscr).* = 0x01;
    reg8(sysc_hococr).* = 0x01;
    while ((reg8(sysc_oscsf).* & 0x01) != 0) {}
    reg8(sysc_hococr2).* = hoco_48mhz;
    reg8(sysc_hococr).* = 0x00;
    while ((reg8(sysc_oscsf).* & 0x01) == 0) {}
    reg32(sysc_sckdivcr).* = 0x0000_0000;
    reg8(sysc_sckdivcr2).* = 0x00;
    reg8(sysc_sckscr).* = 0x00;
    _ = reg8(sysc_sckscr).*;
    reg16(sysc_prcr_s).* = prcr_lock;
    sysclk_hz = 48_000_000;
}

/// Optional 360 MHz PLL1P clock setup from 48 MHz HOCO (48 / 4 * 30 = 360 MHz).
pub fn initClockPll360m() void {
    initClockHoco48m();
    reg16(sysc_prcr_s).* = prcr_unlock;
    reg8(fcache_flwt).* = 0x05;
    reg8(sysc_pllcr).* = 0x01;
    while ((reg8(sysc_oscsf).* & (1 << 5)) != 0) {}
    reg16(sysc_pllccr).* = (1 << 4) | 0x03 | (@as(u16, 59) << 8);
    reg8(sysc_pllcr).* = 0x00;
    while ((reg8(sysc_oscsf).* & (1 << 5)) == 0) {}
    reg32(sysc_sckdivcr).* = 0x0002_1222;
    reg8(sysc_sckscr).* = 0x05;
    _ = reg8(sysc_sckscr).*;
    reg16(sysc_prcr_s).* = prcr_lock;
    sysclk_hz = 360_000_000;
}

/// Compute SCI_B CCR2 BRR field for a given peripheral clock and baud rate (BGDM=1, ABCS=0 -> /16).
pub fn computeSciBrr(pclk_hz: u32, baud: u32) u8 {
    if (baud == 0 or pclk_hz < baud * 16) return 0;
    const raw = (pclk_hz / (16 * baud));
    if (raw == 0) return 0;
    const val = raw - 1;
    return @intCast(@min(val, 255));
}

fn initSci9VcomBaud(baud: u32) void {
    reg32(mstp_mstpcrb).* &= ~sci9_mstp_bit;
    _ = reg32(mstp_mstpcrb).*;

    reg32(sci9_ccr0).* = 0x0000_0000;
    reg32(sci9_ccr1).* = 0x0000_0030;
    reg32(sci9_ccr3).* = 0x0000_1283;
    if (baud == 115_200 and sysclk_hz == 48_000_000) {
        reg32(sci9_ccr2).* = 0xFF00_0C04;
    } else {
        const brr: u32 = computeSciBrr(sysclk_hz, baud);
        reg32(sci9_ccr2).* = 0xFF00_0004 | (brr << 8);
    }

    reg8(pfs_pwprs).* = 0x00;
    reg8(pfs_pwprs).* = 0x40;
    reg32(pfs_p101pfs).* = 0x0500_0000;
    reg32(pfs_p101pfs).* = 0x0501_0000;
    reg32(pfs_p102pfs).* = 0x0500_0405;
    reg32(pfs_p102pfs).* = 0x0501_0405;
    reg8(pfs_pwprs).* = 0x00;
    reg8(pfs_pwprs).* = 0x80;

    reg32(sci9_ccr0).* = 0x0000_0011; // TE | RE
    ra8_board_fpb_ra8e1_delay_cycles(uart_idle_nops);
}

fn initSci9Vcom() void {
    initSci9VcomBaud(115_200);
}

fn initSw1() void {
    reg32(port0_pcntr1).* &= ~sw1_bit;
    reg8(pfs_pwprs).* = 0x00;
    reg8(pfs_pwprs).* = 0x40;
    reg32(pfs_p009pfs).* = 0x0000_0010; // Input + Pull-Up (PCR=1)
    reg8(pfs_pwprs).* = 0x00;
    reg8(pfs_pwprs).* = 0x80;
}

fn ledPcntr1Val(on: bool) u32 {
    return (if (on) (led1_bit << 16) else 0) | led1_bit;
}

fn port4LedVal(l1: bool, l2: bool) u32 {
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

pub fn ra8_board_fpb_ra8e1_init() void {
    initClockHoco48m();
    led_state = .{ false, false };
    reg32(port4_pcntr1).* = port4LedVal(false, false);
    initSw1();
    initSci9Vcom();
}

pub fn ra8_board_fpb_ra8e1_led1_set(on: bool) void {
    led_state[0] = on;
    reg32(port4_pcntr1).* = port4LedVal(led_state[0], led_state[1]);
}

pub fn ra8_board_fpb_ra8e1_led1_toggle() void {
    ra8_board_fpb_ra8e1_led1_set(!led_state[0]);
}

pub fn ra8_board_fpb_ra8e1_led2_set(on: bool) void {
    led_state[1] = on;
    reg32(port4_pcntr1).* = port4LedVal(led_state[0], led_state[1]);
}

pub fn ra8_board_fpb_ra8e1_led2_toggle() void {
    ra8_board_fpb_ra8e1_led2_set(!led_state[1]);
}

pub fn ra8_board_fpb_ra8e1_sw1_pressed() bool {
    return (reg32(port0_pcntr2).* & sw1_bit) == 0;
}

pub fn ra8_board_fpb_ra8e1_uart_write_byte(byte: u8) void {
    while ((reg32(sci9_csr).* & sci9_csr_tdre) == 0) {}
    reg32(sci9_tdr).* = byte;
}

pub fn ra8_board_fpb_ra8e1_uart_read_byte() ?u8 {
    const csr = reg32(sci9_csr).*;
    if ((csr & sci9_csr_err_mask) != 0) {
        reg32(sci9_cfclr).* = csr & sci9_csr_err_mask;
    }
    if ((csr & sci9_csr_rdrf) == 0) return null;
    const b: u8 = @truncate(reg32(sci9_rdr).*);
    reg32(sci9_cfclr).* = sci9_csr_rdrf;
    return b;
}

pub fn ra8_board_fpb_ra8e1_uart_flush() void {
    while ((reg32(sci9_csr).* & sci9_csr_tend) == 0) {}
}

pub fn ra8_board_fpb_ra8e1_uart_write_str(str: []const u8) void {
    for (str) |ch| {
        ra8_board_fpb_ra8e1_uart_write_byte(ch);
    }
}

pub fn ra8_board_fpb_ra8e1_uart_write_hex32(value: u32) void {
    for (formatHex32(value)) |ch| {
        ra8_board_fpb_ra8e1_uart_write_byte(ch);
    }
}

pub fn ra8_board_fpb_ra8e1_uart_write_u32(value: u32) void {
    var buf: [10]u8 = undefined;
    var idx: usize = 0;
    var v = value;
    if (v == 0) {
        ra8_board_fpb_ra8e1_uart_write_byte('0');
        return;
    }
    while (v != 0 and idx < buf.len) {
        buf[idx] = '0' + @as(u8, @intCast(v % 10));
        idx += 1;
        v /= 10;
    }
    while (idx > 0) {
        idx -= 1;
        ra8_board_fpb_ra8e1_uart_write_byte(buf[idx]);
    }
}

pub fn ra8_board_fpb_ra8e1_cpuid() u32 {
    return reg32(scb_cpuid_addr).*;
}

pub fn ra8_board_fpb_ra8e1_delay_cycles(cycles: u32) void {
    var i: u32 = 0;
    while (i < cycles) : (i += 1) {
        asm volatile ("nop");
    }
}

// Legacy flat camelCase aliases (preserved for existing examples).
pub const init = ra8_board_fpb_ra8e1_init;
pub const led1Set = ra8_board_fpb_ra8e1_led1_set;
pub const led1Toggle = ra8_board_fpb_ra8e1_led1_toggle;
pub const led2Set = ra8_board_fpb_ra8e1_led2_set;
pub const led2Toggle = ra8_board_fpb_ra8e1_led2_toggle;
pub const sw1Pressed = ra8_board_fpb_ra8e1_sw1_pressed;
pub const uartWriteByte = ra8_board_fpb_ra8e1_uart_write_byte;
pub const uartReadByte = ra8_board_fpb_ra8e1_uart_read_byte;
pub const uartWriteStr = ra8_board_fpb_ra8e1_uart_write_str;
pub const uartWriteHex32 = ra8_board_fpb_ra8e1_uart_write_hex32;
pub const uartWriteU32 = ra8_board_fpb_ra8e1_uart_write_u32;
pub const cpuid = ra8_board_fpb_ra8e1_cpuid;
pub const delayCycles = ra8_board_fpb_ra8e1_delay_cycles;

// Unified `@import("ra8_board")` Zig facade (`RA8FW-2482`).
pub fn tryInit() u16 {
    ra8_board_fpb_ra8e1_init();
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
            .name = "FPB-RA8E1",
            .doc_rev = "R20UT5474EG0100 Rev.1.00",
            .mcu = "R7FA8E1AFDCFB",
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
            led1 => 0x0404,
            led2 => 0x0408,
            else => return Err.invalid_arg,
        };
        return Err.ok;
    }

    pub fn init(led: u8) u16 {
        if (led >= count) return Err.invalid_arg;
        led_state[led] = false;
        reg32(port4_pcntr1).* = port4LedVal(led_state[0], led_state[1]);
        return Err.ok;
    }

    pub fn set(led: u8, on_state: bool) u16 {
        if (led >= count) return Err.invalid_arg;
        led_state[led] = on_state;
        reg32(port4_pcntr1).* = port4LedVal(led_state[0], led_state[1]);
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
        out_pin.* = 0x0009;
        return Err.ok;
    }

    pub fn init(sw: u8) u16 {
        if (sw != sw1) return Err.invalid_arg;
        initSw1();
        return Err.ok;
    }

    pub fn read(sw: u8, out_pressed: *u8) u16 {
        if (sw != sw1) return Err.invalid_arg;
        out_pressed.* = @intFromBool(ra8_board_fpb_ra8e1_sw1_pressed());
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
        ra8_board_fpb_ra8e1_uart_write_str(data);
        return Err.ok;
    }

    pub fn read(out: []u8, out_len: *usize) u16 {
        var count: usize = 0;
        while (count < out.len) {
            const b = ra8_board_fpb_ra8e1_uart_read_byte() orelse break;
            out[count] = b;
            count += 1;
        }
        out_len.* = count;
        return Err.ok;
    }

    pub fn flush() u16 {
        ra8_board_fpb_ra8e1_uart_flush();
        return Err.ok;
    }
};

pub const time = struct {
    pub fn delayCycles(cycles: u32) void {
        ra8_board_fpb_ra8e1_delay_cycles(cycles);
    }

    pub fn delayUs(microseconds: u32) void {
        const iters_per_us: u64 = @max(@as(u64, 1), @as(u64, sysclk_hz) / 4_000_000);
        const total = @as(u64, microseconds) * iters_per_us;
        ra8_board_fpb_ra8e1_delay_cycles(@intCast(@min(total, @as(u64, 0xFFFF_FFFF))));
    }

    pub fn delayMs(milliseconds: u32) void {
        var i: u32 = 0;
        while (i < milliseconds) : (i += 1) {
            delayUs(1000);
        }
    }
};

test "fpb_ra8e1 helpers and unified board facade" {
    try std.testing.expectEqual(@as(u32, (1 << 20) | (1 << 4)), ledPcntr1Val(true));
    try std.testing.expectEqual(@as(u32, 1 << 4), ledPcntr1Val(false));
    try std.testing.expectEqual(@as(u32, (1 << 24) | (1 << 8) | (1 << 4)), port4LedVal(false, true));
    try std.testing.expectEqualSlices(u8, "410fd232", &formatHex32(0x410F_D232));
    try std.testing.expectEqual(@as(u8, 25), computeSciBrr(48_000_000, 115_200));

    var bi: info.BoardInfo = undefined;
    try std.testing.expectEqual(Err.ok, info.get(&bi));
    try std.testing.expectEqualStrings("FPB-RA8E1", std.mem.span(bi.name));

    var p: u16 = 0;
    try std.testing.expectEqual(Err.ok, leds.pin(leds.led1, &p));
    try std.testing.expectEqual(@as(u16, 0x0404), p);
    try std.testing.expectEqual(Err.ok, leds.pin(leds.led2, &p));
    try std.testing.expectEqual(@as(u16, 0x0408), p);
    try std.testing.expectEqual(Err.invalid_arg, leds.pin(2, &p));
    try std.testing.expectEqual(Err.ok, switches.pin(switches.sw1, &p));
    try std.testing.expectEqual(@as(u16, 0x0009), p);

    try std.testing.expect(@hasDecl(@This(), "init"));
    try std.testing.expect(@hasDecl(@This(), "tryInit"));
    try std.testing.expect(@hasDecl(leds, "toggle"));
    try std.testing.expect(@hasDecl(console, "write"));
    try std.testing.expect(@hasDecl(console, "read"));
    try std.testing.expect(@hasDecl(time, "delayMs"));
}
