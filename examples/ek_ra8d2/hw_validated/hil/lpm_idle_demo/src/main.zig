//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sleep-mode wake-count demo for the bare EK-RA8D2.

const ra8_err_t = u16;
const k_ra8_ok: ra8_err_t = 0;
const k_ra8_err_hw_error: ra8_err_t = 0x204;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;
const k_ra8_lpm_dcssmode_128us: u8 = 1;
const k_ra8_lpm_ss2lp_default: u8 = 0;
const k_ra8_sleep_mode_sleep: u8 = 0;

const k_lpm_demo_baud: u32 = 115200;
const k_lpm_demo_period_ms: u32 = 100;
const k_lpm_demo_nibble_mask: u8 = 0x0F;
const k_lpm_demo_nibble_shift: u5 = 4;
const k_lpm_demo_alpha_thresh: u8 = 10;
const k_lpm_demo_hex_per_word: usize = 8;

const ra8_board_bringup_cfg_t = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const ra8_board_bringup_out_t = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const ra8_lpm_config_t = extern struct {
    io_port_keep: bool,
    opa_bus_keep: bool,
    sscr_fast_return: bool,
    dcdc_softstart: u8,
    sscr_low_power: u8,
};

inline fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const ra8_board_bringup_cfg_t, out: *ra8_board_bringup_out_t) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(msg: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(msg, len));
}
inline fn ra8_board_led_toggle(led: u8) ra8_err_t {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_lpm_prcr_unlock() callconv(.c) ra8_err_t;
extern fn ra8_lpm_prcr_relock() callconv(.c) ra8_err_t;
extern fn ra8_lpm_init(cfg: *const ra8_lpm_config_t) callconv(.c) ra8_err_t;
extern fn ra8_lpm_enter_sleep(mode: u8) callconv(.c) ra8_err_t;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const s_lpm_demo_prefix = "lpm: wake_count=";
const s_lpm_demo_eol = "\r\n";

var s_wake_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn nibbleToHex(nibble: u8) u8 {
    const n = nibble & k_lpm_demo_nibble_mask;
    if (n < k_lpm_demo_alpha_thresh) return '0' + n;
    return 'a' + (n - k_lpm_demo_alpha_thresh);
}

fn wordToHex(v: u32, dst: *[k_lpm_demo_hex_per_word]u8) void {
    var i: usize = 0;
    while (i < k_lpm_demo_hex_per_word) : (i += 1) {
        const shift: u5 = @intCast((k_lpm_demo_hex_per_word - 1 - i) * k_lpm_demo_nibble_shift);
        const nib: u8 = @intCast((v >> shift) & k_lpm_demo_nibble_mask);
        dst[i] = nibbleToHex(nib);
    }
}

fn setupOrHalt() void {
    const cfg: ra8_board_bringup_cfg_t = .{
        .console_baud = k_lpm_demo_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var out: ra8_board_bringup_out_t = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();

    const lpm_cfg: ra8_lpm_config_t = .{
        .io_port_keep = false,
        .opa_bus_keep = true,
        .sscr_fast_return = false,
        .dcdc_softstart = k_ra8_lpm_dcssmode_128us,
        .sscr_low_power = k_ra8_lpm_ss2lp_default,
    };
    if (ra8_lpm_prcr_unlock() != k_ra8_ok) panicHalt();
    const lpm_err = ra8_lpm_init(&lpm_cfg);
    if (ra8_lpm_prcr_relock() != k_ra8_ok) panicHalt();
    if (lpm_err != k_ra8_ok) panicHalt();
}

fn oneWake() ra8_err_t {
    if (ra8_lpm_prcr_unlock() != k_ra8_ok) return k_ra8_err_hw_error;
    const sleep_err = ra8_lpm_enter_sleep(k_ra8_sleep_mode_sleep);
    if (ra8_lpm_prcr_relock() != k_ra8_ok) return k_ra8_err_hw_error;
    if (sleep_err != k_ra8_ok) return k_ra8_err_hw_error;

    ra8_delay_ms(k_lpm_demo_period_ms);
    s_wake_count += 1;

    var hex: [k_lpm_demo_hex_per_word]u8 = @splat(0);
    wordToHex(s_wake_count, &hex);

    _ = ra8_board_uart_console_write(s_lpm_demo_prefix.ptr, s_lpm_demo_prefix.len);
    _ = ra8_board_uart_console_write(&hex, hex.len);
    _ = ra8_board_uart_console_write(s_lpm_demo_eol.ptr, s_lpm_demo_eol.len);
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    while (true) {
        if (oneWake() != k_ra8_ok) break;
        _ = ra8_board_led_toggle(k_ra8_board_led1);
    }
    panicHalt();
}
