//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `adc` (kept external symbols only; pure-Zig implementation in `direct/adc.zig`).

const impl = @import("direct/adc.zig");
const adc = @import("internal/adc.zig");

export fn ra8_adc_init() u16 {
    return impl.ra8_adc_init();
}

export fn ra8_adc_init_configured(cfg: ?*const adc.AdcCfg) u16 {
    return impl.ra8_adc_init_configured(cfg);
}

export fn ra8_adc_read_channel(channel: u8, out_raw: ?*u16) u16 {
    return impl.ra8_adc_read_channel(channel, out_raw);
}

export fn ra8_adc_configure_scan_group(group: u8, cfg: ?*const adc.ScanGroupCfg) u16 {
    return impl.ra8_adc_configure_scan_group(group, cfg);
}
