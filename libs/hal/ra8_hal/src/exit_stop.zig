//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `exit_stop` (kept external symbols only; pure-Zig implementation in `direct/exit_stop.zig`).

const impl = @import("direct/exit_stop.zig");

export fn ra8_adc_exit_stop() u16 {
    return impl.ra8_adc_exit_stop();
}

export fn ra8_ceu_exit_stop() u16 {
    return impl.ra8_ceu_exit_stop();
}

export fn ra8_eth_exit_stop() u16 {
    return impl.ra8_eth_exit_stop();
}

export fn ra8_eth_gwca_exit_stop() u16 {
    return impl.ra8_eth_gwca_exit_stop();
}
