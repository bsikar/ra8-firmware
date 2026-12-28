//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `poeg` (kept external symbols only; pure-Zig implementation in `direct/poeg.zig`).

const impl = @import("direct/poeg.zig");
const poeg = @import("internal/poeg.zig");

pub fn ra8_poeg_init(group: u8, cfg: ?*const poeg.Cfg) u16 {
    return impl.ra8_poeg_init(group, cfg);
}

pub fn ra8_poeg_trigger_stop(group: u8) u16 {
    return impl.ra8_poeg_trigger_stop(group);
}

pub fn ra8_poeg_get_status(group: u8, out_mask: ?*u32) u16 {
    return impl.ra8_poeg_get_status(group, out_mask);
}

pub fn ra8_poeg_clear_status(group: u8, mask: u32) u16 {
    return impl.ra8_poeg_clear_status(group, mask);
}
