//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Non-exporting Zig MMIO helpers for LPM shared by `lpm.zig` and `lpm_ulpt.zig`.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const lpm = @import("internal/lpm.zig");

const tag = "LPM";
const ok = lpm.codes.ok;
const freestanding = builtin.os.tag == .freestanding;

pub const Hw = common.AbsMmio;

pub const hw = Hw{};

const ra8_hw_dsb = common.dsb;
const ra8_hw_wfi = common.hwWfi;

pub fn waitForInterrupt() void {
    if (freestanding) {
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
        asm volatile ("wfi" ::: .{ .memory = true });
    } else {
        ra8_hw_dsb();
        ra8_hw_wfi();
    }
}

pub fn prcrUnlock() u16 {
    lpm.setPrc1(hw, true);
    return ok;
}

pub fn prcrRelock() u16 {
    lpm.setPrc1(hw, false);
    return ok;
}

pub fn armWupen1Bits(bits: u32) u16 {
    lpm.setWupen(hw, lpm.off.wupen1, bits, true);
    return ok;
}

pub fn clearWupen1Bits(bits: u32) u16 {
    lpm.setWupen(hw, lpm.off.wupen1, bits, false);
    return ok;
}

pub fn setClockStop(clock: u8, stop: bool) u16 {
    if (clock >= lpm.clock_count) {
        common.logError(tag, "set_clock_stop: bad clock");
        return lpm.codes.invalid_arg;
    }
    lpm.clockStop(hw, clock, stop);
    return ok;
}

pub fn enterSleep(mode: u8) u16 {
    if (!lpm.validMode(mode)) {
        common.logError(tag, "lpm_enter_sleep: bad mode");
        common.logErrorVal(tag, "Error", lpm.codes.invalid_arg);
        return lpm.codes.invalid_arg;
    }
    common.logInfoVal(tag, "lpm_enter_sleep mode", mode);
    lpm.armSleep(hw, mode);
    waitForInterrupt();
    lpm.disarmSleep(hw);
    return ok;
}
