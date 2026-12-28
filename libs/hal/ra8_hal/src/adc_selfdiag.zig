//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `adc_selfdiag` forwarding to `direct/adc_selfdiag.zig`.

const impl = @import("direct/adc_selfdiag.zig");

export fn ra8_adc_self_diagnose(mode: u8, out_code: ?*u16, out_pass: ?*bool) u16 {
    return impl.ra8_adc_self_diagnose(mode, out_code, out_pass);
}

export fn ra8_adc_read_internal_channel(chan: u8, out_raw: ?*u16) u16 {
    return impl.ra8_adc_read_internal_channel(chan, out_raw);
}
