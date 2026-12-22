//! WWDT reset + recovery HIL demo for EK-RA8D2.

const k_ra8_ok: u32 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_reset_cause_unknown: u8 = 0;
const k_ra8_reset_cause_power_on: u8 = 1;
const k_ra8_reset_cause_wdt0: u8 = 12;
const k_ra8_wdt0: u8 = 0;
const k_ra8_wdt_timeout_1024: u8 = 0;
const k_ra8_wdt_clkdiv_4: u8 = 1;
const k_ra8_wdt_window_start_100: u8 = 3;
const k_ra8_wdt_window_end_0: u8 = 3;
const k_ra8_wdt_on_expiry_reset: u8 = 1;
const k_ra8_wdt_sleep_stop_count: u8 = 1;

const k_reset_cause_all_mask: u32 = 0x7FFFFFFF;
const k_wdt_rr_baud: u32 = 115200;
const k_wdt_rr_refresh_ms: u32 = 50;
const k_wdt_rr_arm_iters: u32 = 30;

const k_msg_pwr = "wdt_rr: boot reason=power_on\r\n";
const k_msg_recovered = "wdt: reset_by=watchdog\r\n";
const k_msg_other = "wdt_rr: boot reason=other\r\n";
const k_msg_arming = "wdt_rr: arming WWDT for reset\r\n";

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
extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
inline fn ra8_reset_init() u32 {
    const Abi = struct {
        extern fn ra8_reset_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_reset_init());
}
inline fn ra8_reset_get_cause(out: *u8) u32 {
    const Abi = struct {
        extern fn ra8_reset_get_cause(out: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_reset_get_cause(out));
}
inline fn ra8_reset_clear_cause(mask: u32) u32 {
    const Abi = struct {
        extern fn ra8_reset_clear_cause(mask: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_reset_clear_cause(mask));
}
inline fn ra8_wdt_init(cfg: *const WdtCfg) u32 {
    const Abi = struct {
        extern fn ra8_wdt_init(cfg: *const WdtCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_init(cfg));
}
inline fn ra8_wdt_refresh_for(which: u8) u32 {
    const Abi = struct {
        extern fn ra8_wdt_refresh_for(which: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_refresh_for(which));
}
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn bannerFor(cause: u8) []const u8 {
    if (cause == k_ra8_reset_cause_power_on) return k_msg_pwr;
    if (cause == k_ra8_reset_cause_wdt0) return k_msg_recovered;
    return k_msg_other;
}

fn setupOrHalt() void {
    const bcfg: BringupCfg = .{};
    var bout: BringupOut = .{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    if (ra8_reset_init() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_wdt_rr_baud) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    var cause: u8 = k_ra8_reset_cause_unknown;
    _ = ra8_reset_get_cause(&cause);
    _ = ra8_reset_clear_cause(k_reset_cause_all_mask);
    const msg = bannerFor(cause);
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);

    if (cause == k_ra8_reset_cause_wdt0) {
        panicHalt();
    }

    const cfg: WdtCfg = .{
        .timeout = k_ra8_wdt_timeout_1024,
        .clock_div = k_ra8_wdt_clkdiv_4,
        .window_start = k_ra8_wdt_window_start_100,
        .window_end = k_ra8_wdt_window_end_0,
        .on_expiry = k_ra8_wdt_on_expiry_reset,
        .stop_in_sleep = k_ra8_wdt_sleep_stop_count,
    };
    if (ra8_wdt_init(&cfg) != k_ra8_ok) panicHalt();
    _ = ra8_board_uart_console_write(k_msg_arming.ptr, k_msg_arming.len);
    for (0..k_wdt_rr_arm_iters) |_| {
        _ = ra8_wdt_refresh_for(k_ra8_wdt0);
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_wdt_rr_refresh_ms);
    }
    panicHalt();
}
