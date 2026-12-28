//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the one-line `*_exit_stop` wrappers (RA8FW-710).
//! Module-stop control lives in mstp.zig behind externs.

const common = @import("../hal_common.zig");
const ids = @import("../internal/exit_stop.zig");

pub fn ra8_adc_exit_stop() u16 {
    return common.ra8_mstp_enable(ids.adc16h);
}

pub fn ra8_ceu_exit_stop() u16 {
    return common.ra8_mstp_enable(ids.ceu);
}

pub fn ra8_eth_exit_stop() u16 {
    return common.ra8_mstp_enable(ids.eswm);
}

pub fn ra8_eth_gwca_exit_stop() u16 {
    return common.ra8_mstp_enable(ids.eswm);
}

pub fn ra8_glcdc_exit_stop() u16 {
    return common.ra8_mstp_enable(ids.glcdc);
}

pub fn ra8_i3c_exit_stop() u16 {
    return common.ra8_mstp_enable(ids.i3c);
}
