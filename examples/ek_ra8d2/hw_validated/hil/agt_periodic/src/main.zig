const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_led1: u8 = 0;

const k_agt_periodic_baud: u32 = 115200;
const k_agt_periodic_poll_ms: u32 = 10;
const k_agt_periodic_channel: u8 = 0;
const k_agt_periodic_reload: u16 = 0x7FFF;
const k_agt_periodic_undf_bit: u8 = 0x20;

const s_log_msg = "agt: tick OK\r\n";

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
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
extern fn ra8_agt_start_free_run(ch: u8, reload: u16) callconv(.c) u16;
extern fn ra8_agt_get_status(ch: u8, out_status: *u8) callconv(.c) u16;
extern fn ra8_agt_stop(ch: u8) callconv(.c) u16;
extern fn ra8_isr_globals_enable() callconv(.c) void;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn setupOrHalt() void {
    const bringup_cfg: Ra8BoardBringupCfg = .{
        .console_baud = k_agt_periodic_baud,
        .leds_mask = k_ra8_board_bringup_led1,
    };
    var bringup_out: Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    return ra8_agt_start_free_run(k_agt_periodic_channel, k_agt_periodic_reload);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
    if (arm() != k_ra8_ok) panicHalt();

    while (true) {
        var status: u8 = 0;
        if (ra8_agt_get_status(k_agt_periodic_channel, &status) != k_ra8_ok) break;
        if ((status & k_agt_periodic_undf_bit) != 0) {
            if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
            if (ra8_board_uart_console_write(s_log_msg.ptr, s_log_msg.len) != k_ra8_ok) break;
            if (ra8_agt_stop(k_agt_periodic_channel) != k_ra8_ok) break;
            if (arm() != k_ra8_ok) break;
        }
        ra8_delay_ms(k_agt_periodic_poll_ms);
    }
    panicHalt();
}
