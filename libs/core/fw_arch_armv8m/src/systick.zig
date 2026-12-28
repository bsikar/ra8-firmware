//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig Armv8-M SysTick and DWT cycle-counter driver.
//! Temporary C-ABI compatibility exports live in `compat_exports.zig`.

const regs = @import("systick_regs");
const reload_math = @import("systick_reload");
const scb = @import("scb_unit");

pub const ReloadError = reload_math.ReloadError;
pub const reloadFor = reload_math.reloadFor;
pub const fits = reload_math.fits;
pub const setLogErrorHook = scb.setLogErrorHook;

const err = struct {
    pub const ok: i32 = 0;
    pub const invalid_arg: i32 = 0x103;
    pub const out_of_range: i32 = 0x208;
    pub const null_ptr: i32 = 0x504;
};

pub const clock_source = struct {
    pub const external: u8 = 0;
    pub const cpu: u8 = 1;
};

const tag: [*:0]const u8 = "ra8_systick";

fn rejectWideReload(reload: u32) ?i32 {
    if (reload_math.fits(reload)) return null;
    scb.emitError(tag, "reload exceeds 24-bit SysTick range");
    return err.out_of_range;
}

pub fn reloadForCode(cpu_hz: u32, tick_hz: u32, out_reload: ?*u32) i32 {
    const slot = out_reload orelse {
        scb.emitError(tag, "out_reload is NULL");
        return err.null_ptr;
    };

    const reload = reload_math.reloadFor(cpu_hz, tick_hz) catch |e| switch (e) {
        error.ZeroRate => {
            scb.emitError(tag, "cpu_hz / tick_hz must be non-zero");
            return err.invalid_arg;
        },
        error.ClockBelowTick => {
            scb.emitError(tag, "cpu_hz below one tick period");
            return err.invalid_arg;
        },
        error.OutOfRange => {
            scb.emitError(tag, "reload exceeds 24-bit SysTick range");
            return err.out_of_range;
        },
    };

    slot.* = reload;
    return err.ok;
}

pub fn configure(reload: u32, src: u8, tick_irq: bool) i32 {
    if (rejectWideReload(reload)) |code| return code;

    regs.write(regs.addr.syst_csr, 0);
    regs.write(regs.addr.syst_rvr, reload);
    regs.write(regs.addr.syst_cvr, 0);

    var csr: u32 = regs.bits.csr_enable;
    if (tick_irq) csr |= regs.bits.csr_tickint;
    if (src == clock_source.cpu) csr |= regs.bits.csr_clksource;
    regs.write(regs.addr.syst_csr, csr);

    return err.ok;
}

pub fn setReload(reload: u32) i32 {
    if (rejectWideReload(reload)) |code| return code;

    regs.write(regs.addr.syst_rvr, reload);
    regs.write(regs.addr.syst_cvr, 0);
    return err.ok;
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
