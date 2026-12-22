//! IWDT window-mode refresh demo for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1 << 0;
const k_iwdt_demo_baud: u32 = 115200;
const k_iwdt_demo_poll_ms: u32 = 50;
const k_iwdt_demo_window_low: u16 = 0x0400;
const k_iwdt_demo_window_high: u16 = 0x0C00;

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
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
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
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
}

fn inWindow(counter: u16) bool {
    return counter >= k_iwdt_demo_window_low and counter <= k_iwdt_demo_window_high;
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    _ = ra8_board_uart_console_write(s_msg_boot.ptr, s_msg_boot.len);
    if (ra8_iwdt_init() != k_ra8_ok) panicHalt();
    while (true) {
        var counter: u16 = 0;
        if (ra8_iwdt_get_counter(&counter) != k_ra8_ok) break;
        if (inWindow(counter)) {
            ra8_iwdt_refresh_deferred();
            if (ra8_iwdt_clear_status() != k_ra8_ok) break;
            if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
            if (ra8_board_uart_console_write(s_msg_refresh.ptr, s_msg_refresh.len) != k_ra8_ok) break;
        }
        ra8_delay_ms(k_iwdt_demo_poll_ms);
    }
    panicHalt();
}
