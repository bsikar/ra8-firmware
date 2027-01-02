//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig Armv8-M SysTick and DWT cycle-counter driver.

const regs = @import("systick_regs");
const reload_math = @import("systick_reload");
const scb = @import("scb_unit");

pub const ReloadError = reload_math.ReloadError;
pub const SystickError = error{
    /// Caller supplied a reload wider than the 24-bit `SYST_RVR` field.
    OutOfRange,
};
pub const StatusCode = scb.StatusCode;
pub const reloadFor = reload_math.reloadFor;
pub const fits = reload_math.fits;
pub const setLogErrorHook = scb.setLogErrorHook;

pub const clock_source = struct {
    pub const external: u8 = 0;
    pub const cpu: u8 = 1;
};

const tag: [*:0]const u8 = "ra8_systick";

fn checkReload(reload: u32) SystickError!void {
    if (!reload_math.fits(reload)) {
        scb.emitError(tag, "reload exceeds 24-bit SysTick range");
        return error.OutOfRange;
    }
}

fn statusForReloadError(e: ReloadError) StatusCode {
    return switch (e) {
        error.ZeroRate => blk: {
            scb.emitError(tag, "cpu_hz / tick_hz must be non-zero");
            break :blk .invalid_arg;
        },
        error.ClockBelowTick => blk: {
            scb.emitError(tag, "cpu_hz below one tick period");
            break :blk .invalid_arg;
        },
        error.OutOfRange => blk: {
            scb.emitError(tag, "reload exceeds 24-bit SysTick range");
            break :blk .out_of_range;
        },
    };
}

pub fn reloadForCode(cpu_hz: u32, tick_hz: u32, out_reload: ?*u32) i32 {
    const slot = out_reload orelse {
        scb.emitError(tag, "out_reload is NULL");
        return StatusCode.null_ptr.toAbiCode();
    };

    const reload = reload_math.reloadFor(cpu_hz, tick_hz) catch |e| {
        return statusForReloadError(e).toAbiCode();
    };

    slot.* = reload;
    return StatusCode.ok.toAbiCode();
}

pub fn configure(reload: u32, src: u8, tick_irq: bool) i32 {
    checkReload(reload) catch return StatusCode.out_of_range.toAbiCode();

    regs.write(regs.addr.syst_csr, 0);
    regs.write(regs.addr.syst_rvr, reload);
    regs.write(regs.addr.syst_cvr, 0);

    var csr: u32 = regs.bits.csr_enable;
    if (tick_irq) csr |= regs.bits.csr_tickint;
    if (src == clock_source.cpu) csr |= regs.bits.csr_clksource;
    regs.write(regs.addr.syst_csr, csr);

    return StatusCode.ok.toAbiCode();
}

pub fn setReload(reload: u32) i32 {
    checkReload(reload) catch return StatusCode.out_of_range.toAbiCode();

    regs.write(regs.addr.syst_rvr, reload);
    regs.write(regs.addr.syst_cvr, 0);
    return StatusCode.ok.toAbiCode();
}

pub fn reloadValue() u32 {
    return regs.read(regs.addr.syst_rvr);
}

pub fn currentValue() u32 {
    return regs.read(regs.addr.syst_cvr);
}

pub fn dwtCyccntEnable() void {
    scb.traceEnable();
    regs.setBits(regs.addr.dwt_ctrl, regs.bits.dwt_cyccntena);
}

pub fn dwtCyccntReset() void {
    regs.write(regs.addr.dwt_cyccnt, 0);
}

pub fn dwtCyccntRead() u32 {
    return regs.read(regs.addr.dwt_cyccnt);
}
