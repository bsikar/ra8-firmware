//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for seven one-line forwarders (RA8FW-712) across CEU,
//! flash_irq, I3C, MIPI PHY, SSIE, and GPIO. Targets live in their respective
//! HAL units behind externs; struct arguments pass through as opaque pointers.

extern fn ra8_ceu_capture_disarm() u16;
extern fn ra8_pin_validator_release(pin: u16) u16;
extern fn ra8_flash_init(cfg: ?*const anyopaque) u16;
extern fn ra8_flash_deinit() u16;
fn ra8_i3c_ibi_read(out_ibi: ?*anyopaque) u16 {
    return @import("i3c_ibi.zig").ra8_i3c_ibi_read(@ptrCast(@alignCast(out_ibi)));
}
fn ra8_mipi_phy_init(cfg: ?*const anyopaque) u16 {
    return @import("mipi_phy.zig").ra8_mipi_phy_init(@ptrCast(@alignCast(cfg)));
}
const ra8_mipi_phy_deinit = @import("mipi_phy.zig").ra8_mipi_phy_deinit;
extern fn ra8_ssie_set_thresholds(channel: u8, tx_threshold: u8, rx_threshold: u8) u16;

pub fn ra8_ceu_capture_stop() u16 {
    return ra8_ceu_capture_disarm();
}

/// FSP R_MRAM_Open name for ra8_flash_init.
pub fn ra8_flash_open(cfg: ?*const anyopaque) u16 {
    return ra8_flash_init(cfg);
}

/// FSP R_MRAM_Close name for ra8_flash_deinit.
pub fn ra8_flash_close() u16 {
    return ra8_flash_deinit();
}

pub fn ra8_i3c_ibi_drain(ibi: ?*anyopaque) u16 {
    return ra8_i3c_ibi_read(ibi);
}

pub fn ra8_mipi_phy_enter_stop() u16 {
    return ra8_mipi_phy_deinit();
}

pub fn ra8_mipi_phy_exit_stop(cfg: ?*const anyopaque) u16 {
    return ra8_mipi_phy_init(cfg);
}

pub fn ra8_ssie_set_fifo_threshold(channel: u8, tx_threshold: u8, rx_threshold: u8) u16 {
    return ra8_ssie_set_thresholds(channel, tx_threshold, rx_threshold);
}

/// `pin` is Ra8PortPin (enum : uint16_t).
pub fn ra8_gpio_release(pin: u16) u16 {
    return ra8_pin_validator_release(pin);
}
