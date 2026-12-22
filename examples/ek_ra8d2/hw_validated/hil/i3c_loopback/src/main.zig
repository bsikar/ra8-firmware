//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! I3C (ra8_i3c) controller bring-up self-test for the EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_led2: u8 = 1;
const k_ra8_psel_iic: u8 = 7;
const k_ra8_port_4: u8 = 4;
const k_ra8_pin_0: u8 = 0;
const k_ra8_pin_1: u8 = 1;
const k_ra8_i3c_mode_i2c: u8 = 1;
const k_i3c_demo_pin_scl: u16 = 1024;
const k_i3c_demo_pin_sda: u16 = 1025;

const k_i3c_demo_baud: u32 = 115_200;
const k_i3c_demo_period_ms: u32 = 1000;
const k_i3c_demo_bus_hz: u32 = 100_000;
const k_i3c_demo_iic_channel: u8 = 0;
const k_i3c_demo_probe_addr: u8 = 0x43;

const msg_ack = "i3c: ctrl init ok | scan 0x43 ack=1\r\n";
const msg_nack = "i3c: ctrl init ok | scan 0x43 ack=0\r\n";
const msg_err = "i3c: ctrl init ok | bus idle on J27 (bare EVM)\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const I3cCfg = extern struct {
    mode: u8 = 0,
    bus_hz: u32 = 0,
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
inline fn ra8_board_led_init(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: [*:0]const u8) u16;
extern fn ra8_mpc_set_open_drain(port: u8, pin: u8, enable: bool) u16;
extern fn ra8_i3c_init(channel: u8, cfg: *const I3cCfg) u16;
extern fn ra8_i3c_scan(channel: u8, addr: u8, out_acked: *bool) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn clocksOrHalt() u32 {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    return bringup_out.pclka_hz;
}

fn pfsOrHalt() void {
    if (ra8_pfs_route_peripheral(k_i3c_demo_pin_scl, k_ra8_psel_iic, "i3c_loopback.scl0") != k_ra8_ok) panicHalt();
    if (ra8_pfs_route_peripheral(k_i3c_demo_pin_sda, k_ra8_psel_iic, "i3c_loopback.sda0") != k_ra8_ok) panicHalt();
    if (ra8_mpc_set_open_drain(k_ra8_port_4, k_ra8_pin_0, true) != k_ra8_ok) panicHalt();
    if (ra8_mpc_set_open_drain(k_ra8_port_4, k_ra8_pin_1, true) != k_ra8_ok) panicHalt();
}

fn setupOrHalt() void {
    const pclka_hz = clocksOrHalt();
    pfsOrHalt();
    if (ra8_board_uart_console_init(k_i3c_demo_baud) != k_ra8_ok) panicHalt();
    const iic_cfg = I3cCfg{
        .mode = k_ra8_i3c_mode_i2c,
        .bus_hz = k_i3c_demo_bus_hz,
        .pclka_hz = pclka_hz,
    };
    if (ra8_i3c_init(k_i3c_demo_iic_channel, &iic_cfg) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led2) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    while (true) {
        var acked = false;
        const err = ra8_i3c_scan(k_i3c_demo_iic_channel, k_i3c_demo_probe_addr, &acked);
        var msg: []const u8 = msg_err;
        if (err == k_ra8_ok) {
            msg = if (acked) msg_ack else msg_nack;
        }
        if (ra8_board_uart_console_write(msg.ptr, msg.len) != k_ra8_ok) break;
        if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
        ra8_delay_ms(k_i3c_demo_period_ms);
    }
    panicHalt();
}
