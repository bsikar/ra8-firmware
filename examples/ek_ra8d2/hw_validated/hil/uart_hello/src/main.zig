//! UART "hello world" HIL test for EK-RA8D2 (SCI8 @ 115200).

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const k_ra8_ok: u32 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_uart_hello_baud: u32 = 115200;
const k_uart_hello_period_ms: u32 = 1000;
const k_greeting = "hello, ra8d2!\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u32 {
    return board.bringup.run(@ptrCast(@alignCast(cfg)), @ptrCast(@alignCast(out)));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u32 {
    return board.abi.ra8_board_uart_console_write(data, len);
}
const ra8_board_led_toggle = board.leds.toggle;
const ra8_isr_globals_enable = hal.isr.enableGlobals;
const ra8_delay_ms = core.time.delayMs;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const cfg: BringupCfg = .{
        .console_baud = k_uart_hello_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    while (true) {
        _ = ra8_board_uart_console_write(k_greeting.ptr, k_greeting.len);
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_uart_hello_period_ms);
    }
    panicHalt();
}
