//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` On-Chip Temperature Sensor (TSN).

const impl = @import("../internal/tsn.zig");
const unit = @import("../tsn.zig");

pub const Config = impl.Config;
pub const adc_chan_temperature = impl.adc_chan_temperature;
pub const code_mask = impl.code_mask;
pub const configOk = impl.configOk;
pub const maskCode = impl.maskCode;
pub const convert = impl.convert;

pub const init = unit.ra8_tsn_init;
pub const deinit = unit.ra8_tsn_deinit;
pub const readRaw = unit.ra8_tsn_read_raw;
pub const convertToMilliC = unit.ra8_tsn_convert_to_milli_c;
pub const readDieTempMilliC = unit.ra8_tsn_read_die_temp_milli_c;
pub const getStatus = unit.ra8_tsn_get_status;
pub const clearStatus = unit.ra8_tsn_clear_status;
pub const enterStop = unit.ra8_tsn_enter_stop;
pub const exitStop = unit.ra8_tsn_exit_stop;
