//! WWDT (window watchdog) windowed-refresh demo for EK-RA8D2.

const hal = @import("ra8_hal");
const board = @import("ra8_board");
const core = @import("fw_core");

const ok: u32 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_bringup_led1: u32 = 1;
const ra8_wdt0: u8 = 0;
const ra8_wdt_timeout_1024: u8 = 0;
const ra8_wdt_clkdiv_4: u8 = 1;
const ra8_wdt_window_start_75: u8 = 2;
const ra8_wdt_window_end_25: u8 = 2;
const ra8_wdt_on_expiry_nmi: u8 = 0;
const ra8_wdt_sleep_keep_counting: u8 = 0;
const dbgstop_wdt0_mask: u32 = 1 << 1;

const baud: u32 = 115200;
const poll_ms: u32 = 5;
const window_low: u16 = 256;
const window_high: u16 = 768;

const msg_refresh = "wdt: window_tick=ok\r\n";
const msg_boot = "wdt: window-mode boot\r\n";
const msg_init_failed = "wdt: init failed\r\n";
const msg_counter_failed = "wdt: get_counter failed\r\n";
const msg_refresh_failed = "wdt: refresh_for failed\r\n";
const msg_clear_failed = "wdt: clear_status failed\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const WdtCfg = extern struct {
    timeout: u8 = 0,
    clock_div: u8 = 0,
    window_start: u8 = 0,
    window_end: u8 = 0,
    on_expiry: u8 = 0,
    stop_in_sleep: u8 = 0,
};

const ra8_board_led_toggle = board.leds.toggle;
const ra8_wdt_init = hal.abi.ra8_wdt_init;
const ra8_wdt_get_counter = hal.direct.ra8_wdt_get_counter;
const ra8_wdt_refresh_for = hal.abi.ra8_wdt_refresh_for;
const ra8_wdt_clear_status = hal.direct.ra8_wdt_clear_status;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn banner(msg: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn iter() bool {
    var counter: u16 = 0;
    if (ra8_wdt_get_counter(&counter) != ok) {
        banner(msg_counter_failed);
        return false;
    }
    if (counter < window_low or counter > window_high) {
        return true;
    }
    if (ra8_wdt_refresh_for(ra8_wdt0) != ok) {
        banner(msg_refresh_failed);
        return false;
    }
    if (ra8_wdt_clear_status() != ok) {
        banner(msg_clear_failed);
        return false;
    }
    _ = ra8_board_led_toggle(ra8_board_led1);
    banner(msg_refresh);
    return true;
}

pub fn main() void {
    const bcfg: BringupCfg = .{
        .console_baud = baud,
        .leds_mask = ra8_board_bringup_led1,
    };
    var bout: BringupOut = .{};
    if (board.bringup.run(@ptrCast(@alignCast(&bcfg)), @ptrCast(@alignCast(&bout))) != ok) panicHalt();
    ra8_isr_globals_enable();
    banner(msg_boot);

    // Allow WDT0 to count while an SWD debugger is attached (OCD run mode).
    const dbgstopcr: *volatile u32 = @ptrFromInt(hal.regs.dlm.ra8_cpu_dbg_dbgstopcr_addr);
    dbgstopcr.* &= ~dbgstop_wdt0_mask;

    const cfg: WdtCfg = .{
        .timeout = ra8_wdt_timeout_1024,
        .clock_div = ra8_wdt_clkdiv_4,
        .window_start = ra8_wdt_window_start_75,
        .window_end = ra8_wdt_window_end_25,
        .on_expiry = ra8_wdt_on_expiry_nmi,
        .stop_in_sleep = ra8_wdt_sleep_keep_counting,
    };
    if (ra8_wdt_init(&cfg) != ok) {
        banner(msg_init_failed);
        panicHalt();
    }
    while (iter()) {
        ra8_delay_ms(poll_ms);
    }
    panicHalt();
}
