//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 I3C0 legacy I2C-mode bus init, START/NACK/STOP probe, and idle recovery.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const dev_map = hal.regs.device_map.mapFor(.ra4t1);
const mstp_mmio = hal.mmio.FixedMmio(dev_map.mstp_base){};
const i3c0_mmio = hal.mmio.FixedMmio(0x4011_F000){};

const mstp_off_b: usize = 0x04;
const mstp_i3c0_bit: u32 = @as(u32, 1) << 4;

const off_prts: usize = 0x000;
const off_bctl: usize = 0x014;
const off_msdvad: usize = 0x018;
const off_rstctl: usize = 0x020;
const off_cndctl: usize = 0x140;
const off_ntdtbp0: usize = 0x158;
const off_bst: usize = 0x1D0;
const off_bcst: usize = 0x210;

const cndctl_stcnd: u32 = 0x0000_0001;
const cndctl_spcnd: u32 = 0x0000_0004;
const bst_stcnddf: u32 = 0x0000_0001;
const bst_spcnddf: u32 = 0x0000_0002;
const bst_nackdf: u32 = 0x0000_0010;
const bcst_bfref: u32 = 0x0000_0001;

export var g_i2c_loopback_pass: u32 = 0;
export var g_i2c_loopback_fail: u32 = 0;

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_i2c_loopback_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn probeUnpopulatedAddr(addr7: u8) bool {
    if ((i3c0_mmio.read32(off_bcst) & bcst_bfref) == 0) return false;

    // Clear prior status bits and request START condition.
    i3c0_mmio.write32(off_bst, 0);
    i3c0_mmio.write32(off_cndctl, cndctl_stcnd);

    var wait: u32 = 0;
    while (wait < 100_000 and (i3c0_mmio.read32(off_bst) & bst_stcnddf) == 0) : (wait += 1) {}
    if ((i3c0_mmio.read32(off_bst) & bst_stcnddf) == 0) return false;

    // Transmit 7-bit write address for unpopulated bus slot and expect clean NACK.
    i3c0_mmio.write32(off_ntdtbp0, @as(u32, addr7) << 1);

    wait = 0;
    while (wait < 100_000 and (i3c0_mmio.read32(off_bst) & bst_nackdf) == 0) : (wait += 1) {}
    if ((i3c0_mmio.read32(off_bst) & bst_nackdf) == 0) return false;

    // Clear flags, issue STOP, and confirm bus returns to free state.
    i3c0_mmio.write32(off_bst, 0);
    i3c0_mmio.write32(off_cndctl, cndctl_spcnd);

    wait = 0;
    while (wait < 100_000 and (i3c0_mmio.read32(off_bst) & bst_spcnddf) == 0) : (wait += 1) {}
    if ((i3c0_mmio.read32(off_bst) & bst_spcnddf) == 0) return false;
    if ((i3c0_mmio.read32(off_bcst) & bcst_bfref) == 0) return false;

    i3c0_mmio.write32(off_bst, 0);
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

    if (board.pins.pmod1I2cInit() != board.Err.ok) {
        recordFail();
        return;
    }

    mstp_mmio.rmw32(mstp_off_b, mstp_i3c0_bit, 0);
    _ = mstp_mmio.read32(mstp_off_b);

    // Software reset, switch to legacy I2C protocol mode (PRTS.PRTMD = 1), enable controller.
    i3c0_mmio.write32(off_rstctl, 0x0000_0001);
    i3c0_mmio.write32(off_prts, 0x0000_0001);
    i3c0_mmio.write32(off_msdvad, 0x0000_0000);
    i3c0_mmio.write32(off_bctl, @as(u32, 1) << 31);

    if ((i3c0_mmio.read32(off_prts) & 1) == 0 or (i3c0_mmio.read32(off_bcst) & bcst_bfref) == 0) {
        recordFail();
        return;
    }

    const pass_ptr: *volatile u32 = &g_i2c_loopback_pass;
    const scan_addrs = [_]u8{ 0x50, 0x51, 0x68 };
    var idx: usize = 0;

    while (true) : (idx = (idx + 1) % scan_addrs.len) {
        if (!probeUnpopulatedAddr(scan_addrs[idx])) {
            recordFail();
            break;
        }
        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}
