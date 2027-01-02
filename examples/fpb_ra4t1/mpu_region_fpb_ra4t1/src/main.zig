//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 Cortex-M33 Armv8-M MPU region configuration and access verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const mpu_regs = hal.regs.mpu;
const mpu_mmio = hal.mmio.FixedMmio(mpu_regs.ra8_mpu_core_base_addr){};

const off_type: usize = 0x00;
const off_ctrl: usize = 0x04;
const off_rnr: usize = 0x08;
const off_rbar: usize = 0x0C;
const off_rlar: usize = 0x10;
const off_mair0: usize = 0x30;

const rbar_xn: u32 = 1 << 0;
const rbar_ap_rw_priv: u32 = 0 << 1;
const rbar_ap_ro_priv: u32 = 2 << 1;
const rbar_sh_inner: u32 = 3 << 3;
const rlar_en: u32 = 1 << 0;

var mpu_rw_buf: [32]u8 align(32) = @splat(0);
const mpu_ro_buf: [32]u8 align(32) = .{
    0x41, 0x52, 0x4D, 0x38, 0x4D, 0x50, 0x55, 0x00,
    0x10, 0x20, 0x30, 0x40, 0x50, 0x60, 0x70, 0x80,
    0xA5, 0x5A, 0xC3, 0x3C, 0xDE, 0xAD, 0xBE, 0xEF,
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
};

export var g_mpu_region_pass: u32 = 0;
export var g_mpu_region_fail: u32 = 0;

fn recordFail() void {
    const fail_ptr: *volatile u32 = &g_mpu_region_fail;
    fail_ptr.* = fail_ptr.* +% 1;
}

fn dsbIsb() void {
    asm volatile ("dsb sy" ::: .{ .memory = true });
    asm volatile ("isb" ::: .{ .memory = true });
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

    const dregion = (mpu_mmio.read32(off_type) & mpu_regs.ra8_mpu_type_dregion_mask) >>
        @intCast(mpu_regs.ra8_mpu_type_dregion_shift);
    if (dregion < 8) {
        recordFail();
        return;
    }

    mpu_mmio.write32(off_ctrl, 0);
    dsbIsb();

    const mair0_val: u32 = 0x0000_00FF;
    mpu_mmio.write32(off_mair0, mair0_val);

    const rw_base: u32 = @intFromPtr(&mpu_rw_buf[0]) & 0xFFFF_FFE0;
    const rw_limit: u32 = (rw_base + 31) & 0xFFFF_FFE0;
    const r0_rbar = rw_base | rbar_sh_inner | rbar_ap_rw_priv | rbar_xn;
    const r0_rlar = rw_limit | rlar_en;

    const ro_base: u32 = @intFromPtr(&mpu_ro_buf[0]) & 0xFFFF_FFE0;
    const ro_limit: u32 = (ro_base + 31) & 0xFFFF_FFE0;
    const r1_rbar = ro_base | rbar_sh_inner | rbar_ap_ro_priv | rbar_xn;
    const r1_rlar = ro_limit | rlar_en;

    mpu_mmio.write32(off_rnr, 0);
    mpu_mmio.write32(off_rbar, r0_rbar);
    mpu_mmio.write32(off_rlar, r0_rlar);

    mpu_mmio.write32(off_rnr, 1);
    mpu_mmio.write32(off_rbar, r1_rbar);
    mpu_mmio.write32(off_rlar, r1_rlar);

    const ctrl_val = mpu_regs.ra8_mpu_ctrl_enable | mpu_regs.ra8_mpu_ctrl_privdefena;
    mpu_mmio.write32(off_ctrl, ctrl_val);
    dsbIsb();

    const pass_ptr: *volatile u32 = &g_mpu_region_pass;
    var iter: u8 = 1;

    while (true) : (iter +%= 1) {
        if (mpu_mmio.read32(off_ctrl) != ctrl_val or mpu_mmio.read32(off_mair0) != mair0_val) {
            recordFail();
            break;
        }
        mpu_mmio.write32(off_rnr, 0);
        if (mpu_mmio.read32(off_rbar) != r0_rbar or mpu_mmio.read32(off_rlar) != r0_rlar) {
            recordFail();
            break;
        }
        mpu_mmio.write32(off_rnr, 1);
        if (mpu_mmio.read32(off_rbar) != r1_rbar or mpu_mmio.read32(off_rlar) != r1_rlar) {
            recordFail();
            break;
        }

        var ok = true;
        for (0..32) |i| {
            const rw_elem: *volatile u8 = &mpu_rw_buf[i];
            const ro_elem: *const volatile u8 = &mpu_ro_buf[i];
            const expected: u8 = ro_elem.* ^ iter;
            rw_elem.* = expected;
            if (rw_elem.* != expected) {
                ok = false;
                break;
            }
        }
        if (!ok) {
            recordFail();
            break;
        }

        pass_ptr.* = pass_ptr.* +% 1;
        _ = board.leds.toggle(board.leds.led1);
        board.time.delayCycles(15_000);
    }
}
