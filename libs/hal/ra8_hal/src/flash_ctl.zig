//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the MRAM control calls moved out of ra8_flash_config
//! (RA8FW-806, RA8FW-807). Register words are in internal/flash_ctl.zig.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const rt = @import("flash_rt.zig");
const ctl = @import("internal/flash_ctl.zig");

const ok = common.ok;
const null_ptr = common.err_null_ptr;

const Hw = common.AbsMmio;

const hw = Hw{};

export fn ra8_flash_zeroize_huk() u16 {
    if (!rt.ready("zeroize before init")) return common.err_not_initialized;
    return if (ctl.zeroize(hw, ctl.zeroize_spin)) ok else common.err_hw_timeout;
}

export fn ra8_flash_set_security_attribution(new_msar: u16) u16 {
    hw.write16(ctl.reg(ctl.off_msar), new_msar);
    return ok;
}

export fn ra8_flash_set_ecc_encoder_enable(enable: bool) u16 {
    hw.write16(ctl.reg(ctl.off_mrceecc), ctl.encoderWord(enable));
    return ok;
}

export fn ra8_flash_set_ecc_decoder_enable(enable: bool) u16 {
    hw.write16(ctl.reg(ctl.off_mrcdecc), ctl.decoderWord(enable));
    return ok;
}

export fn ra8_flash_get_ecc_error_addr(code_ted: ?*u32, code_dec: ?*u32, extra_ted: ?*u32, extra_dec: ?*u32) u16 {
    const ct = code_ted orelse {
        _ = rt.present(null, "out_code_ted null");
        return null_ptr;
    };
    const cd = code_dec orelse {
        _ = rt.present(null, "out_code_dec null");
        return null_ptr;
    };
    const et = extra_ted orelse {
        _ = rt.present(null, "out_extra_ted null");
        return null_ptr;
    };
    const ed = extra_dec orelse {
        _ = rt.present(null, "out_extra_dec null");
        return null_ptr;
    };
    ct.* = hw.read32(ctl.reg(ctl.off_mrcrtea));
    cd.* = hw.read32(ctl.reg(ctl.off_mrcrdea));
    et.* = hw.read32(ctl.reg(ctl.off_mrertea));
    ed.* = hw.read32(ctl.reg(ctl.off_mrerdea));
    return ok;
}

export fn ra8_flash_get_program_error_addr(out_addr: ?*u32) u16 {
    const out = out_addr orelse {
        _ = rt.present(null, "out_addr must not be nullptr");
        return null_ptr;
    };
    out.* = hw.read32(ctl.reg(ctl.off_mrcpea));
    return ok;
}

export fn ra8_flash_set_update_transfer(list_select: u8) u16 {
    if (list_select > ctl.max_list_select) return common.err_invalid_arg;
    hw.write8(ctl.reg(ctl.off_mctrlsr), list_select & ctl.mctrlsr_list_mask);
    hw.write16(ctl.reg(ctl.off_mctrcntr), ctl.mctrcntr_start);
    return ok;
}

export fn ra8_flash_get_update_status(busy: ?*u8, done: ?*u8, err: ?*u8) u16 {
    const b = busy orelse {
        _ = rt.present(null, "out_busy null");
        return null_ptr;
    };
    const d = done orelse {
        _ = rt.present(null, "out_done null");
        return null_ptr;
    };
    const e = err orelse {
        _ = rt.present(null, "out_err null");
        return null_ptr;
    };
    const s = ctl.status(hw.read16(ctl.reg(ctl.off_mctrstatr)));
    b.* = s.busy;
    d.* = s.done;
    e.* = s.err;
    return ok;
}

export fn ra8_flash_msuinitr_kick() u16 {
    const reg: *volatile u16 = @ptrFromInt(ctl.reg(ctl.off_msuinitr));
    reg.* = ctl.msuinitr_full_init;
    var i: u32 = 0;
    while (i < ctl.pe_spin_limit) : (i += 1) {
        const cond = reg.* & ctl.msuinitr_suinit == 0;
        const done = common.waitEval(reg, i, cond);
        if (done) return ok;
    }
    return common.err_hw_timeout;
}

export fn ra8_flash_update_clock_freq(mrcfreq_mhz: u16, mrefreq_mhz: u8) u16 {
    if (!ctl.freqOk(mrcfreq_mhz, mrefreq_mhz)) return common.err_invalid_arg;
    const prefetch_was = rt.ra8_flash_rt.prefetch_on;
    rt.setPrefetch(false);
    hw.write32(ctl.reg(ctl.off_mrcfreq), ctl.mrcfreqWord(mrcfreq_mhz));
    hw.write32(ctl.reg(ctl.off_mrefreq), ctl.mrefreqWord(mrefreq_mhz));
    rt.setPrefetch(prefetch_was);
    return ok;
}
