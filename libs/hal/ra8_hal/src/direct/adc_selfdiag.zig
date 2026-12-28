//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ADC_B self-diagnosis (RA8FW-610). Core ADC routines
//! live in `adc.zig`.

const common = @import("../hal_common.zig");
const ad = @import("../internal/adc_selfdiag.zig");

const tag = "ADC";

const Hw = struct {
    pub const read32 = common.FixedMmio(ad.base).read32;
    pub const write32 = common.FixedMmio(ad.base).write32;
    pub const err = common.Log(tag).err;
    pub fn errVal(_: Hw, code: u16) void {
        common.logErrorVal(tag, "Error", code);
    }
};

pub fn ra8_adc_self_diagnose(mode: u8, out_code: ?*u16, out_pass: ?*bool) u16 {
    return ad.selfDiagnose(Hw{}, mode, out_code, out_pass);
}

pub fn ra8_adc_read_internal_channel(chan: u8, out_raw: ?*u16) u16 {
    return ad.readInternalChannel(Hw{}, chan, out_raw);
}
