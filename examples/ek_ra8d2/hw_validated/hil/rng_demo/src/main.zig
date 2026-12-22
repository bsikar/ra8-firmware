//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! PSA crypto PRNG stub demo for EK-RA8D2.
//! [Ring 6 / APP] {World: S}

const k_ra8_ok: u32 = 0;
const k_ra8_err_hw_error: u32 = 0x204;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_led1: u8 = 0;

const k_rng_demo_baud: u32 = 115200;
const k_rng_demo_period_ms: u32 = 1000;
const k_rng_demo_bytes_per_line: usize = 32;

const Ra8BoardBringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const Ra8BoardBringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
inline fn fw_crypto_init() u32 {
    const Abi = struct {
        extern fn fw_crypto_init() callconv(.c) u16;
    };
    return @intCast(Abi.fw_crypto_init());
}
inline fn fw_crypto_random(out_buf: [*]u8, out_len: usize) u32 {
    const Abi = struct {
        extern fn fw_crypto_random(out_buf: [*]u8, out_len: usize) callconv(.c) u16;
    };
    return @intCast(Abi.fw_crypto_random(out_buf, out_len));
}

const s_rng_demo_prefix = "rng: ";
const s_rng_demo_eol = "\r\n";
const s_rng_demo_pass_msg = "rng: PRNG stub OK (deterministic, NOT entropy)\r\n";

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn nibbleToHex(nibble: u8) u8 {
    const n = nibble & 0x0F;
    return if (n < 10) '0' + n else 'a' + (n - 10);
}

fn setupOrHalt() void {
    const cfg: Ra8BoardBringupCfg = .{ .console_baud = k_rng_demo_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (fw_crypto_init() != k_ra8_ok) panicHalt();
}

fn emitOneLine() u32 {
    var rng: [k_rng_demo_bytes_per_line]u8 = @splat(0);
    var hex: [k_rng_demo_bytes_per_line * 2]u8 = @splat(0);

    if (fw_crypto_random(&rng, rng.len) != k_ra8_ok) return k_ra8_err_hw_error;
    var all_same = true;
    for (rng[1..]) |b| {
        if (b != rng[0]) {
            all_same = false;
            break;
        }
    }
    if (all_same) {
        const fail_banner = "rng_demo: FAIL stuck\r\n";
        _ = ra8_board_uart_console_write(fail_banner, fail_banner.len);
        return k_ra8_err_hw_error;
    }
    for (rng, 0..) |b, i| {
        hex[i * 2] = nibbleToHex(b >> 4);
        hex[i * 2 + 1] = nibbleToHex(b);
    }
    if (ra8_board_uart_console_write(s_rng_demo_prefix, s_rng_demo_prefix.len) != k_ra8_ok) return k_ra8_err_hw_error;
    if (ra8_board_uart_console_write(&hex, hex.len) != k_ra8_ok) return k_ra8_err_hw_error;
    if (ra8_board_uart_console_write(s_rng_demo_eol, s_rng_demo_eol.len) != k_ra8_ok) return k_ra8_err_hw_error;
    _ = ra8_board_uart_console_write(s_rng_demo_pass_msg, s_rng_demo_pass_msg.len);
    return k_ra8_ok;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    while (true) {
        if (emitOneLine() != k_ra8_ok) break;
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_rng_demo_period_ms);
    }
    panicHalt();
}
