//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DOTF (Decryption On The Fly) bring-up + AES self-test demo (EK-RA8D2).
//! [Ring 6 / APP] {World: S}

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led2: u32 = 0x2;

const k_dotf_demo_baud: u32 = 115200;
const k_dotf_demo_period_ms: u32 = 1000;
const k_dotf_demo_ch0: u8 = 0;
const k_dotf_demo_ch1: u8 = 1;
const k_dotf_demo_err_unset: u32 = 0xFFFFFFFF;

const s_dotf_demo_ok_msg = "dotf: ch0/1 init=ok selftest=run ok=Y\r\n";
const s_dotf_demo_bad_msg = "dotf: selftest=FAIL ok=N\r\n";

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub export var g_dotf_ok: u32 = 0;
pub export var g_dotf_init_err: u32 = k_dotf_demo_err_unset;
pub export var g_dotf_reg00: u32 = 0;
pub export var g_dotf_st0_snap: u32 = 0;
pub export var g_dotf_st1_snap: u32 = 0;
pub export var g_dotf_heartbeat: u32 = 0;

inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_toggle(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(id));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_dotf_init() callconv(.c) u16;
extern fn ra8_dotf_run_self_test(channel: u8, out_reg00: ?*u32) callconv(.c) u16;
extern fn ra8_dotf_get_status(channel: u8, out_reg00: ?*u32) callconv(.c) u16;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = k_dotf_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led2,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn verdict(st0_err: u16, st1_err: u16, status_err: u16) u8 {
    return if (st0_err == k_ra8_ok and st1_err == k_ra8_ok and status_err == k_ra8_ok) 1 else 0;
}

fn sample(out_ok: *u8) u16 {
    var st0: u32 = 0;
    const st0_err = ra8_dotf_run_self_test(k_dotf_demo_ch0, &st0);
    @as(*volatile u32, @ptrCast(&g_dotf_st0_snap)).* = st0;

    var st1: u32 = 0;
    const st1_err = ra8_dotf_run_self_test(k_dotf_demo_ch1, &st1);
    @as(*volatile u32, @ptrCast(&g_dotf_st1_snap)).* = st1;

    var reg00: u32 = 0;
    const stat_err = ra8_dotf_get_status(k_dotf_demo_ch0, &reg00);
    @as(*volatile u32, @ptrCast(&g_dotf_reg00)).* = reg00;

    out_ok.* = verdict(st0_err, st1_err, stat_err);
    if (st0_err != k_ra8_ok) return st0_err;
    if (st1_err != k_ra8_ok) return st1_err;
    return stat_err;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    const init_err = ra8_dotf_init();
    @as(*volatile u32, @ptrCast(&g_dotf_init_err)).* = init_err;
    if (init_err != k_ra8_ok) panicHalt();

    while (true) {
        var ok: u8 = 0;
        const err = sample(&ok);
        const good = err == k_ra8_ok and ok != 0;
        @as(*volatile u32, @ptrCast(&g_dotf_ok)).* = if (good) 1 else 0;
        if (good) {
            _ = ra8_board_uart_console_write(s_dotf_demo_ok_msg.ptr, s_dotf_demo_ok_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led1);
        } else {
            _ = ra8_board_uart_console_write(s_dotf_demo_bad_msg.ptr, s_dotf_demo_bad_msg.len);
            _ = ra8_board_led_toggle(k_ra8_board_led2);
        }
        const hb: *volatile u32 = @ptrCast(&g_dotf_heartbeat);
        hb.* +%= 1;
        ra8_delay_ms(k_dotf_demo_period_ms);
    }
}
