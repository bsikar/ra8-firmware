//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for MIPI D-PHY (`inc/ra8_mipi_phy_api.h`, `inc/ra8_mipi_phy_ops.h`,
//! and `ra8_mipi_phy_internal.h`), replacing `ra8_mipi_phy.c`.

const common = @import("abi_common.zig");
const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const phy = @import("internal/mipi_phy.zig");
const timing = @import("internal/mipi_phy_timing.zig");

const tag: [*:0]const u8 = "MIPI_PHY";
const mstp_c_addr: usize = alias.of(phy.mstp_base, options.periph_ns_alias) + phy.off_mstpcrc;

var s_state: phy.State = .{};

const Hw = struct {
    fn reg(off: usize) *volatile u32 {
        return @ptrFromInt(phy.base_addr + off);
    }
    pub fn read32(_: Hw, off: usize) u32 {
        return reg(off).*;
    }
    pub fn write32(_: Hw, off: usize, val: u32) void {
        reg(off).* = val;
    }
    pub fn unstopMstp(_: Hw, mode: u8) void {
        const bit: u5 = if (mode == phy.mode_dsi_host) phy.mstpc_bit_dsi else phy.mstpc_bit_csi;
        const mstpc: *volatile u32 = @ptrFromInt(mstp_c_addr);
        mstpc.* = mstpc.* & ~(@as(u32, 1) << bit);
    }
    pub fn logInfo(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_info(tag, msg);
    }
    pub fn logNull(_: Hw, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn logErr(_: Hw, msg: [*:0]const u8, code: u16) void {
        common.ra8_log_emit_error_val(tag, msg, code);
    }
};

export fn priv_mipi_phy_write_timing(t: *const timing.Timing) void {
    phy.writeTiming(Hw{}, t);
}

export fn ra8_mipi_phy_init(cfg: ?*const phy.Config) u16 {
    return phy.init(Hw{}, &s_state, cfg);
}

export fn ra8_mipi_phy_deinit() u16 {
    return phy.deinit(Hw{});
}

export fn ra8_mipi_phy_reset() u16 {
    return phy.reset(Hw{}, &s_state);
}

export fn ra8_mipi_phy_recover_from_error(cfg: ?*const phy.Config) u16 {
    if (cfg == null) {
        common.ra8_log_emit_error(tag, "recover: cfg must not be nullptr");
        return common.k_ra8_err_null_ptr;
    }
    const r_err = phy.reset(Hw{}, &s_state);
    if (r_err != common.k_ra8_ok) {
        common.ra8_log_emit_error_val(tag, "recover: reset failed", r_err);
        return r_err;
    }
    return phy.init(Hw{}, &s_state, cfg);
}

export fn ra8_mipi_phy_get_status(out_mask: ?*u32) u16 {
    const out = out_mask orelse {
        common.ra8_log_emit_error(tag, "out_mask must not be nullptr");
        return common.k_ra8_err_null_ptr;
    };
    out.* = Hw.read32(Hw{}, phy.off_sfr);
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_is_ldo_stable() bool {
    return (Hw.read32(Hw{}, phy.off_sfr) & phy.sfr_pwrsf) != 0;
}

export fn ra8_mipi_phy_is_pll_locked() bool {
    return (Hw.read32(Hw{}, phy.off_sfr) & phy.sfr_pllsf) != 0;
}

export fn ra8_mipi_phy_wait_ready() u16 {
    return phy.waitReady(Hw{});
}

export fn ra8_mipi_phy_attach_handler(fn_cb: ?phy.EventFn, ctx: ?*anyopaque) u16 {
    s_state.fn_cb = fn_cb;
    s_state.ctx = ctx;
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_dispatch() void {
    phy.dispatch(Hw{}, &s_state);
}

export fn ra8_mipi_phy_ldo_enable() u16 {
    return phy.ldoEnable(Hw{});
}

export fn ra8_mipi_phy_ldo_disable() u16 {
    Hw.write32(Hw{}, phy.off_pwrcr, 0);
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_pll_start() u16 {
    return phy.pllStart(Hw{});
}

export fn ra8_mipi_phy_pll_stop() u16 {
    Hw.write32(Hw{}, phy.off_plocr, phy.plocr_pllstp);
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_set_lane_speed(pll: ?*const timing.Pll) u16 {
    return phy.setLaneSpeed(Hw{}, pll);
}

export fn ra8_mipi_phy_switch_mode(mode: u8) u16 {
    if (mode != phy.mode_dsi_host and mode != phy.mode_csi_device) return common.k_ra8_err_invalid_arg;
    Hw.write32(Hw{}, phy.off_ocr, 0);
    Hw.write32(Hw{}, phy.off_mdc, if (mode == phy.mode_dsi_host) phy.mdc_hosten else 0);
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_set_lane_count(count: u8) u16 {
    return phy.setLaneCount(&s_state, count);
}

export fn ra8_mipi_phy_get_lane_count() u8 {
    return s_state.lane_count;
}

export fn ra8_mipi_phy_set_lane_enable(lane: u8, enable: bool) u16 {
    return phy.setLaneEnable(&s_state, lane, enable);
}

export fn ra8_mipi_phy_is_lane_enabled(lane: u8) bool {
    return phy.isLaneEnabled(&s_state, lane);
}

export fn ra8_mipi_phy_set_clock_mode(mode: u8) u16 {
    if (mode != phy.clk_continuous and mode != phy.clk_noncontinuous) return common.k_ra8_err_invalid_arg;
    s_state.clk_mode = mode;
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_get_clock_mode() u8 {
    return s_state.clk_mode;
}

export fn ra8_mipi_phy_set_eotp(eotp: u8) u16 {
    if (eotp != phy.eotp_enabled and eotp != phy.eotp_disabled) return common.k_ra8_err_invalid_arg;
    s_state.eotp = eotp;
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_get_eotp() u8 {
    return s_state.eotp;
}

export fn ra8_mipi_phy_set_pclka_freq(mhz: u8) u16 {
    return phy.setPclkaFreq(Hw{}, mhz);
}

export fn ra8_mipi_phy_set_escape_divisor(escdiv: u8) u16 {
    return phy.setEscapeDivisor(Hw{}, escdiv);
}

export fn ra8_mipi_phy_validate_pll_band(pll: ?*const timing.Pll, mosc_mhz: u8) u16 {
    return phy.validatePllBand(Hw{}, pll, mosc_mhz);
}
