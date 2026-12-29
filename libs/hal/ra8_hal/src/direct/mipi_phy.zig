//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for MIPI D-PHY (`ra8_mipi_phy_ops`,
//! and `ra8_mipi_phy_internal`).

pub fn WithNs(comptime periph_ns_alias: bool) type {
    return struct {
        const Self = @This();
        const common = @import("../hal_common.zig");
        const alias = @import("../internal/periph_alias.zig");
        const phy = @import("../internal/mipi_phy.zig");
        const timing = @import("../internal/mipi_phy_timing.zig");

        const tag: [:0]const u8 = "MIPI_PHY";
        const mstp_c_addr: usize = alias.of(phy.mstp_base, periph_ns_alias) + phy.off_mstpcrc;

        var state: phy.State = .{};

        const Hw = struct {
            pub const read32 = common.FixedMmio(phy.base_addr).read32;
            pub const write32 = common.FixedMmio(phy.base_addr).write32;
            pub fn unstopMstp(_: Hw, mode: u8) void {
                const bit: u5 = if (mode == phy.mode_dsi_host) phy.mstpc_bit_dsi else phy.mstpc_bit_csi;
                const mstpc: *volatile u32 = @ptrFromInt(mstp_c_addr);
                mstpc.* = mstpc.* & ~(@as(u32, 1) << bit);
            }
            pub const logInfo = common.Log(tag).logInfo;
            pub fn logNull(_: Hw, msg: [:0]const u8) void {
                common.logError(tag, msg);
            }
            pub fn logErr(_: Hw, msg: [:0]const u8, code: u16) void {
                common.logErrorVal(tag, msg, code);
            }
        };

        pub fn ra8_mipi_phy_init(cfg: ?*const phy.Config) u16 {
            return phy.init(Hw{}, &state, cfg);
        }

        pub fn ra8_mipi_phy_deinit() u16 {
            return phy.deinit(Hw{});
        }

        pub fn ra8_mipi_phy_reset() u16 {
            return phy.reset(Hw{}, &state);
        }

        pub fn ra8_mipi_phy_recover_from_error(cfg: ?*const phy.Config) u16 {
            if (cfg == null) {
                common.logError(tag, "recover: cfg must not be nullptr");
                return common.err_null_ptr;
            }
            const r_err = phy.reset(Hw{}, &state);
            if (r_err != common.ok) {
                common.logErrorVal(tag, "recover: reset failed", r_err);
                return r_err;
            }
            return phy.init(Hw{}, &state, cfg);
        }

        pub fn ra8_mipi_phy_get_status(out_mask: ?*u32) u16 {
            const out = out_mask orelse {
                common.logError(tag, "out_mask must not be nullptr");
                return common.err_null_ptr;
            };
            out.* = Hw.read32(Hw{}, phy.off_sfr);
            return common.ok;
        }

        pub fn ra8_mipi_phy_is_ldo_stable() bool {
            return (Hw.read32(Hw{}, phy.off_sfr) & phy.sfr_pwrsf) != 0;
        }

        pub fn ra8_mipi_phy_is_pll_locked() bool {
            return (Hw.read32(Hw{}, phy.off_sfr) & phy.sfr_pllsf) != 0;
        }

        pub fn ra8_mipi_phy_wait_ready() u16 {
            return phy.waitReady(Hw{});
        }

        pub fn ra8_mipi_phy_attach_handler(fn_cb: ?phy.EventFn, ctx: ?*anyopaque) u16 {
            state.fn_cb = fn_cb;
            state.ctx = ctx;
            return common.ok;
        }

        pub fn ra8_mipi_phy_dispatch() void {
            phy.dispatch(Hw{}, &state);
        }

        pub fn ra8_mipi_phy_ldo_enable() u16 {
            return phy.ldoEnable(Hw{});
        }

        pub fn ra8_mipi_phy_ldo_disable() u16 {
            Hw.write32(Hw{}, phy.off_pwrcr, 0);
            return common.ok;
        }

        pub fn ra8_mipi_phy_pll_start() u16 {
            return phy.pllStart(Hw{});
        }

        pub fn ra8_mipi_phy_pll_stop() u16 {
            Hw.write32(Hw{}, phy.off_plocr, phy.plocr_pllstp);
            return common.ok;
        }

        pub fn ra8_mipi_phy_set_lane_speed(pll: ?*const timing.Pll) u16 {
            return phy.setLaneSpeed(Hw{}, pll);
        }

        pub fn ra8_mipi_phy_switch_mode(mode: u8) u16 {
            if (mode != phy.mode_dsi_host and mode != phy.mode_csi_device) return common.err_invalid_arg;
            Hw.write32(Hw{}, phy.off_ocr, 0);
            Hw.write32(Hw{}, phy.off_mdc, if (mode == phy.mode_dsi_host) phy.mdc_hosten else 0);
            return common.ok;
        }

        pub fn ra8_mipi_phy_set_lane_count(count: u8) u16 {
            return phy.setLaneCount(&state, count);
        }

        pub fn ra8_mipi_phy_get_lane_count() u8 {
            return state.lane_count;
        }

        pub fn ra8_mipi_phy_set_lane_enable(lane: u8, enable: bool) u16 {
            return phy.setLaneEnable(&state, lane, enable);
        }

        pub fn ra8_mipi_phy_is_lane_enabled(lane: u8) bool {
            return phy.isLaneEnabled(&state, lane);
        }

        pub fn ra8_mipi_phy_set_clock_mode(mode: u8) u16 {
            if (mode != phy.clk_continuous and mode != phy.clk_noncontinuous) return common.err_invalid_arg;
            state.clk_mode = mode;
            return common.ok;
        }

        pub fn ra8_mipi_phy_get_clock_mode() u8 {
            return state.clk_mode;
        }

        pub fn ra8_mipi_phy_set_eotp(eotp: u8) u16 {
            if (eotp != phy.eotp_enabled and eotp != phy.eotp_disabled) return common.err_invalid_arg;
            state.eotp = eotp;
            return common.ok;
        }

        pub fn ra8_mipi_phy_get_eotp() u8 {
            return state.eotp;
        }

        pub fn ra8_mipi_phy_set_pclka_freq(mhz: u8) u16 {
            return phy.setPclkaFreq(Hw{}, mhz);
        }

        pub fn ra8_mipi_phy_set_escape_divisor(escdiv: u8) u16 {
            return phy.setEscapeDivisor(Hw{}, escdiv);
        }

        pub fn ra8_mipi_phy_validate_pll_band(pll: ?*const timing.Pll, mosc_mhz: u8) u16 {
            return phy.validatePllBand(Hw{}, pll, mosc_mhz);
        }
    };
}

