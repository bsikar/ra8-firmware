//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_gwca_set_operation_mode and ra8_eth_gwca_axi_init
//! (RA8FW-853). Logic lives in internal/eth_gwca_mode.zig via hw_eth_gwca_mode.zig.

const hw = @import("hw_eth_gwca_mode.zig");

export fn ra8_eth_gwca_set_operation_mode(mode: u32) u16 {
    return hw.setOperationMode(mode);
}

export fn ra8_eth_gwca_axi_init() u16 {
    return hw.axiInit();
}
