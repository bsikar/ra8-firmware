//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_eth_rgmii_select (internal/eth_media.zig, RA8FW-497). Built as its own object in
//! libra8_hal.a (RA8FW-542) so an image links only the units it calls.

const common = @import("hal_common.zig");
const eth_media = @import("internal/eth_media.zig");
const val_ok = common.ok;
const val_err_invalid_arg = common.err_invalid_arg;
const ra8_log_emit_info = common.logInfo;
const ra8_log_emit_error = common.logError;

const eth_tag = "ETH";

/// `ra8_err_t ra8_eth_rgmii_select(ra8_eth_mii_port_t port)`.
export fn ra8_eth_rgmii_select(port: u8) u16 {
    eth_media.rgmiiSelect(eth_media.hardware(), port) catch {
        ra8_log_emit_error(eth_tag, "Range check failed");
        return val_err_invalid_arg;
    };
    ra8_log_emit_info(eth_tag, "rgmii_select");
    return val_ok;
}
