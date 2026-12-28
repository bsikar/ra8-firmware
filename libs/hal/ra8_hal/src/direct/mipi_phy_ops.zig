//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the MIPI D-PHY helpers (RA8FW-575).
//! The PLL math, the timing table and the PCLKA setter live in mipi_phy*.zig. The
//! module-stop read goes through ra8_mstp_is_stopped so the NS alias
//! (RA8_PERIPH_NS_ALIAS) stays handled in one place.

const common = @import("../hal_common.zig");
const ops = @import("../internal/mipi_phy_ops.zig");

const tag = "MIPI_PHY";

pub const dual_mode_slot = common.SharedVar(ops.Dual, "__ra8_hal_direct_mipi_phy_ops_dual_mode", .off);

const mipi_timing_mod = @import("../internal/mipi_phy_timing.zig");
fn mipi_phy_compute_freq(pll: *const anyopaque, mosc_mhz: u8) u32 {
    return mipi_timing_mod.computeFreq(@ptrCast(@alignCast(pll)), mosc_mhz);
}
fn mipi_phy_find_timing(mode: u8, pclka_mhz: u8, rate_mbps: u16, out: *anyopaque) u16 {
    const dst: *mipi_timing_mod.Timing = @ptrCast(@alignCast(out));
    dst.* = mipi_timing_mod.findTiming(mode, pclka_mhz, rate_mbps) catch |err| switch (err) {
        error.InvalidArg => return common.err_invalid_arg,
        error.NotSupported => return common.err_not_supported,
    };
    return common.ok;
}
const ra8_mipi_phy_set_pclka_freq = @import("mipi_phy.zig").ra8_mipi_phy_set_pclka_freq;
inline fn ra8_mstp_is_stopped(_p0: u16, _p1: *bool) u16 {
    const target = @import("../mstp.zig").ra8_mstp_is_stopped;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

fn reg(off: usize) u32 {
    const p: *const volatile u32 = @ptrFromInt(ops.base_addr + off);
    return p.*;
}

/// Fails closed: an unreadable module-stop bit counts as stopped.
fn isStopped() bool {
    var stopped = true;
    if (ra8_mstp_is_stopped(ops.mstp_id, &stopped) != common.ok) return true;
    return stopped;
}

pub fn ra8_mipi_phy_compute_pll_freq(pll: ?*const anyopaque, mosc_mhz: u8, out_mhz: ?*u32) u16 {
    const p = pll orelse {
        common.logError(tag, "pll must not be nullptr");
        return common.err_null_ptr;
    };
    const out = out_mhz orelse {
        common.logError(tag, "out_mhz must not be nullptr");
        return common.err_null_ptr;
    };
    if (!ops.moscOk(mosc_mhz)) return common.err_invalid_arg;
    out.* = mipi_phy_compute_freq(p, mosc_mhz);
    return common.ok;
}

/// The C wrote through out_mbps unchecked; a null now returns null_ptr.
pub fn ra8_mipi_phy_compute_lane_rate_mbps(pll: ?*const anyopaque, mosc_mhz: u8, out_mbps: ?*u32) u16 {
    var freq_mhz: u32 = 0;
    const err = ra8_mipi_phy_compute_pll_freq(pll, mosc_mhz, &freq_mhz);
    if (err != common.ok) return err;
    const out = out_mbps orelse return common.err_null_ptr;
    out.* = freq_mhz / ops.lane_rate_div;
    return common.ok;
}

pub fn ra8_mipi_phy_lookup_timing(mode: u8, pclka_mhz: u8, rate_mbps: u16, out_timing: ?*anyopaque) u16 {
    const out = out_timing orelse {
        common.logError(tag, "out_timing must not be nullptr");
        return common.err_null_ptr;
    };
    return mipi_phy_find_timing(mode, pclka_mhz, rate_mbps, out);
}

pub fn ra8_mipi_phy_get_status_decoded(out: ?*ops.Status) u16 {
    const o = out orelse {
        common.logError(tag, "out must not be nullptr");
        return common.err_null_ptr;
    };
    o.* = ops.decodeStatus(reg(ops.off_sfr));
    return common.ok;
}

pub fn ra8_mipi_phy_get_state() u8 {
    if (isStopped()) return @backingInt(ops.State.off);
    return @backingInt(ops.state(false, reg(ops.off_sfr), reg(ops.off_ocr)));
}

pub fn ra8_mipi_phy_get_active_mode() u8 {
    if (isStopped()) return ops.mode_csi_device;
    return ops.activeMode(false, reg(ops.off_mdc));
}

pub fn ra8_mipi_phy_set_dual_mode(mode: u8) u16 {
    dual_mode_slot.ptr().* = ops.dualFromInt(mode) orelse return common.err_invalid_arg;
    return common.ok;
}

pub fn ra8_mipi_phy_get_dual_mode() u8 {
    return @backingInt(dual_mode_slot.ptr().*);
}

pub fn ra8_mipi_phy_dual_mode_can_acquire(requestor: u8) bool {
    return ops.canAcquire(dual_mode_slot.ptr().*, requestor);
}

pub fn ra8_mipi_phy_set_pclka_freq_hz(hz: u32) u16 {
    const mhz = ops.pclkaMhz(hz) orelse return common.err_invalid_arg;
    return ra8_mipi_phy_set_pclka_freq(mhz);
}
