//! IWDT window-mode refresh demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_bringup_led1: u32 = 1 << 0;
const iwdt_demo_baud: u32 = 115200;
const iwdt_demo_poll_ms: u32 = 50;
const iwdt_demo_window_low: u16 = 0x0400;
const iwdt_demo_window_high: u16 = 0x0C00;

const BringupCfg = board.bringup.Cfg;
const BringupOut = board.bringup.Rates;

const ra8_iwdt_init = hal.direct.ra8_iwdt_init;
const ra8_iwdt_refresh_deferred = hal.direct.ra8_iwdt_refresh_deferred;
const ra8_iwdt_clear_status = hal.direct.ra8_iwdt_clear_status;
const ra8_iwdt_get_counter = hal.direct.ra8_iwdt_get_counter;
const msg_refresh = "iwdt: refresh in window\r\n";
const msg_boot = "iwdt: poll counter\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .console_baud = iwdt_demo_baud, .leds_mask = ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != ok) panicHalt();
}

fn inWindow(counter: u16) bool {
    return counter >= iwdt_demo_window_low and counter <= iwdt_demo_window_high;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    _ = board.console.write(msg_boot);
    if (ra8_iwdt_init() != ok) panicHalt();
    while (true) {
        var counter: u16 = 0;
        if (ra8_iwdt_get_counter(&counter) != ok) break;
        if (inWindow(counter)) {
            ra8_iwdt_refresh_deferred();
            if (ra8_iwdt_clear_status() != ok) break;
            if (board.leds.toggle(ra8_board_led1) != ok) break;
            if (board.console.write(msg_refresh) != ok) break;
        }
        core.time.delayMs(iwdt_demo_poll_ms);
    }
    panicHalt();
}
