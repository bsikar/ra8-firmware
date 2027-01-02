//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 SCI_B UART framing, transmit/flush, and status verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const sci_chan: u8 = board.pins.uart.arduino_channel;
const dev_map = hal.regs.device_map.mapFor(.ra8e1);
const sci3_mmio = hal.mmio.FixedMmio(dev_map.sci_base + @as(usize, sci_chan) * 0x100){};

const sci_off_ccr0: usize = 0x08;
const sci_off_csr: usize = 0x48;
const sci_ccr0_te: u32 = 1 << 4;
const sci_ccr0_re: u32 = 1 << 0;
const sci_csr_tend: u32 = 1 << 30;

export var g_uart_pass: u32 = 0;
export var g_uart_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_uart_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("uart_sci_loopback_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    const sci_cfg: hal.sci.Cfg = .{
        .baud = console_baud,
        .data_bits = 8,
        .parity = 0,
        .stop_bits = 0,
        .pclk_hz = rates.pclka_hz,
    };
    if (hal.abi.ra8_sci_init(sci_chan, &sci_cfg) != ok) {
        failHalt("uart_sci_loopback_fpb_ra8e1: FAIL sci_init\r\n");
    }

    const ccr0 = sci3_mmio.read32(sci_off_ccr0);
    if ((ccr0 & (sci_ccr0_te | sci_ccr0_re)) != (sci_ccr0_te | sci_ccr0_re)) {
        failHalt("uart_sci_loopback_fpb_ra8e1: FAIL ccr0\r\n");
    }

    const frame = "RA8E1-SCI3-FRAME\r\n";
    if (hal.abi.ra8_sci_write_polling(sci_chan, frame.ptr, frame.len) != ok) {
        failHalt("uart_sci_loopback_fpb_ra8e1: FAIL tx\r\n");
    }
    if (hal.abi.ra8_sci_flush(sci_chan) != ok) {
        failHalt("uart_sci_loopback_fpb_ra8e1: FAIL flush\r\n");
    }
    const csr = sci3_mmio.read32(sci_off_csr);
    if ((csr & sci_csr_tend) == 0) {
        failHalt("uart_sci_loopback_fpb_ra8e1: FAIL tend\r\n");
    }
    if (hal.abi.ra8_sci_deinit(sci_chan) != ok) {
        failHalt("uart_sci_loopback_fpb_ra8e1: FAIL deinit\r\n");
    }

    const pp: *volatile u32 = &g_uart_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("uart_sci_loopback_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