pub const default = WithNs(@import("ra8_hal_options").periph_ns_alias);
pub const ra8_mipi_phy_init = default.ra8_mipi_phy_init;
pub const ra8_mipi_phy_deinit = default.ra8_mipi_phy_deinit;
pub const ra8_mipi_phy_reset = default.ra8_mipi_phy_reset;
pub const ra8_mipi_phy_recover_from_error = default.ra8_mipi_phy_recover_from_error;
pub const ra8_mipi_phy_get_status = default.ra8_mipi_phy_get_status;
pub const ra8_mipi_phy_is_ldo_stable = default.ra8_mipi_phy_is_ldo_stable;
pub const ra8_mipi_phy_is_pll_locked = default.ra8_mipi_phy_is_pll_locked;
pub const ra8_mipi_phy_wait_ready = default.ra8_mipi_phy_wait_ready;
pub const ra8_mipi_phy_attach_handler = default.ra8_mipi_phy_attach_handler;
pub const ra8_mipi_phy_dispatch = default.ra8_mipi_phy_dispatch;
pub const ra8_mipi_phy_ldo_enable = default.ra8_mipi_phy_ldo_enable;
pub const ra8_mipi_phy_ldo_disable = default.ra8_mipi_phy_ldo_disable;
pub const ra8_mipi_phy_pll_start = default.ra8_mipi_phy_pll_start;
pub const ra8_mipi_phy_pll_stop = default.ra8_mipi_phy_pll_stop;
pub const ra8_mipi_phy_set_lane_speed = default.ra8_mipi_phy_set_lane_speed;
pub const ra8_mipi_phy_switch_mode = default.ra8_mipi_phy_switch_mode;
pub const ra8_mipi_phy_set_lane_count = default.ra8_mipi_phy_set_lane_count;
pub const ra8_mipi_phy_get_lane_count = default.ra8_mipi_phy_get_lane_count;
pub const ra8_mipi_phy_set_lane_enable = default.ra8_mipi_phy_set_lane_enable;
pub const ra8_mipi_phy_is_lane_enabled = default.ra8_mipi_phy_is_lane_enabled;
pub const ra8_mipi_phy_set_clock_mode = default.ra8_mipi_phy_set_clock_mode;
pub const ra8_mipi_phy_get_clock_mode = default.ra8_mipi_phy_get_clock_mode;
pub const ra8_mipi_phy_set_eotp = default.ra8_mipi_phy_set_eotp;
pub const ra8_mipi_phy_get_eotp = default.ra8_mipi_phy_get_eotp;
pub const ra8_mipi_phy_set_pclka_freq = default.ra8_mipi_phy_set_pclka_freq;
pub const ra8_mipi_phy_set_escape_divisor = default.ra8_mipi_phy_set_escape_divisor;
pub const ra8_mipi_phy_validate_pll_band = default.ra8_mipi_phy_validate_pll_band;
