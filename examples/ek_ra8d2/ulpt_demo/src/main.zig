//! ULPT0 underflow polling demo for EK-RA8D2.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const ok: u32 = 0;
const ulpt_demo_baud: u32 = 115200;
const ulpt_demo_poll_ms: u32 = 10;
const ulpt_demo_period_ticks: u32 = 0x8000;
const ulpt_demo_channel: u8 = 0;
const ulpt_demo_undf_bit: u8 = 0x20;
const log_msg = "ulpt: wake ok\r\n";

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
const ra8_isr_globals_enable = hal.isr.enableGlobals;
fn ra8_ulpt_init() u16 {
    return hal.abi.ra8_ulpt_init();
}
fn ra8_ulpt_start(channel: u8, period: u32) u16 {
    return hal.abi.ra8_ulpt_start(channel, period);
}
fn ra8_ulpt_stop(channel: u8) u16 {
    return hal.abi.ra8_ulpt_stop(channel);
}
fn ra8_ulpt_get_status(channel: u8, out_mask: *u8) u16 {
    return hal.abi.ra8_ulpt_get_status(channel, out_mask);
}
const ra8_delay_ms = core.time.delayMs;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = ulpt_demo_baud };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != ok) panicHalt();
    if (ra8_ulpt_init() != ok) panicHalt();
    ra8_isr_globals_enable();

    if (ra8_ulpt_start(ulpt_demo_channel, ulpt_demo_period_ticks) != ok) panicHalt();

    while (true) {
        var status: u8 = 0;
        if (ra8_ulpt_get_status(ulpt_demo_channel, &status) != ok) break;
        if ((status & ulpt_demo_undf_bit) != 0) {
            if (ra8_board_uart_console_write(log_msg.ptr, log_msg.len) != ok) break;
            if (ra8_ulpt_stop(ulpt_demo_channel) != ok) break;
            if (ra8_ulpt_start(ulpt_demo_channel, ulpt_demo_period_ticks) != ok) break;
        }
        ra8_delay_ms(ulpt_demo_poll_ms);
    }
    panicHalt();
}
