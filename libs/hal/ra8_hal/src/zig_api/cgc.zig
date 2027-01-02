//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Clock Generation Circuit (CGC).

const impl = @import("../internal/cgc.zig");
const d_cgc = @import("../direct/cgc.zig");
const esw_unit = @import("../cgc_eswclk.zig");
const usb_unit = @import("../cgc_usb.zig");

pub const OstdFn = impl.OstdFn;
pub const State = impl.State;

pub const clock_count = impl.clock_count;
pub const moco_hz = impl.moco_hz;
pub const hoco_hz = impl.hoco_hz;
pub const cpuclk0_hz = impl.cpuclk0_hz;
pub const cpuclk1_hz = impl.cpuclk1_hz;
pub const iclk_hz = impl.iclk_hz;
pub const pclka_hz = impl.pclka_hz;
pub const pclkb_hz = impl.pclkb_hz;
pub const pclkc_hz = impl.pclkc_hz;
pub const pclkd_hz = impl.pclkd_hz;
pub const pclke_hz = impl.pclke_hz;
pub const fclk_hz = impl.fclk_hz;
pub const mriclk_hz = impl.mriclk_hz;

pub const defaultTree = impl.defaultTree;
pub const dividerValue = impl.dividerValue;
pub const planPll1Target = impl.planPll1Target;

pub const init = d_cgc.ra8_cgc_init;
pub const npuclkInit = d_cgc.ra8_cgc_npuclk_init;
pub const useHoco = d_cgc.ra8_cgc_use_hoco;
pub const getClockHz = d_cgc.ra8_cgc_get_clock_hz;
pub const switchPll1Target = d_cgc.ra8_cgc_switch_pll1_target;
pub const enableStopDetection = d_cgc.ra8_cgc_enable_stop_detection;
pub const disableStopDetection = d_cgc.ra8_cgc_disable_stop_detection;
pub const fakeTriggerStopDetection = d_cgc.ra8_cgc_fake_trigger_stop_detection;

pub const eswclkInit = esw_unit.ra8_cgc_eswclk_init;
pub const eswclkHz = esw_unit.ra8_cgc_eswclk_hz;
pub const pll2Enable = usb_unit.ra8_cgc_pll2_enable;
pub const usbfsClockEnable = usb_unit.ra8_cgc_usbfs_clock_enable;
pub const usbhsPllEnable = usb_unit.ra8_cgc_usbhs_pll_enable;
