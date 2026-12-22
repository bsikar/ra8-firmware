//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RIIC (ra8_i2c) controller self-test against the on-board U15 expander.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;

const k_i2c_demo_baud: u32 = 115_200;
const k_i2c_demo_period_ms: u32 = 1000;
const k_i2c_demo_iic_channel: u8 = 1;
const k_i2c_demo_probe_addr: u8 = 0x43;

const msg_ack = "i2c: scan 0x43 ack=1\r\n";
const msg_nack = "i2c: scan 0x43 ack=0\r\n";
const msg_err = "i2c: scan ERROR\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_init(baud: u32) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_init(baud: u32) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_init(baud));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_io_expander_apply_project_sw4_defaults() u16 {
    const Abi = struct {
        extern fn ra8_board_io_expander_apply_project_sw4_defaults() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_io_expander_apply_project_sw4_defaults());
}
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_i2c_scan(channel: u8, peripheral_7b: u8, out_acked: *bool) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_i2c_demo_baud) != k_ra8_ok) panicHalt();
    if (ra8_board_io_expander_apply_project_sw4_defaults() != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    while (true) {
        var acked = false;
        const err = ra8_i2c_scan(k_i2c_demo_iic_channel, k_i2c_demo_probe_addr, &acked);
        var msg: []const u8 = msg_err;
        if (err == k_ra8_ok) {
            msg = if (acked) msg_ack else msg_nack;
        } else {
            _ = ra8_board_led_on(k_ra8_board_led2);
        }
        if (ra8_board_uart_console_write(msg.ptr, msg.len) != k_ra8_ok) break;
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_i2c_demo_period_ms);
    }
    panicHalt();
}
