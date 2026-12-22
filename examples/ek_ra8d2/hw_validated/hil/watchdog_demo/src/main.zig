//! IWDT watchdog + reset-cause demo for EK-RA8D2.

const k_ra8_ok: u32 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_reset_cause_unknown: u8 = 0;
const k_ra8_reset_cause_power_on: u8 = 1;
const k_ra8_reset_cause_iwdt: u8 = 11;

const k_ms_per_sec: u32 = 1000;
const k_wdt_demo_baud: u32 = 115200;
const k_wdt_demo_refresh_ms: u32 = 100;
const k_wdt_demo_alive_seconds: u32 = 30;

const k_msg_pwr = "wdt: boot reason=power_on\r\n";
const k_msg_wdt = "wdt: boot reason=iwdt\r\n";
const k_msg_other = "wdt: boot reason=other\r\n";
const k_msg_stop = "wdt: stopping refresh, expect reset\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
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
inline fn ra8_iwdt_init() u32 {
    const Abi = struct {
        extern fn ra8_iwdt_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_iwdt_init());
}
extern fn ra8_iwdt_refresh_deferred() callconv(.c) void;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn bannerFor(cause: u8) []const u8 {
    if (cause == k_ra8_reset_cause_power_on) return k_msg_pwr;
    if (cause == k_ra8_reset_cause_iwdt) return k_msg_wdt;
    return k_msg_other;
}

fn setupOrHalt() void {
    const bcfg: BringupCfg = .{};
    var bout: BringupOut = .{};
    if (ra8_board_bringup(&bcfg, &bout) != k_ra8_ok) panicHalt();
    if (ra8_reset_init() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_wdt_demo_baud) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_iwdt_init() != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    var cause: u8 = k_ra8_reset_cause_unknown;
    _ = ra8_reset_get_cause(&cause);
    const msg = bannerFor(cause);
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);

    const refreshes_per_sec = k_ms_per_sec / k_wdt_demo_refresh_ms;
    const total_refreshes = k_wdt_demo_alive_seconds * refreshes_per_sec;
    for (0..total_refreshes) |_| {
        ra8_iwdt_refresh_deferred();
        _ = ra8_board_led_toggle(k_ra8_board_led1);
        ra8_delay_ms(k_wdt_demo_refresh_ms);
    }

    _ = ra8_board_uart_console_write(k_msg_stop.ptr, k_msg_stop.len);
    panicHalt();
}
