//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 FACI Data Flash erase / blank-check / program / readback via `ra8_hal.faci`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const dev_map = hal.regs.device_map.mapFor(.ra8e1);

// Last 64-byte block of RA8E1 12 KiB Data Flash (0x2700_0000 .. 0x2700_2FFF).
const df_block_addr: u32 = 0x2700_2FC0;
const df_block_end: u32 = 0x2700_2FFF;

const FaciHw = struct {
    regs: hal.mmio.FixedMmio(dev_map.faci_base) = .{},
    cmd: hal.mmio.FixedMmio(hal.regs.faci.ra8_faci_cmd_addr) = .{},

    pub fn read32(self: *const FaciHw, off: usize) u32 {
        return self.regs.read32(off);
    }
    pub fn read8(self: *const FaciHw, off: usize) u8 {
        return self.regs.read8(off);
    }
    pub fn write32(self: *FaciHw, off: usize, v: u32) void {
        self.regs.write32(off, v);
    }
    pub fn write16(self: *FaciHw, off: usize, v: u16) void {
        self.regs.write16(off, v);
    }
    pub fn write8(self: *FaciHw, off: usize, v: u8) void {
        self.regs.write8(off, v);
    }
    pub fn writeCmd8(self: *FaciHw, c: u8) void {
        self.cmd.write8(0, c);
    }
    pub fn writeCmd16(self: *FaciHw, w: u16) void {
        self.cmd.write16(0, w);
    }
};

const df_window = hal.mmio.FixedMmio(df_block_addr){};

export var g_faci_pass: u32 = 0;
export var g_faci_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_faci_fail;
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
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("flash_data_faci_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    var hw = FaciHw{};
    if (hal.faci.enterPeMode(&hw, .data_pe) != ok) failHalt("flash_data_faci_fpb_ra8e1: FAIL enter_pe\r\n");

    if (hal.faci.eraseBlock(&hw, df_block_addr) != ok) {
        _ = hal.faci.exitPeMode(&hw);
        failHalt("flash_data_faci_fpb_ra8e1: FAIL erase\r\n");
    }

    var is_blank = false;
    if (hal.faci.blankCheck(&hw, df_block_addr, df_block_end, &is_blank) != ok or !is_blank) {
        _ = hal.faci.exitPeMode(&hw);
        failHalt("flash_data_faci_fpb_ra8e1: FAIL blank_check\r\n");
    }

    const pattern = [_]u16{ 0xA55A, 0x1234, 0x5678, 0x8E10 };
    if (hal.faci.programHalfwords(&hw, df_block_addr, &pattern) != ok) {
        _ = hal.faci.exitPeMode(&hw);
        failHalt("flash_data_faci_fpb_ra8e1: FAIL program\r\n");
    }

    if (hal.faci.exitPeMode(&hw) != ok) failHalt("flash_data_faci_fpb_ra8e1: FAIL exit_pe\r\n");

    for (pattern, 0..) |expected, idx| {
        const got = df_window.read16(idx * 2);
        if (got != expected) failHalt("flash_data_faci_fpb_ra8e1: FAIL readback\r\n");
    }

    const pp: *volatile u32 = &g_faci_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("flash_data_faci_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
