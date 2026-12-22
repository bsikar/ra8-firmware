//! GPT free-running timer capture demo for the EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;

const k_timer_demo_baud: u32 = 115200;
const k_timer_demo_period_ms: u32 = 1000;
const k_timer_demo_capture_ms: u32 = 50;
const k_timer_demo_gpt_channel: u8 = 0;
const k_timer_demo_gpt_period: u32 = 0xFFFFFFFF;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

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
extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) u16;
extern fn ra8_gpt_read(channel: u8, out: *u32) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

const k_prefix = "gpt: period=";
const k_eol = "\r\n";

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn nibbleToHex(nibble: u8) u8 {
    const n = nibble & 0x0F;
    return if (n < 10) ('0' + n) else ('a' + n - 10);
}

fn wordToHex(v: u32, dst: *[8]u8) void {
    var i: u8 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        dst[i] = nibbleToHex(@intCast((v >> shift) & 0x0F));
    }
}

fn timerDelta(start: u32, stop: u32) u32 {
    if (stop >= start) return stop - start;
    return k_timer_demo_gpt_period - start + stop + 1;
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = k_timer_demo_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_gpt_start_free_run(k_timer_demo_gpt_channel, k_timer_demo_gpt_period) != k_ra8_ok) panicHalt();
}

fn oneCapture() u16 {
    var start: u32 = 0;
    var stop: u32 = 0;
    if (ra8_gpt_read(k_timer_demo_gpt_channel, &start) != k_ra8_ok) return k_ra8_err_hw_error;
    _ = ra8_board_led_toggle(k_ra8_board_led1);
    ra8_delay_ms(k_timer_demo_capture_ms);
    if (ra8_gpt_read(k_timer_demo_gpt_channel, &stop) != k_ra8_ok) return k_ra8_err_hw_error;
    const delta = timerDelta(start, stop);
    var hex: [8]u8 = @splat(0);
    wordToHex(delta, &hex);
    if (ra8_board_uart_console_write(k_prefix.ptr, k_prefix.len) != k_ra8_ok) return k_ra8_err_hw_error;
    if (ra8_board_uart_console_write(&hex, hex.len) != k_ra8_ok) return k_ra8_err_hw_error;
    return ra8_board_uart_console_write(k_eol.ptr, k_eol.len);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    while (true) {
        if (oneCapture() != k_ra8_ok) break;
        ra8_delay_ms(k_timer_demo_period_ms);
    }
    panicHalt();
}
