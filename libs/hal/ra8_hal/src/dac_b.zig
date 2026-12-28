//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `dac_b` (kept external symbols only; pure-Zig implementation in `direct/dac_b.zig`).

const impl = @import("direct/dac_b.zig");
const dac = @import("internal/dac_b.zig");

export fn ra8_dac_b_init() u16 {
    return impl.ra8_dac_b_init();
}

export fn ra8_dac_b_write(channel: u8, value: u16) u16 {
    return impl.ra8_dac_b_write(channel, value);
}

export fn ra8_dac_b_init_configured(cfg: ?*const dac.Cfg) u16 {
    return impl.ra8_dac_b_init_configured(cfg);
}

export fn ra8_dac_b_set_output_enable(channel: u8, enable: bool) u16 {
    return impl.ra8_dac_b_set_output_enable(channel, enable);
}
