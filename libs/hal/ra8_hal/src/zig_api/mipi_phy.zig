//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` MIPI D-PHY.

const phy_d = @import("../direct/mipi_phy.zig");
const ops_d = @import("../direct/mipi_phy_ops.zig");
const tim_d = @import("../direct/mipi_phy_timing.zig");

const phy_impl = @import("../internal/mipi_phy.zig");
const ops_impl = @import("../internal/mipi_phy_ops.zig");
const tim_impl = @import("../internal/mipi_phy_timing.zig");

pub const Config = phy_impl.Config;
pub const EventFn = phy_impl.EventFn;
pub const State = ops_impl.State;
pub const Dual = ops_impl.Dual;
pub const Status = ops_impl.Status;
pub const Pll = tim_impl.Pll;
pub const Timing = tim_impl.Timing;

pub const init = phy_d.ra8_mipi_phy_init;
pub const deinit = phy_d.ra8_mipi_phy_deinit;
pub const reset = phy_d.ra8_mipi_phy_reset;
pub const recoverFromError = phy_d.ra8_mipi_phy_recover_from_error;
pub const getStatus = phy_d.ra8_mipi_phy_get_status;
pub const isLdoStable = phy_d.ra8_mipi_phy_is_ldo_stable;
pub const isPllLocked = phy_d.ra8_mipi_phy_is_pll_locked;
pub const waitReady = phy_d.ra8_mipi_phy_wait_ready;
pub const attachHandler = phy_d.ra8_mipi_phy_attach_handler;
pub const dispatch = phy_d.ra8_mipi_phy_dispatch;
pub const ldoEnable = phy_d.ra8_mipi_phy_ldo_enable;
pub const ldoDisable = phy_d.ra8_mipi_phy_ldo_disable;
pub const pllStart = phy_d.ra8_mipi_phy_pll_start;
pub const pllStop = phy_d.ra8_mipi_phy_pll_stop;
pub const setLaneSpeed = phy_d.ra8_mipi_phy_set_lane_speed;
pub const switchMode = phy_d.ra8_mipi_phy_switch_mode;
pub const setLaneCount = phy_d.ra8_mipi_phy_set_lane_count;
pub const getLaneCount = phy_d.ra8_mipi_phy_get_lane_count;
pub const setLaneEnable = phy_d.ra8_mipi_phy_set_lane_enable;
pub const isLaneEnabled = phy_d.ra8_mipi_phy_is_lane_enabled;
pub const setClockMode = phy_d.ra8_mipi_phy_set_clock_mode;
pub const getClockMode = phy_d.ra8_mipi_phy_get_clock_mode;
pub const setEotp = phy_d.ra8_mipi_phy_set_eotp;
pub const getEotp = phy_d.ra8_mipi_phy_get_eotp;
pub const setPclkaFreq = phy_d.ra8_mipi_phy_set_pclka_freq;
pub const setEscapeDivisor = phy_d.ra8_mipi_phy_set_escape_divisor;
pub const validatePllBand = phy_d.ra8_mipi_phy_validate_pll_band;

pub const computePllFreq = ops_d.ra8_mipi_phy_compute_pll_freq;
pub const computeLaneRateMbps = ops_d.ra8_mipi_phy_compute_lane_rate_mbps;
pub const lookupTiming = ops_d.ra8_mipi_phy_lookup_timing;
pub const getStatusDecoded = ops_d.ra8_mipi_phy_get_status_decoded;
pub const getState = ops_d.ra8_mipi_phy_get_state;
pub const getActiveMode = ops_d.ra8_mipi_phy_get_active_mode;
pub const setDualMode = ops_d.ra8_mipi_phy_set_dual_mode;
pub const getDualMode = ops_d.ra8_mipi_phy_get_dual_mode;
pub const dualModeCanAcquire = ops_d.ra8_mipi_phy_dual_mode_can_acquire;
pub const setPclkaFreqHz = ops_d.ra8_mipi_phy_set_pclka_freq_hz;
pub const selectTiming = tim_d.ra8_mipi_phy_select_timing;

pub const enterStop = @import("../direct/mipi_phy.zig").ra8_mipi_phy_deinit;
pub const exitStop = @import("../direct/mipi_phy.zig").ra8_mipi_phy_init;

pub const StatusDecoded = @import("../internal/mipi_phy_ops.zig").Status;
