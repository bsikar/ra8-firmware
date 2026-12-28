//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `pdg` (kept external symbols only; pure-Zig implementation in `direct/pdg.zig`).

const impl = @import("direct/pdg.zig");
const pdg = @import("internal/pdg.zig");

export fn ra8_pdg_init(cfg: ?*const pdg.Config) u16 {
    return impl.ra8_pdg_init(cfg);
}

export fn ra8_pdg_set_delay(channel: u8, pin: u8, edge: u8, code: u8) u16 {
    return impl.ra8_pdg_set_delay(channel, pin, edge, code);
}

export fn ra8_pdg_get_delay(channel: u8, pin: u8, edge: u8, out_code: ?*u8) u16 {
    return impl.ra8_pdg_get_delay(channel, pin, edge, out_code);
}

export fn ra8_pdg_get_status_full(out: ?*pdg.StatusFull) u16 {
    return impl.ra8_pdg_get_status_full(out);
}
