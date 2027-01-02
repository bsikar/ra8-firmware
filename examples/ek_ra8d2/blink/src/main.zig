const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const blink_cpu_hz_at_reset: u32 = 8_400_000;
const blink_half_period_ms: u32 = 500;

pub export var g_blink_tick: u32 = 0;
pub export var g_blink_err: u32 = 0;

fn panicHalt() noreturn {
    const err_ptr: *volatile u32 = &g_blink_err;
    err_ptr.* +%= 1;
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    if (core.time.init(blink_cpu_hz_at_reset) != core.err.ok) panicHalt();
    if (board.leds.init(board.leds.led1) != core.err.ok) panicHalt();
    hal.isr.enableGlobals();

    const tick: *volatile u32 = &g_blink_tick;
    while (true) {
        if (board.leds.toggle(board.leds.led1) != core.err.ok) break;
        tick.* += 1;
        core.time.delayMs(blink_half_period_ms);
    }
    panicHalt();
}
