//! WWDT (window watchdog) windowed-refresh demo for EK-RA8D2.

const k_ra8_ok: u32 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_wdt0: u8 = 0;
const k_ra8_wdt_timeout_1024: u8 = 0;
const k_ra8_wdt_clkdiv_4: u8 = 1;
const k_ra8_wdt_window_start_75: u8 = 2;
const k_ra8_wdt_window_end_25: u8 = 2;
const k_ra8_wdt_on_expiry_nmi: u8 = 0;
const k_ra8_wdt_sleep_stop_count: u8 = 1;

const k_baud: u32 = 115200;
const k_poll_ms: u32 = 5;
const k_window_low: u16 = 256;
const k_window_high: u16 = 768;

const k_msg_refresh = "wdt: window_tick=ok\r\n";
const k_msg_boot = "wdt: window-mode boot\r\n";
const k_msg_init_failed = "wdt: init failed\r\n";
const k_msg_counter_failed = "wdt: get_counter failed\r\n";
const k_msg_refresh_failed = "wdt: refresh_for failed\r\n";
const k_msg_clear_failed = "wdt: clear_status failed\r\n";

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

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
inline fn ra8_wdt_init(cfg: *const WdtCfg) u32 {
    const Abi = struct {
        extern fn ra8_wdt_init(cfg: *const WdtCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_init(cfg));
}
inline fn ra8_wdt_get_counter(out_count: *u16) u32 {
    const Abi = struct {
        extern fn ra8_wdt_get_counter(out_count: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_get_counter(out_count));
}
inline fn ra8_wdt_refresh_for(which: u8) u32 {
    const Abi = struct {
        extern fn ra8_wdt_refresh_for(which: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_refresh_for(which));
}
inline fn ra8_wdt_clear_status() u32 {
    const Abi = struct {
        extern fn ra8_wdt_clear_status() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_clear_status());
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn banner(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn iter() bool {
    var counter: u16 = 0;
    if (ra8_wdt_get_counter(&counter) != k_ra8_ok) {
        banner(k_msg_counter_failed);
        return false;
    }
    if (counter < k_window_low or counter > k_window_high) {
        return true;
    }
    if (ra8_wdt_refresh_for(k_ra8_wdt0) != k_ra8_ok) {
        banner(k_msg_refresh_failed);
        return false;
    }
    if (ra8_wdt_clear_status() != k_ra8_ok) {
        banner(k_msg_clear_failed);
        return false;
    }
    _ = ra8_board_led_toggle(k_ra8_board_led1);
    banner(k_msg_refresh);
    return true;
}

pub fn main() void {
    const bcfg: BringupCfg = .{
        .console_baud = k_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bout: BringupOut = .{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();
    banner(k_msg_boot);

    const cfg: WdtCfg = .{
        .timeout = k_ra8_wdt_timeout_1024,
        .clock_div = k_ra8_wdt_clkdiv_4,
        .window_start = k_ra8_wdt_window_start_75,
        .window_end = k_ra8_wdt_window_end_25,
        .on_expiry = k_ra8_wdt_on_expiry_nmi,
        .stop_in_sleep = k_ra8_wdt_sleep_stop_count,
    };
    if (ra8_wdt_init(&cfg) != k_ra8_ok) {
        banner(k_msg_init_failed);
        panicHalt();
    }
    while (iter()) {
        ra8_delay_ms(k_poll_ms);
    }
    panicHalt();
}
