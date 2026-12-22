//! ULPT0 underflow polling demo for EK-RA8D2.

const k_ra8_ok: u32 = 0;
const k_ulpt_demo_baud: u32 = 115200;
const k_ulpt_demo_poll_ms: u32 = 10;
const k_ulpt_demo_period_ticks: u32 = 0x8000;
const k_ulpt_demo_channel: u8 = 0;
const k_ulpt_demo_undf_bit: u8 = 0x20;
const k_log_msg = "ulpt: wake ok\r\n";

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
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
inline fn ra8_ulpt_init() u32 {
    const Abi = struct {
        extern fn ra8_ulpt_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_ulpt_init());
}
inline fn ra8_ulpt_start(channel: u8, period: u32) u32 {
    const Abi = struct {
        extern fn ra8_ulpt_start(channel: u8, period: u32) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_ulpt_start(channel, period));
}
inline fn ra8_ulpt_stop(channel: u8) u32 {
    const Abi = struct {
        extern fn ra8_ulpt_stop(channel: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_ulpt_stop(channel));
}
inline fn ra8_ulpt_get_status(channel: u8, out_mask: *u8) u32 {
    const Abi = struct {
        extern fn ra8_ulpt_get_status(channel: u8, out_mask: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_ulpt_get_status(channel, out_mask));
}
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const cfg: BringupCfg = .{ .console_baud = k_ulpt_demo_baud };
    var out: BringupOut = .{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) panicHalt();
    if (ra8_ulpt_init() != k_ra8_ok) panicHalt();
    ra8_isr_globals_enable();

    if (ra8_ulpt_start(k_ulpt_demo_channel, k_ulpt_demo_period_ticks) != k_ra8_ok) panicHalt();

    while (true) {
        var status: u8 = 0;
        if (ra8_ulpt_get_status(k_ulpt_demo_channel, &status) != k_ra8_ok) break;
        if ((status & k_ulpt_demo_undf_bit) != 0) {
            if (ra8_board_uart_console_write(k_log_msg.ptr, k_log_msg.len) != k_ra8_ok) break;
            if (ra8_ulpt_stop(k_ulpt_demo_channel) != k_ra8_ok) break;
            if (ra8_ulpt_start(k_ulpt_demo_channel, k_ulpt_demo_period_ticks) != k_ra8_ok) break;
        }
        ra8_delay_ms(k_ulpt_demo_poll_ms);
    }
    panicHalt();
}
