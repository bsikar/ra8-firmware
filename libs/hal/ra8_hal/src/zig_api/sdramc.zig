//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` External Bus SDRAM Controller (SDRAMC).

const impl = @import("../internal/sdramc.zig");
const d_sdramc = @import("../direct/sdramc.zig");

pub const base = impl.base;
pub const sdccr_cfg_32bit = impl.sdccr_cfg_32bit;
pub const sdccr_enable = impl.sdccr_enable;

pub const init = d_sdramc.ra8_sdramc_init;
pub const deinit = d_sdramc.ra8_sdramc_deinit;
pub const setRefreshInterval = d_sdramc.ra8_sdramc_set_refresh_interval;
pub const getStatus = d_sdramc.ra8_sdramc_get_status;
pub const enterStop = d_sdramc.ra8_sdramc_enter_stop;
pub const exitStop = d_sdramc.ra8_sdramc_exit_stop;
pub const enterSelfRefresh = d_sdramc.ra8_sdramc_enter_self_refresh;
pub const exitSelfRefresh = d_sdramc.ra8_sdramc_exit_self_refresh;
