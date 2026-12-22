// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! HAL SysTick + DWT timebase demo for EK-RA8D2 (SCI8 @ 115200).

const k_demo_baud: u32 = 115200;
const k_demo_period_ms: u32 = 1000;
const k_demo_tick_hz: u32 = 1000;
const k_demo_u32_digits: usize = 10;
const k_demo_hz_per_mhz: u32 = 1000000;
const k_demo_dec_base: u32 = 10;

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_systick_clk_cpu: u8 = 1;

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_systick_reload_for(cpu_hz: u32, tick_hz: u32, out_reload: *u32) callconv(.c) u16;
extern fn ra8_systick_configure(reload: u32, src: u8, tick_irq: bool) callconv(.c) u16;
extern fn ra8_dwt_cyccnt_enable() callconv(.c) void;
extern fn ra8_dwt_cyccnt_reset() callconv(.c) void;
extern fn ra8_dwt_cyccnt_read() callconv(.c) u32;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_isr_globals_enable() callconv(.c) void;

fn demoPanicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn demoEmit(data: []const u8) void {
    if (data.len == 0) return;
    _ = ra8_board_uart_console_write(data.ptr, data.len);
}

fn demoEmitU32(value_in: u32) void {
    var buf: [k_demo_u32_digits]u8 = @splat(0);
    var idx: usize = k_demo_u32_digits;
    var value = value_in;

    if (value == 0) {
        idx -= 1;
        buf[idx] = '0';
    } else {
        for (0..k_demo_u32_digits) |_| {
            if (value == 0) break;
            idx -= 1;
            buf[idx] = '0' + @as(u8, @intCast(value % k_demo_dec_base));
            value /= k_demo_dec_base;
        }
    }

    demoEmit(buf[idx..k_demo_u32_digits]);
}

fn demoSetupOrHalt(out_cpuclk_hz: *u32) void {
    const bringup_cfg = BringupCfg{
        .console_baud = k_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) {
        demoPanicHalt();
    }
    const cpuclk0_hz = bringup_out.cpuclk0_hz;

    ra8_dwt_cyccnt_enable();

    var reload: u32 = 0;
    if (ra8_systick_reload_for(cpuclk0_hz, k_demo_tick_hz, &reload) != k_ra8_ok) {
        demoPanicHalt();
    }
    if (ra8_systick_configure(reload, k_ra8_systick_clk_cpu, true) != k_ra8_ok) {
        demoPanicHalt();
    }

    demoEmit("reload=");
    demoEmitU32(reload);
    demoEmit("\r\n");

    out_cpuclk_hz.* = cpuclk0_hz;
}

fn demoEmitMeasurement(cpuclk_hz: u32) void {
    var cycles_per_us = cpuclk_hz / k_demo_hz_per_mhz;
    if (cycles_per_us == 0) cycles_per_us = 1;

    ra8_dwt_cyccnt_reset();
    ra8_delay_ms(k_demo_period_ms);
    const cycles = ra8_dwt_cyccnt_read();
    const micros = cycles / cycles_per_us;

    demoEmit("hal timebase ms=");
    demoEmitU32(k_demo_period_ms);
    demoEmit(" cycles=");
    demoEmitU32(cycles);
    demoEmit(" us=");
    demoEmitU32(micros);
    demoEmit("\r\n");
}

pub fn main() void {
    var cpuclk0_hz: u32 = 0;
    demoSetupOrHalt(&cpuclk0_hz);
    ra8_isr_globals_enable();

    while (true) {
        demoEmitMeasurement(cpuclk0_hz);
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) {
            break;
        }
    }

    demoPanicHalt();
}
