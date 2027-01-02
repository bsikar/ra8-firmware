//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 GPIO output/input + ICU external IRQ13 config verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const sw1_irq: u8 = board.pins.switches_pins.sw1_irq;
const irqmd_falling: u8 = 0;
const fclksel_pclkb_64: u8 = 3;

const dev_map = hal.regs.device_map.mapFor(.ra8e1);
// LED2 is P408: Port 4 PCNTR1 (PODR in bits[31:16], bit 8 -> bit 24).
const port4_mmio = hal.mmio.FixedMmio(dev_map.port0_base + 4 * 0x20){};
const led2_podr_bit: u32 = @as(u32, 1) << (16 + 8);

const IrqCfg = extern struct {
    sense: u8 = 0,
    filter_div: u8 = 0,
    filter_en: bool = false,
};

export var g_gpio_icu_pass: u32 = 0;
export var g_gpio_icu_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_gpio_icu_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("gpio_icu_extint_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    // Verify SW1 (P009, active-low with pull-up) reads high when released
    if (board.switches.init(board.switches.sw1) != ok) failHalt("gpio_icu_extint_fpb_ra8e1: FAIL sw1\r\n");
    var sw_level: u8 = 0;
    if (hal.abi.ra8_gpio_read(board.pins.switches_pins.sw1, &sw_level) != ok or sw_level != 1) {
        failHalt("gpio_icu_extint_fpb_ra8e1: FAIL sw1_rd\r\n");
    }

    // Verify GPIO output drive & PODR latch readback on LED2 (P408)
    const pin = board.pins.leds_pins.led2;
    if (hal.abi.ra8_gpio_write(pin, 1) != ok) failHalt("gpio_icu_extint_fpb_ra8e1: FAIL wr1\r\n");
    if ((port4_mmio.read32(0) & led2_podr_bit) == 0) {
        failHalt("gpio_icu_extint_fpb_ra8e1: FAIL podr1\r\n");
    }
    if (hal.abi.ra8_gpio_write(pin, 0) != ok) failHalt("gpio_icu_extint_fpb_ra8e1: FAIL wr0\r\n");
    if ((port4_mmio.read32(0) & led2_podr_bit) != 0) {
        failHalt("gpio_icu_extint_fpb_ra8e1: FAIL podr0\r\n");
    }

    // Verify ICU external IRQ13 configuration & IRQCR readback
    const icfg: IrqCfg = .{
        .sense = irqmd_falling,
        .filter_div = fclksel_pclkb_64,
        .filter_en = true,
    };
    if (hal.abi.ra8_icu_configure_irq_pin(sw1_irq, &icfg) != ok) {
        failHalt("gpio_icu_extint_fpb_ra8e1: FAIL icu_cfg\r\n");
    }
    var irqcr: u8 = 0;
    if (hal.direct.ra8_icu_read_irqcr(sw1_irq, &irqcr) != ok) {
        failHalt("gpio_icu_extint_fpb_ra8e1: FAIL irqcr\r\n");
    }
    if ((irqcr & 0xB3) != 0xB0) failHalt("gpio_icu_extint_fpb_ra8e1: FAIL irqcr_val\r\n");

    const pp: *volatile u32 = &g_gpio_icu_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("gpio_icu_extint_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
