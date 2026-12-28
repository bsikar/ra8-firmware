//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ICU external-interrupt-on-user-button demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_sw1: u8 = 0;
const ra8_icu_irqmd_falling: u8 = 0;
const ra8_icu_fclksel_pclkb_64: u8 = 3;

const icu_extint_demo_baud: u32 = 115_200;
const icu_extint_demo_poll_ms: u32 = 20;
const icu_extint_demo_irq_num: u8 = 13;
const icu_extint_demo_irqf_mask: u8 = 0x40;

const msg_press = "icu: irq13 press\r\n";
const msg_boot = "icu_extint_demo: boot\r\n";

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const IrqCfg = extern struct {
    sense: u8 = 0,
    filter_div: u8 = 0,
    filter_en: bool = false,
};

const ra8_icu_init = hal.direct.ra8_icu_init;
const ra8_icu_read_irqcr = hal.direct.ra8_icu_read_irqcr;
fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{};
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
    if (ra8_icu_init() != ok) panicHalt();
    if (board.console.init(icu_extint_demo_baud) != ok) panicHalt();
    if (board.leds.init(ra8_board_led1) != ok) panicHalt();
    if (board.switches.init(ra8_board_sw1) != ok) panicHalt();
}

fn arm() u16 {
    const cfg = IrqCfg{
        .sense = ra8_icu_irqmd_falling,
        .filter_div = ra8_icu_fclksel_pclkb_64,
        .filter_en = true,
    };
    return hal.abi.ra8_icu_configure_irq_pin(icu_extint_demo_irq_num, &cfg);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    if (arm() != ok) panicHalt();

    _ = board.console.write(msg_boot);

    while (true) {
        var irqcr: u8 = 0;
        if (ra8_icu_read_irqcr(icu_extint_demo_irq_num, &irqcr) != ok) break;
        if ((irqcr & icu_extint_demo_irqf_mask) != 0) {
            if (board.leds.toggle(ra8_board_led1) != ok) break;
            if (board.console.write(msg_press) != ok) break;
        }
        core.time.delayMs(icu_extint_demo_poll_ms);
    }
    panicHalt();
}
