//! IWDT window-mode refresh demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_iwdt_demo_baud: u32 = 115200;
const k_iwdt_demo_poll_ms: u32 = 50;
const k_iwdt_demo_window_low: u16 = 0x0400;
const k_iwdt_demo_window_high: u16 = 0x0C00;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

extern fn ra8_iwdt_init() callconv(.c) u16;
extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
extern fn ra8_iwdt_clear_status() callconv(.c) u16;
extern fn ra8_iwdt_get_counter(out_counter: *u16) callconv(.c) u16;

const s_msg_refresh = "iwdt: refresh in window\r\n";
const s_msg_boot = "iwdt: poll counter\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = k_iwdt_demo_baud, .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn inWindow(counter: u16) bool {
    return counter >= k_iwdt_demo_window_low and counter <= k_iwdt_demo_window_high;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(s_msg_boot);
    if (ra8_iwdt_init() != k_ra8_ok) panicHalt();
    while (true) {
        var counter: u16 = 0;
        if (ra8_iwdt_get_counter(&counter) != k_ra8_ok) break;
        if (inWindow(counter)) {
            ra8_iwdt_refresh_deferred();
            if (ra8_iwdt_clear_status() != k_ra8_ok) break;
            if (board.leds.toggle(k_ra8_board_led1) != k_ra8_ok) break;
            if (board.console.write(s_msg_refresh) != k_ra8_ok) break;
        }
        core.time.delayMs(k_iwdt_demo_poll_ms);
    }
    panicHalt();
}
