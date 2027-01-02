//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 12-bit SAR ADC (`ADC120`) scan conversion verification via `ra8_hal.adc12`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const dev_map = hal.regs.device_map.mapFor(.ra8e1);

// RA8E1 ADC120 module-stop gate: MSTPCRD bit 16 (R01UH1129EJ0110 Table 10.2).
const mstp_adc120: u16 = (3 << 8) | 16;

const Adc12Hw = struct {
    mmio: hal.mmio.FixedMmio(dev_map.adc_base) = .{},

    pub fn read16(self: *const Adc12Hw, off: usize) u16 {
        return self.mmio.read16(off);
    }
    pub fn write16(self: *Adc12Hw, off: usize, v: u16) void {
        self.mmio.write16(off, v);
    }
};

export var g_adc_sample: u32 = 0;
export var g_adc_pass: u32 = 0;
export var g_adc_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_adc_fail;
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
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("adc_scan_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    if (hal.abi.ra8_mstp_enable(mstp_adc120) != ok) failHalt("adc_scan_fpb_ra8e1: FAIL mstp\r\n");

    var hw = Adc12Hw{};
    if (hal.adc12.init(&hw, .{ .channel_mask = 1 << 0 }) != ok) {
        failHalt("adc_scan_fpb_ra8e1: FAIL init\r\n");
    }

    var raw: u16 = 0;
    if (hal.adc12.startAndRead(&hw, 0, &raw) != ok) {
        failHalt("adc_scan_fpb_ra8e1: FAIL read\r\n");
    }
    if (raw > 0x0FFF) failHalt("adc_scan_fpb_ra8e1: FAIL range\r\n");

    const sp: *volatile u32 = &g_adc_sample;
    sp.* = raw;
    const pp: *volatile u32 = &g_adc_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("adc_scan_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
