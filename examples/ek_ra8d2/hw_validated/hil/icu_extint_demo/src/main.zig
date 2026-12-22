//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ICU external-interrupt-on-user-button demo for EK-RA8D2.

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_icu_irqmd_falling: u8 = 0;
const k_ra8_icu_fclksel_pclkb_64: u8 = 3;

const k_icu_extint_demo_baud: u32 = 115_200;
const k_icu_extint_demo_poll_ms: u32 = 20;
const k_icu_extint_demo_irq_num: u8 = 13;
const k_icu_extint_demo_irqf_mask: u8 = 0x40;

const msg_press = "icu: irq13 press\r\n";
const msg_boot = "icu_extint_demo: boot\r\n";

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const IrqCfg = extern struct {
    sense: u8 = 0,
    filter_div: u8 = 0,
    filter_en: bool = false,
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
inline fn ra8_board_sw_init(sw: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_sw_init(sw: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_sw_init(sw));
}
extern fn ra8_icu_init() u16;
extern fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: *const IrqCfg) u16;
extern fn ra8_icu_read_irqcr(irq_num: u8, out_val: *u8) u16;
extern fn ra8_isr_globals_enable() void;
extern fn ra8_delay_ms(ms: u32) void;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (ra8_icu_init() != k_ra8_ok) panicHalt();
    if (ra8_board_uart_console_init(k_icu_extint_demo_baud) != k_ra8_ok) panicHalt();
    if (ra8_board_led_init(k_ra8_board_led1) != k_ra8_ok) panicHalt();
    if (ra8_board_sw_init(k_ra8_board_sw1) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    const cfg = IrqCfg{
        .sense = k_ra8_icu_irqmd_falling,
        .filter_div = k_ra8_icu_fclksel_pclkb_64,
        .filter_en = true,
    };
    return ra8_icu_configure_irq_pin(k_icu_extint_demo_irq_num, &cfg);
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();

    if (arm() != k_ra8_ok) panicHalt();

    _ = ra8_board_uart_console_write(msg_boot.ptr, msg_boot.len);

    while (true) {
        var irqcr: u8 = 0;
        if (ra8_icu_read_irqcr(k_icu_extint_demo_irq_num, &irqcr) != k_ra8_ok) break;
        if ((irqcr & k_icu_extint_demo_irqf_mask) != 0) {
            if (ra8_board_led_toggle(k_ra8_board_led1) != k_ra8_ok) break;
            if (ra8_board_uart_console_write(msg_press.ptr, msg_press.len) != k_ra8_ok) break;
        }
        ra8_delay_ms(k_icu_extint_demo_poll_ms);
    }
    panicHalt();
}
