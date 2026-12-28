//! GPT free-running timer capture demo for the EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const k_ra8_ok: u16 = 0;
const k_ra8_err_hw_error: u16 = 516;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;

const timer_demo_baud: u32 = 115200;
const timer_demo_period_ms: u32 = 1000;
const timer_demo_capture_ms: u32 = 50;
const timer_demo_gpt_channel: u8 = 0;
const timer_demo_gpt_period: u32 = 0xFFFFFFFF;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    return @truncate(board.abi.ra8_board_uart_console_write(data, len));
}
const ra8_board_led_toggle = board.leds.toggle;
extern fn ra8_gpt_start_free_run(channel: u8, period: u32) callconv(.c) u16;
const ra8_gpt_read = hal.abi.ra8_gpt_read;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;

const prefix = "gpt: period=";
const eol = "\r\n";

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
    return timer_demo_gpt_period - start + stop + 1;
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = timer_demo_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_gpt_start_free_run(timer_demo_gpt_channel, timer_demo_gpt_period) != k_ra8_ok) panicHalt();
}

fn oneCapture() u16 {
    var start: u32 = 0;
    var stop: u32 = 0;
    if (ra8_gpt_read(timer_demo_gpt_channel, &start) != k_ra8_ok) return k_ra8_err_hw_error;
    _ = ra8_board_led_toggle(k_ra8_board_led1);
    ra8_delay_ms(timer_demo_capture_ms);
    if (ra8_gpt_read(timer_demo_gpt_channel, &stop) != k_ra8_ok) return k_ra8_err_hw_error;
    const delta = timerDelta(start, stop);
    var hex: [8]u8 = @splat(0);
    wordToHex(delta, &hex);
    if (ra8_board_uart_console_write(prefix.ptr, prefix.len) != k_ra8_ok) return k_ra8_err_hw_error;
    if (ra8_board_uart_console_write(&hex, hex.len) != k_ra8_ok) return k_ra8_err_hw_error;
    return ra8_board_uart_console_write(eol.ptr, eol.len);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    while (true) {
        if (oneCapture() != k_ra8_ok) break;
        ra8_delay_ms(timer_demo_period_ms);
    }
    panicHalt();
}
