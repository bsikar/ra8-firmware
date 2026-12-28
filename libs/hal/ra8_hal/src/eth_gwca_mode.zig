//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for stateless `eth_gwca_mode` forwarding to `direct/eth_gwca_mode.zig`.

const impl = @import("direct/eth_gwca_mode.zig");

export fn ra8_eth_gwca_set_operation_mode(mode: u32) u16 {
    return impl.ra8_eth_gwca_set_operation_mode(mode);
}

export fn ra8_eth_gwca_axi_init() u16 {
    return impl.ra8_eth_gwca_axi_init();
}
