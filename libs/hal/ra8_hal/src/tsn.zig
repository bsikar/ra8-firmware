//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the temperature sensor (RA8FW-577). Module stop and the ADC
//! temperature channel live in mstp.zig and adc.zig behind externs.

const common = @import("hal_common.zig");
const prcr = @import("internal/prcr.zig");
const adc_sd = @import("internal/adc_selfdiag.zig");
const tsn = @import("internal/tsn.zig");

const tag = "TSN";

pub const initialized_slot = common.SharedVar(bool, "__ra8_hal_tsn_initialized", false);
pub const high_ref_slot = common.SharedVar(i16, "__ra8_hal_tsn_high_ref", tsn.temp_high_125);
pub const low_ref_slot = common.SharedVar(i16, "__ra8_hal_tsn_low_ref", tsn.temp_low_n40);

const AdcHw = struct {
    pub const read32 = common.FixedMmio(adc_sd.base).read32;
    pub const write32 = common.FixedMmio(adc_sd.base).write32;
    pub fn err(_: AdcHw, msg: [:0]const u8) void {
        common.logError("ADC", msg);
    }
    pub fn errVal(_: AdcHw, code: u16) void {
        common.logErrorVal("ADC", "Error", code);
    }
};

fn tscr() *volatile u8 {
    return @ptrFromInt(tsn.ctrl_base);
}

fn temprcr() *volatile u8 {
    return @ptrFromInt(tsn.temprcr_addr);
}

fn temprlr() *volatile u8 {
    return @ptrFromInt(tsn.temprlr_addr);
}

/// Close the temperature-sensor latch (TEMPRCR.TSNKEEP = 1) once per reset
/// per HUM Figure 55.2 (p 3502) and Ch 6.2.9-10 (p 264-265). TEMPRLR accepts
/// only two writes per reset, so skip if TSNKEEP is already latched.
fn closeTsnLatch() void {
    if (temprcr().* & tsn.temprcr_tsnkeep != 0) return;
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_rst);
    defer window.close();
    temprlr().* = 0;
    temprcr().* = temprcr().* | tsn.temprcr_tsnkeep;
    temprlr().* = tsn.temprlr_lock;
}

fn calWord(index: usize) u32 {
    const p: *const volatile u32 = @ptrFromInt(tsn.cal_base + 4 * index);
    return p.*;
}

fn fail(err: u16, message: [:0]const u8) u16 {
    common.logError(tag, message);
    common.logErrorVal(tag, "Error", err);
    return err;
}

fn busyWaitUs(usec: u16) void {
    var u: u16 = 0;
    while (u < usec) : (u += 1) {
        var i: u16 = 0;
        while (i < tsn.busy_loops_per_us) : (i += 1) asm volatile ("nop");
    }
}

pub fn ra8_tsn_init(cfg: ?*const tsn.Config) u16 {
    const c = cfg orelse {
        common.logError(tag, "cfg must not be nullptr");
        return common.err_null_ptr;
    };
    if (!tsn.configOk(c.*)) return fail(common.err_invalid_arg, "tsn_init: cfg invalid");
    const err = common.ra8_mstp_enable(tsn.mstp_id);
    if (err != common.ok) return fail(err, "tsn_init: mstp enable");
    closeTsnLatch();
    tscr().* = tsn.tscr_tsen;
    busyWaitUs(c.stab_us);
    tscr().* = tsn.tscr_tsen | tsn.tscr_tsoe;
    high_ref_slot.ptr().* = c.high_ref_degc;
    low_ref_slot.ptr().* = c.low_ref_degc;
    initialized_slot.ptr().* = true;
    common.logInfo(tag, "tsn_init");
    return common.ok;
}

/// TSOE first, then TSEN (HUM 55.3.2); the flag drops unconditionally.
pub fn ra8_tsn_deinit() u16 {
    tscr().* = tsn.tscr_tsen;
    tscr().* = 0;
    initialized_slot.ptr().* = false;
    _ = common.ra8_mstp_disable(tsn.mstp_id);
    return common.ok;
}

pub fn ra8_tsn_read_raw(raw: u16, out_code: ?*u16) u16 {
    const out = out_code orelse {
        common.logError(tag, "out_code must not be nullptr");
        return common.err_null_ptr;
    };
    if (!initialized_slot.ptr().*) return common.err_invalid_state;
    out.* = tsn.maskCode(raw);
    return common.ok;
}

pub fn ra8_tsn_convert_to_milli_c(raw_code: u16, out_milli_c: ?*i32) u16 {
    const out = out_milli_c orelse {
        common.logError(tag, "out_milli_c must not be nullptr");
        return common.err_null_ptr;
    };
    if (!initialized_slot.ptr().*) return common.err_invalid_state;
    out.* = tsn.convert(raw_code, calWord(0), calWord(1), high_ref_slot.ptr().*, low_ref_slot.ptr().*) orelse
        return common.err_invalid_state;
    return common.ok;
}

pub fn ra8_tsn_read_die_temp_milli_c(out_milli_c: ?*i32) u16 {
    if (out_milli_c == null) {
        common.logError(tag, "out_milli_c must not be nullptr");
        return common.err_null_ptr;
    }
    if (!initialized_slot.ptr().*) return common.err_invalid_state;
    var adc_raw: u16 = 0;
    const adc_err = adc_sd.readInternalChannel(AdcHw{}, tsn.adc_chan_temperature, &adc_raw);
    if (adc_err != common.ok) return fail(adc_err, "die_temp: adc read");
    var code: u16 = 0;
    const mask_err = ra8_tsn_read_raw(adc_raw, &code);
    if (mask_err != common.ok) return fail(mask_err, "die_temp: read_raw");
    return ra8_tsn_convert_to_milli_c(code, out_milli_c);
}

pub fn ra8_tsn_get_status(out_tscr: ?*u8) u16 {
    const out = out_tscr orelse {
        common.logError(tag, "out_tscr must not be nullptr");
        return common.err_null_ptr;
    };
    out.* = tscr().* & tsn.tscr_all;
    return common.ok;
}

pub fn ra8_tsn_clear_status() u16 {
    tscr().* = 0;
    return common.ok;
}

pub fn ra8_tsn_enter_stop() u16 {
    return common.ra8_mstp_disable(tsn.mstp_id);
}

pub fn ra8_tsn_exit_stop() u16 {
    return common.ra8_mstp_enable(tsn.mstp_id);
}
