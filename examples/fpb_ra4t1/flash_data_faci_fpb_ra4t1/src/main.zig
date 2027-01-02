//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 FACI Data Flash erase/blank-check/program/verify example via `ra8_hal.faci`.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const faci_regs = hal.regs.faci;

const data_flash_base: usize = 0x0800_0000;
const scratch_off: usize = 0x0FC0;
const scratch_addr: u32 = @intCast(data_flash_base + scratch_off);
const scratch_end_addr: u32 = scratch_addr + 0x3F;
const faci_off_fbcstat: usize = 0x00D4;
const max_pe_cycles: u32 = 3;

const FaciBus = struct {
    reg: hal.mmio.FixedMmio(dev_map.faci_base) = .{},
    cmd: hal.mmio.FixedMmio(faci_regs.ra8_faci_cmd_addr) = .{},

    pub fn read8(self: FaciBus, off: usize) u8 {
        return self.reg.read8(off);
    }
    pub fn write8(self: FaciBus, off: usize, v: u8) void {
        self.reg.write8(off, v);
    }
    pub fn write16(self: FaciBus, off: usize, v: u16) void {
        self.reg.write16(off, v);
    }
    pub fn read32(self: FaciBus, off: usize) u32 {
        return self.reg.read32(off);
    }
    pub fn write32(self: FaciBus, off: usize, v: u32) void {
        self.reg.write32(off, v);
    }
    pub fn writeCmd8(self: FaciBus, v: u8) void {
        self.cmd.write8(0, v);
    }
    pub fn writeCmd16(self: FaciBus, v: u16) void {
        self.cmd.write16(0, v);
    }
};

const dflash_mmio = hal.mmio.FixedMmio(data_flash_base){};

export var g_faci_pass: u32 = 0;
export var g_faci_fail: u32 = 0;

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_faci_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn blankCheck(hw: FaciBus) ?u8 {
    hw.write32(faci_regs.off_fsaddr, scratch_addr);
    hw.write32(faci_regs.off_feaddr, scratch_end_addr);
    hw.writeCmd8(faci_regs.cmd_blank_check);
    hw.writeCmd8(faci_regs.cmd_confirm);
    var i: u32 = 0;
    while (i < hal.faci.poll_limit) : (i += 1) {
        if ((hw.read32(faci_regs.off_fstatr) & faci_regs.fstatr_frdy) != 0) {
            if (hal.faci.checkErrors(hw) != hal.faci.ok) return null;
            return hw.read8(faci_off_fbcstat) & 0x01;
        }
    }
    return null;
}

fn runDataFlashCycle(hw: FaciBus, cycle: u32) bool {
    const lo: u16 = @truncate(0xBEE0 + cycle);
    const hi: u16 = 0xCAFE;
    const w1_lo: u16 = 0x1234;
    const w1_hi: u16 = @truncate(0x5670 + cycle);
    const words = [_]u16{ lo, hi, w1_lo, w1_hi };

    if (hal.faci.enterPeMode(hw, .data_pe) != hal.faci.ok) return false;
    if (hal.faci.eraseBlock(hw, scratch_addr) != hal.faci.ok) return false;
    if ((blankCheck(hw) orelse 0xFF) != 0) return false;
    if (hal.faci.programHalfwords(hw, scratch_addr, &words) != hal.faci.ok) return false;
    if ((blankCheck(hw) orelse 0xFF) != 1) return false;
    if (hal.faci.exitPeMode(hw) != hal.faci.ok) return false;

    const exp0: u32 = (@as(u32, hi) << 16) | lo;
    const exp1: u32 = (@as(u32, w1_hi) << 16) | w1_lo;
    if (dflash_mmio.read32(scratch_off) != exp0) return false;
    if (dflash_mmio.read32(scratch_off + 4) != exp1) return false;
    return true;
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &rates) != board.Err.ok) {
        recordFail();
        return;
    }

    const hw = FaciBus{};
    const pass_ptr: *volatile u32 = &g_faci_pass;
    var last_exp0: u32 = 0;
    var last_exp1: u32 = 0;
    var cycle: u32 = 1;

    while (true) {
        if (cycle <= max_pe_cycles) {
            if (!runDataFlashCycle(hw, cycle)) {
                recordFail();
                break;
            }
            const lo: u16 = @truncate(0xBEE0 + cycle);
            const w1_hi: u16 = @truncate(0x5670 + cycle);
            last_exp0 = (@as(u32, 0xCAFE) << 16) | lo;
            last_exp1 = (@as(u32, w1_hi) << 16) | 0x1234;
            cycle += 1;
        } else {
            if (dflash_mmio.read32(scratch_off) != last_exp0 or
                dflash_mmio.read32(scratch_off + 4) != last_exp1)
            {
                recordFail();
                break;
            }
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}
